import Stripe from 'stripe';
import { describe, expect, it } from 'vitest';

import { toEuroCents } from '../src/payments.js';
import { setup } from './support.js';

describe('conversion', () => {
  it('is exact and rounds half up', () => {
    expect(toEuroCents(12_500, '0.30')).toBe(375);
    expect(toEuroCents(1_000, '0.295')).toBe(30);
    expect(toEuroCents(1_000, '0.294999')).toBe(29);
    expect(toEuroCents(1_000, '3')).toBe(300);
    expect(toEuroCents(9_007_199_254_740, '0.3')).toBe(270_215_977_642);
  });
});

describe('payments', () => {
  it('requires a valid sign-in', async () => {
    const { call, app } = setup();
    expect(await call('GET', '/requests/A/quote')).toEqual({ status: 401, body: { error: 'sign_in_required' } });
    const forged = await app.inject({
      method: 'GET',
      url: '/api/laundry/requests/A/quote',
      headers: { authorization: 'Bearer forged' },
    });
    expect(forged.statusCode).toBe(401);
  });

  it('quotes the confirmed price to its owner only', async () => {
    const { call, store } = setup();
    expect((await call('GET', '/requests/A/quote', 'resident')).body).toEqual({
      totalMillimes: 12_500,
      chargeMinor: 375,
      chargeCurrency: 'eur',
      available: true,
    });
    expect((await call('GET', '/requests/A/quote', 'neighbour')).body.error).toBe('request_not_found');
    expect((await call('POST', '/requests/A/checkout', 'neighbour')).body.error).toBe('request_not_found');
    store.bills.get('A')!.priceConfirmed = false;
    expect((await call('GET', '/requests/A/quote', 'resident')).body.error).toBe('price_not_confirmed');
    expect((await call('POST', '/requests/A/checkout', 'resident')).body.error).toBe('price_not_confirmed');
    expect(store.payments.size).toBe(0);
  });

  it('opens one Stripe page even when the button is tapped repeatedly', async () => {
    const { call, control } = setup();
    const answers = await Promise.all([1, 2, 3].map(() => call('POST', '/requests/A/checkout', 'resident')));
    const again = await call('POST', '/requests/A/checkout', 'resident');
    expect(new Set([...answers, again].map((a) => a.body.url))).toEqual(
      new Set(['https://checkout.stripe.com/c/cs_test_1']),
    );
    expect(control.created).toHaveLength(1);
    expect(control.created[0].line_items[0].price_data.unit_amount).toBe(375);
  });

  it('refresh marks paid only when Stripe confirms', async () => {
    const { call, sessions, store } = setup();
    await call('POST', '/requests/A/checkout', 'resident');
    expect((await call('POST', '/requests/A/payment/refresh', 'resident')).body.state).toBe('pending');
    expect((await call('POST', '/requests/A/payment/refresh', 'neighbour')).status).toBe(404);
    Object.assign(sessions.get('cs_test_1'), { status: 'complete', payment_status: 'paid' });
    expect((await call('POST', '/requests/A/payment/refresh', 'resident')).body.state).toBe('paid');
    expect(store.payments.get('A')!.state).toBe('paid');
    expect((await call('POST', '/requests/A/checkout', 'resident')).body.error).toBe('already_paid');
    expect((await call('GET', '/requests/A/quote', 'resident')).body.error).toBe('already_paid');
  });

  it.each([
    ['amount', { amount_total: 1 }],
    ['currency', { currency: 'usd' }],
    ['live mode', { livemode: true }],
    ['attempt', { metadata: { laundry_id: 'A', attempt_id: 'other' } }],
  ])('refuses a payment with a different %s', async (_, change) => {
    const { call, sessions, store, webhook } = setup();
    await call('POST', '/requests/A/checkout', 'resident');
    const session = { ...sessions.get('cs_test_1'), status: 'complete', payment_status: 'paid', ...change };
    await webhook('checkout.session.completed', session);
    expect(store.payments.get('A')!.state).toBe('pending');
  });

  it('accepts signed webhooks only, and never undoes a payment', async () => {
    const { call, sessions, store, webhook } = setup();
    await call('POST', '/requests/A/checkout', 'resident');
    const paid = { ...sessions.get('cs_test_1'), status: 'complete', payment_status: 'paid' };
    expect(await webhook('checkout.session.completed', paid, 'whsec_wrong')).toEqual({
      status: 400,
      body: { error: 'invalid_signature' },
    });
    expect(store.payments.get('A')!.state).toBe('pending');
    expect((await webhook('checkout.session.completed', paid)).status).toBe(200);
    expect(store.payments.get('A')!.state).toBe('paid');
    await webhook('checkout.session.expired', paid);
    expect(store.payments.get('A')!.state).toBe('paid');
  });

  it('starts again after an expired page', async () => {
    const { call, sessions, store, webhook } = setup();
    await call('POST', '/requests/A/checkout', 'resident');
    sessions.get('cs_test_1').status = 'expired';
    expect((await call('POST', '/requests/A/checkout', 'resident')).body.url).toContain('cs_test_2');
    await webhook('checkout.session.expired', sessions.get('cs_test_1'));
    expect(store.payments.size).toBe(1);
    await webhook('checkout.session.expired', sessions.get('cs_test_2'));
    expect(store.payments.size).toBe(0);
  });

  it('unlocks after a clear refusal but not after a network problem', async () => {
    const { call, control, store } = setup();
    control.createError = new Stripe.errors.StripeAuthenticationError({ message: 'bad key', type: 'invalid_request_error' } as any);
    expect(await call('POST', '/requests/A/checkout', 'resident')).toEqual({ status: 502, body: { error: 'stripe_error' } });
    expect(store.payments.size).toBe(0);
    control.createError = new Stripe.errors.StripeConnectionError({ message: 'offline' } as any);
    await call('POST', '/requests/A/checkout', 'resident');
    expect(store.payments.size).toBe(1);
    control.createError = undefined;
    expect((await call('POST', '/requests/A/checkout', 'resident')).status).toBe(200);
  });

  it('refuses amounts Stripe cannot charge', async () => {
    const { call, store } = setup();
    store.bills.get('A')!.totalMillimes = 1_000;
    expect((await call('GET', '/requests/A/quote', 'resident')).body.available).toBe(false);
    expect((await call('POST', '/requests/A/checkout', 'resident')).body.error).toBe('amount_too_small');
  });

  it('explains when Stripe is not configured', async () => {
    const { call } = setup({ payments: false });
    expect(await call('GET', '/requests/A/quote', 'resident')).toEqual({
      status: 503,
      body: { error: 'stripe_not_configured' },
    });
    expect((await call('GET', '/capabilities')).body).toEqual({ payments: false, email: true, sms: true });
  });
});
