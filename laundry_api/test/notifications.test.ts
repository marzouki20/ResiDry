import { describe, expect, it, vi } from 'vitest';

import { loadConfig } from '../src/config.js';
import { BrevoSender } from '../src/notifications.js';
import { setup } from './support.js';

function ready() {
  const context = setup();
  context.store.events.set('A_3', {
    type: 'laundry_status',
    laundryId: 'A',
    residentId: 'resident',
    actorId: 'company',
    newStatus: 'ready',
  });
  context.store.profiles.set('resident', {
    name: '<b>Lina</b>',
    language: 'fr',
    email: true,
    sms: true,
    phone: '+21620000000',
  });
  return context;
}

describe('notifications', () => {
  it('writes once, in the language of the resident', async () => {
    const { call, outbox } = ready();
    expect((await call('POST', '/events/A_3/notify', 'company')).body).toEqual({ sent: ['email', 'sms'] });
    expect((await call('POST', '/events/A_3/notify', 'company')).body).toEqual({ sent: [] });
    expect(outbox.map((m) => [m.channel, m.to, m.text])).toEqual([
      ['email', 'resident@example.com', 'ResiDry: Votre linge est prêt.'],
      ['sms', '+21620000000', 'ResiDry: Votre linge est prêt.'],
    ]);
    expect(outbox[0]!.html).not.toContain('<b>Lina');
  });

  it('respects the resident choices and phone format', async () => {
    const { call, outbox, store } = ready();
    Object.assign(store.profiles.get('resident')!, { email: false, phone: '+33600000000', language: 'ar' });
    expect((await call('POST', '/events/A_3/notify', 'company')).body).toEqual({ sent: [] });
    expect(outbox).toEqual([]);
  });

  it('is refused to anyone who did not make the change', async () => {
    const { call, outbox } = ready();
    expect((await call('POST', '/events/A_3/notify', 'stranger')).status).toBe(404);
    expect((await call('POST', '/events/missing/notify', 'company')).status).toBe(404);
    expect((await call('POST', '/events/A_3/notify')).status).toBe(401);
    expect(outbox).toEqual([]);
  });

  it('records a failure without blocking the other channel', async () => {
    const { call, sender, store } = ready();
    sender.fail = true;
    expect((await call('POST', '/events/A_3/notify', 'company')).body).toEqual({ sent: ['sms'] });
    expect(store.notifications.get('A_3_email')).toBe('failed');
  });

  it('calls Brevo with the documented format', async () => {
    const request = vi.fn(async (_url: string, _init: any) => new Response('{}', { status: 201 }));
    const brevo = new BrevoSender(
      { apiKey: 'xkeysib-x', senderEmail: 'a@example.com', senderName: 'ResiDry', smsSender: 'ResiDry' },
      request as any,
    );
    await brevo.email({ email: 'b@example.com', name: '' }, 'Hi', '<p>Hi</p>');
    await brevo.sms('+21620000000', 'Hi');
    const [email, sms] = request.mock.calls;
    expect(email![0]).toBe('https://api.brevo.com/v3/smtp/email');
    expect(email![1].headers['api-key']).toBe('xkeysib-x');
    expect(JSON.parse(email![1].body).to).toEqual([{ email: 'b@example.com' }]);
    expect(JSON.parse(sms![1].body).recipient).toBe('21620000000');
  });
});

describe('configuration', () => {
  it('starts without keys and refuses live Stripe keys without printing them', () => {
    expect(loadConfig({ STRIPE_SECRET_KEY: '', BREVO_API_KEY: ' ' })).toMatchObject({ port: 8090 });
    try {
      loadConfig({ STRIPE_SECRET_KEY: 'sk_live_secret' });
      expect.unreachable();
    } catch (error) {
      expect(String(error)).toContain('STRIPE_SECRET_KEY');
      expect(String(error)).not.toContain('sk_live_secret');
    }
  });
});
