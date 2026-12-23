import { FieldValue, type Firestore } from 'firebase-admin/firestore';

export interface Bill {
  residentId: string;
  priceConfirmed: boolean;
  totalMillimes: number | null;
}

export interface Payment {
  residentId: string;
  state: 'pending' | 'paid';
  attemptId: string;
  sessionId: string | null;
  totalMillimes: number;
  chargeMinor: number;
  currency: string;
}

export interface LaundryEvent {
  type: 'laundry_status' | 'complaint_status';
  laundryId: string;
  residentId: string;
  actorId: string;
  newStatus: string;
}

export interface Profile {
  name: string;
  language: string;
  email: boolean;
  sms: boolean;
  phone: string;
}

export type Decision<T> = { save?: Payment; result: T };

/** The only data access the services need; tests use an in-memory version. */
export interface LaundryStore {
  bill(laundryId: string): Promise<Bill | null>;
  payment(laundryId: string): Promise<Payment | null>;
  /** Reads the request and its payment, then saves the decision atomically. */
  updatePayment<T>(
    laundryId: string,
    decide: (bill: Bill | null, payment: Payment | null) => Decision<T>,
  ): Promise<T>;
  /** Unlocks the request when this exact attempt can no longer be paid. */
  releasePayment(laundryId: string, attemptId: string): Promise<void>;
  event(eventId: string): Promise<LaundryEvent | null>;
  profile(uid: string): Promise<Profile>;
  /** False when this message was already claimed: it must not be sent twice. */
  claimNotification(id: string, data: Record<string, unknown>): Promise<boolean>;
  finishNotification(id: string, state: 'sent' | 'failed'): Promise<void>;
}

type Row = FirebaseFirestore.DocumentData | undefined;

function readBill(item: Row, pricing: Row): Bill | null {
  if (!item) return null;
  return {
    residentId: item.resident_id,
    priceConfirmed: item.price_confirmed === true,
    totalMillimes: Number.isSafeInteger(pricing?.total_millimes) ? pricing!.total_millimes : null,
  };
}

function readPayment(row: Row): Payment | null {
  if (!row) return null;
  return {
    residentId: row.resident_id,
    state: row.state,
    attemptId: row.attempt_id,
    sessionId: row.session_id ?? null,
    totalMillimes: row.total_millimes,
    chargeMinor: row.charge_minor,
    currency: row.currency,
  };
}

export class FirestoreLaundryStore implements LaundryStore {
  constructor(private readonly db: Firestore) {}

  private item = (id: string) => this.db.collection('laundry_items').doc(id);
  private pricing = (id: string) => this.db.collection('laundry_pricing').doc(id);
  private payments = (id: string) => this.db.collection('laundry_payments').doc(id);
  private notifications = (id: string) => this.db.collection('laundry_notifications').doc(id);

  async bill(id: string) {
    const [item, pricing] = await this.db.getAll(this.item(id), this.pricing(id));
    return readBill(item!.data(), pricing!.data());
  }

  async payment(id: string) {
    return readPayment((await this.payments(id).get()).data());
  }

  updatePayment<T>(id: string, decide: (bill: Bill | null, payment: Payment | null) => Decision<T>) {
    return this.db.runTransaction(async (tx) => {
      const [item, pricing, payment] = await tx.getAll(this.item(id), this.pricing(id), this.payments(id));
      const { save, result } = decide(readBill(item!.data(), pricing!.data()), readPayment(payment!.data()));
      if (save) {
        tx.set(
          this.payments(id),
          {
            resident_id: save.residentId,
            state: save.state,
            attempt_id: save.attemptId,
            session_id: save.sessionId,
            total_millimes: save.totalMillimes,
            charge_minor: save.chargeMinor,
            currency: save.currency,
            updated_at: FieldValue.serverTimestamp(),
            ...(payment!.exists ? {} : { created_at: FieldValue.serverTimestamp() }),
            ...(save.state === 'paid' ? { paid_at: FieldValue.serverTimestamp() } : {}),
          },
          { merge: true },
        );
      }
      return result;
    });
  }

  async releasePayment(id: string, attemptId: string) {
    await this.db.runTransaction(async (tx) => {
      const payment = readPayment((await tx.get(this.payments(id))).data());
      if (payment?.state === 'pending' && payment.attemptId === attemptId) tx.delete(this.payments(id));
    });
  }

  async event(id: string): Promise<LaundryEvent | null> {
    const row = (await this.db.collection('laundry_events').doc(id).get()).data();
    if (!row) return null;
    return {
      type: row.event_type,
      laundryId: row.laundry_id,
      residentId: row.resident_id,
      actorId: row.actor_id,
      newStatus: row.new_status,
    };
  }

  async profile(uid: string): Promise<Profile> {
    const row = (await this.db.collection('laundry_profiles').doc(uid).get()).data();
    return {
      name: row?.name ?? '',
      language: row?.language ?? 'en',
      email: row?.email_notifications ?? true,
      sms: row?.sms_notifications ?? false,
      phone: row?.phone ?? '',
    };
  }

  async claimNotification(id: string, data: Record<string, unknown>) {
    try {
      await this.notifications(id).create({ ...data, state: 'sending', created_at: FieldValue.serverTimestamp() });
      return true;
    } catch (error) {
      if ((error as { code?: unknown }).code === 6) return false; // ALREADY_EXISTS
      throw error;
    }
  }

  async finishNotification(id: string, state: 'sent' | 'failed') {
    await this.notifications(id).update({ state, updated_at: FieldValue.serverTimestamp() });
  }
}
