import Stripe from 'stripe';

import { buildApp } from '../src/app.js';
import { NotificationService, type MessageSender } from '../src/notifications.js';
import { PaymentService } from '../src/payments.js';
import type { Bill, Decision, LaundryEvent, LaundryStore, Payment, Profile } from '../src/store.js';

export class MemoryStore implements LaundryStore {
  bills = new Map<string, Bill>();
  payments = new Map<string, Payment>();
  events = new Map<string, LaundryEvent>();
  profiles = new Map<string, Profile>();
  notifications = new Map<string, string>();

  bill = async (id: string) => this.bills.get(id) ?? null;
  payment = async (id: string) => this.payments.get(id) ?? null;
  event = async (id: string) => this.events.get(id) ?? null;
  profile = async (uid: string) => this.profiles.get(uid)!;

  async updatePayment<T>(id: string, decide: (bill: Bill | null, payment: Payment | null) => Decision<T>) {
    // No await in between: like a Firestore transaction, it is atomic.
    const { save, result } = decide(this.bills.get(id) ?? null, this.payments.get(id) ?? null);
    if (save) this.payments.set(id, save);
    return result;
  }
  async releasePayment(id: string, attemptId: string) {
    const payment = this.payments.get(id);
    if (payment?.state === 'pending' && payment.attemptId === attemptId) this.payments.delete(id);
  }
  async claimNotification(id: string) {
    if (this.notifications.has(id)) return false;
    this.notifications.set(id, 'sending');
    return true;
  }
  async finishNotification(id: string, state: 'sent' | 'failed') {
    this.notifications.set(id, state);
  }
}

export const WEBHOOK_SECRET = 'whsec_test_only';

/** Real signature checks, but a local stand-in for the Stripe sessions. */
export function setup(options: { payments?: boolean } = {}) {
  const store = new MemoryStore();
  store.bills.set('A', { residentId: 'resident', priceConfirmed: true, totalMillimes: 12_500 });
  const stripe = new Stripe('sk_test_unit');
  const sessions = new Map<string, any>();
  const byKey = new Map<string, any>();
  const control: { createError?: Error; created: any[] } = { created: [] };
  (stripe.checkout as any).sessions = {
    create: async (params: any, { idempotencyKey }: { idempotencyKey: string }) => {
      if (control.createError) throw control.createError;
      if (byKey.has(idempotencyKey)) return byKey.get(idempotencyKey);
      const id = `cs_test_${sessions.size + 1}`;
      const session = {
        id,
        url: `https://checkout.stripe.com/c/${id}`,
        status: 'open',
        payment_status: 'unpaid',
        livemode: false,
        amount_total: params.line_items[0].price_data.unit_amount,
        currency: params.line_items[0].price_data.currency,
        metadata: params.metadata,
      };
      sessions.set(id, session);
      byKey.set(idempotencyKey, session);
      control.created.push(params);
      return session;
    },
    retrieve: async (id: string) => sessions.get(id),
  };
  const outbox: { channel: string; to: string; text: string; html?: string }[] = [];
  const sender: MessageSender & { fail: boolean } = {
    emailEnabled: true,
    smsEnabled: true,
    fail: false,
    async email(to, subject, html) {
      if (sender.fail) throw new Error('refused');
      outbox.push({ channel: 'email', to: to.email, text: subject, html });
    },
    async sms(phone, text) {
      outbox.push({ channel: 'sms', to: phone, text });
    },
  };
  const app = buildApp({
    verifyToken: async (token) => {
      if (!token.startsWith('token-')) throw new Error('bad token');
      return token.slice(6);
    },
    payments: new PaymentService(
      store,
      options.payments === false ? undefined : stripe,
      options.payments === false
        ? undefined
        : { rate: '0.30', publicUrl: 'https://laundry.example', webhookSecret: WEBHOOK_SECRET },
    ),
    notifications: new NotificationService(store, sender, async (uid) => `${uid}@example.com`),
    sender,
  });
  const call = async (method: 'GET' | 'POST', path: string, uid?: string) => {
    const response = await app.inject({
      method,
      url: `/api/laundry${path}`,
      headers: uid ? { authorization: `Bearer token-${uid}` } : {},
    });
    return { status: response.statusCode, body: response.json() };
  };
  const webhook = async (type: string, object: unknown, secret = WEBHOOK_SECRET) => {
    const payload = JSON.stringify({ id: 'evt_1', object: 'event', type, data: { object } });
    const response = await app.inject({
      method: 'POST',
      url: '/api/laundry/stripe/webhook',
      headers: {
        'content-type': 'application/json; charset=utf-8',
        'stripe-signature': stripe.webhooks.generateTestHeaderString({ payload, secret }),
      },
      payload,
    });
    return { status: response.statusCode, body: response.json() };
  };
  return { app, store, stripe, sessions, control, sender, outbox, call, webhook };
}
