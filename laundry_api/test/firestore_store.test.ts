import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { beforeAll, describe, expect, it } from 'vitest';

import { FirestoreLaundryStore, type Payment } from '../src/store.js';

// Runs only against the local emulator, never against the real project.
describe.skipIf(!process.env.FIRESTORE_EMULATOR_HOST)('Firestore store', () => {
  const db = getFirestore(initializeApp({ projectId: 'demo-laundry-api' }, 'store-test'));
  const store = new FirestoreLaundryStore(db);
  const payment = (attemptId: string): Payment => ({
    residentId: 'r', state: 'pending', attemptId, sessionId: null, totalMillimes: 5000, chargeMinor: 150, currency: 'eur',
  });

  beforeAll(async () => {
    for (const name of ['laundry_items', 'laundry_pricing', 'laundry_payments', 'laundry_notifications']) {
      await db.recursiveDelete(db.collection(name));
    }
    await db.doc('laundry_items/A').set({ resident_id: 'r', price_confirmed: true });
    await db.doc('laundry_pricing/A').set({ total_millimes: 5000 });
  });

  it('reads the confirmed amount', async () => {
    expect(await store.bill('A')).toEqual({ residentId: 'r', priceConfirmed: true, totalMillimes: 5000 });
    expect(await store.bill('missing')).toBeNull();
  });

  it('keeps a single attempt when two calls arrive together', async () => {
    const open = (id: string) =>
      store.updatePayment('A', (_, current) =>
        current ? { result: current.attemptId } : { save: payment(id), result: id });
    const [first, second] = await Promise.all([open('one'), open('two')]);
    expect(first).toBe(second);
    await store.releasePayment('A', 'not-this-one');
    expect((await store.payment('A'))?.attemptId).toBe(first);
    await store.releasePayment('A', first);
    expect(await store.payment('A')).toBeNull();
  });

  it('claims each notification once', async () => {
    const claims = await Promise.all([1, 2, 3].map(() => store.claimNotification('A_1_email', { channel: 'email' })));
    expect(claims.filter(Boolean)).toHaveLength(1);
    await store.finishNotification('A_1_email', 'sent');
    expect((await db.doc('laundry_notifications/A_1_email').get()).get('state')).toBe('sent');
  });
});
