import { randomUUID } from 'node:crypto';

import Stripe from 'stripe';

import { ApiError } from './errors.js';
import type { Bill, LaundryStore, Payment } from './store.js';

const CURRENCY = 'eur';
const STRIPE_MINIMUM = 50; // 0.50 EUR

/** Exact half-up conversion: 1 dinar = 1000 millimes, 1 euro = 100 cents. */
export function toEuroCents(millimes: number, rate: string): number {
  const [whole, decimals = ''] = rate.split('.');
  const micros = BigInt(whole + decimals.padEnd(6, '0'));
  const divisor = 10_000_000n;
  return Number((BigInt(millimes) * micros + divisor / 2n) / divisor);
}

export interface PaymentSettings {
  rate: string;
  publicUrl: string;
  webhookSecret?: string;
}

export class PaymentService {
  constructor(
    private readonly store: LaundryStore,
    private readonly stripe?: Stripe,
    private readonly settings?: PaymentSettings,
  ) {}

  get enabled() {
    return this.stripe !== undefined && this.settings !== undefined;
  }

  private configured() {
    if (!this.stripe || !this.settings) throw new ApiError(503, 'stripe_not_configured');
    return { stripe: this.stripe, settings: this.settings };
  }

  /** The amount comes from the confirmed price in Firestore, never the phone. */
  private payable(bill: Bill | null, uid: string, rate: string) {
    if (!bill || bill.residentId !== uid) throw new ApiError(404, 'request_not_found');
    if (!bill.priceConfirmed || !bill.totalMillimes || bill.totalMillimes <= 0) {
      throw new ApiError(409, 'price_not_confirmed');
    }
    return { totalMillimes: bill.totalMillimes, chargeMinor: toEuroCents(bill.totalMillimes, rate) };
  }

  async quote(uid: string, laundryId: string) {
    const { settings } = this.configured();
    const [bill, payment] = await Promise.all([this.store.bill(laundryId), this.store.payment(laundryId)]);
    const amount = this.payable(bill, uid, settings.rate);
    if (payment?.state === 'paid') throw new ApiError(409, 'already_paid');
    // An attempt already open keeps the amount it was opened with.
    const { totalMillimes, chargeMinor } = payment ?? amount;
    return {
      totalMillimes,
      chargeMinor,
      chargeCurrency: CURRENCY,
      available: chargeMinor >= STRIPE_MINIMUM,
    };
  }

  async checkout(uid: string, laundryId: string): Promise<{ url: string }> {
    const { stripe } = this.configured();
    const payment = await this.open(uid, laundryId);
    if (payment.sessionId) {
      const session = await stripe.checkout.sessions.retrieve(payment.sessionId);
      if (session.status === 'open' && session.url) return { url: session.url };
      if (await this.settle(session)) throw new ApiError(409, 'already_paid');
      if (session.status !== 'expired') throw new ApiError(409, 'payment_processing');
      await this.store.releasePayment(laundryId, payment.attemptId);
      return this.start(laundryId, await this.open(uid, laundryId));
    }
    return this.start(laundryId, payment);
  }

  /** Records the attempt first: from then on the articles are locked. */
  private open(uid: string, laundryId: string): Promise<Payment> {
    const { settings } = this.configured();
    return this.store.updatePayment(laundryId, (bill, payment) => {
      const amount = this.payable(bill, uid, settings.rate);
      if (payment?.state === 'paid') throw new ApiError(409, 'already_paid');
      if (payment) return { result: payment };
      if (amount.chargeMinor < STRIPE_MINIMUM) throw new ApiError(409, 'amount_too_small');
      const created: Payment = {
        ...amount,
        residentId: uid,
        state: 'pending',
        attemptId: randomUUID(),
        sessionId: null,
        currency: CURRENCY,
      };
      return { save: created, result: created };
    });
  }

  private async start(laundryId: string, payment: Payment): Promise<{ url: string }> {
    const { stripe, settings } = this.configured();
    const back = `${settings.publicUrl}/api/laundry/stripe/return`;
    let session: Stripe.Checkout.Session;
    try {
      // The same attempt always reuses the same key, so a repeated tap or a
      // lost answer can never open a second payment.
      session = await stripe.checkout.sessions.create(
        {
          mode: 'payment',
          payment_method_types: ['card'],
          line_items: [
            {
              quantity: 1,
              price_data: {
                currency: payment.currency,
                unit_amount: payment.chargeMinor,
                product_data: { name: `ResiDry laundry ${laundryId}` },
              },
            },
          ],
          metadata: { laundry_id: laundryId, attempt_id: payment.attemptId },
          success_url: back,
          cancel_url: back,
        },
        { idempotencyKey: `residry-laundry-${payment.attemptId}` },
      );
    } catch (error) {
      // A clear refusal created nothing. After a network problem the attempt
      // is kept, because Stripe may have received it.
      if (
        error instanceof Stripe.errors.StripeInvalidRequestError ||
        error instanceof Stripe.errors.StripeAuthenticationError ||
        error instanceof Stripe.errors.StripePermissionError
      ) {
        await this.store.releasePayment(laundryId, payment.attemptId);
      }
      throw error;
    }
    await this.store.updatePayment(laundryId, (_, current) => ({
      save:
        current?.state === 'pending' && current.attemptId === payment.attemptId
          ? { ...current, sessionId: session.id }
          : undefined,
      result: undefined,
    }));
    if (!session.url) throw new ApiError(502, 'stripe_error');
    return { url: session.url };
  }

  async refresh(uid: string, laundryId: string): Promise<{ state: string }> {
    const { stripe } = this.configured();
    const payment = await this.store.payment(laundryId);
    if (!payment || payment.residentId !== uid) throw new ApiError(404, 'payment_not_found');
    if (payment.state === 'paid') return { state: 'paid' };
    if (!payment.sessionId) return { state: 'pending' };
    const session = await stripe.checkout.sessions.retrieve(payment.sessionId);
    return { state: (await this.settle(session)) ? 'paid' : 'pending' };
  }

  /** Marks the request paid only when every detail matches our own record. */
  private async settle(session: Stripe.Checkout.Session): Promise<boolean> {
    const laundryId = session.metadata?.laundry_id;
    if (!laundryId || session.payment_status !== 'paid' || session.livemode) return false;
    return this.store.updatePayment(laundryId, (_, payment) => {
      const matches =
        payment !== null &&
        payment.attemptId === session.metadata?.attempt_id &&
        payment.chargeMinor === session.amount_total &&
        payment.currency === session.currency;
      if (!matches) return { result: false };
      if (payment.state === 'paid') return { result: true };
      return { save: { ...payment, state: 'paid', sessionId: session.id }, result: true };
    });
  }

  async webhook(rawBody: Buffer, signature: string | undefined): Promise<void> {
    const { stripe, settings } = this.configured();
    if (!settings.webhookSecret) throw new ApiError(503, 'webhook_not_configured');
    let event: Stripe.Event;
    try {
      event = stripe.webhooks.constructEvent(rawBody, signature ?? '', settings.webhookSecret);
    } catch {
      throw new ApiError(400, 'invalid_signature');
    }
    if (event.type === 'checkout.session.completed' || event.type === 'checkout.session.async_payment_succeeded') {
      await this.settle(event.data.object);
    } else if (event.type === 'checkout.session.expired') {
      const { laundry_id: laundryId, attempt_id: attemptId } = event.data.object.metadata ?? {};
      if (laundryId && attemptId) await this.store.releasePayment(laundryId, attemptId);
    }
  }
}
