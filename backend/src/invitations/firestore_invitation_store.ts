import { createHash } from 'node:crypto';

import { FieldValue, Firestore } from 'firebase-admin/firestore';

import type { InvitationRecord, InvitationStatus } from '../domain.js';
import type { CompletionStart, InvitationStore, Reservation, ReservationInput } from './invitation_store.js';

const collectionName = '_companyInvitations';

function idFor(idempotencyHash: string): string {
  return `inv_${idempotencyHash}`;
}

function asRecord(id: string, data: FirebaseFirestore.DocumentData): InvitationRecord {
  return {
    id,
    idempotencyHash: data.idempotencyHash,
    adminUid: data.adminUid,
    email: data.email,
    managerName: data.managerName,
    societeId: data.societeId,
    role: 'SOCIETE',
    status: data.status as InvitationStatus,
    uid: data.uid,
    activationUid: data.activationUid,
    emailAttempts: data.emailAttempts ?? 0,
    lastEmailError: data.lastEmailError,
    createdAt: data.createdAt?.toDate() ?? new Date(0),
    updatedAt: data.updatedAt?.toDate() ?? new Date(0),
  };
}

export class FirestoreInvitationStore implements InvitationStore {
  constructor(private readonly firestore: Firestore) {}

  private get collection() {
    return this.firestore.collection(collectionName);
  }

  async reserve(input: ReservationInput): Promise<Reservation> {
    const id = idFor(input.idempotencyHash);
    const reference = this.collection.doc(id);
    return this.firestore.runTransaction(async (transaction) => {
      const snapshot = await transaction.get(reference);
      if (snapshot.exists) {
        const record = asRecord(id, snapshot.data()!);
        if (record.adminUid !== input.adminUid || record.email !== input.email) {
          throw new Error('This idempotency key was already used for another request.');
        }
        return { invitation: record, created: false };
      }
      const now = FieldValue.serverTimestamp();
      transaction.create(reference, {
        ...input,
        status: 'reserved',
        emailAttempts: 0,
        createdAt: now,
        updatedAt: now,
      });
      return {
        invitation: {
          id,
          ...input,
          role: 'SOCIETE',
          status: 'reserved',
          emailAttempts: 0,
          createdAt: new Date(),
          updatedAt: new Date(),
        },
        created: true,
      };
    });
  }

  async get(invitationId: string): Promise<InvitationRecord | null> {
    const snapshot = await this.collection.doc(invitationId).get();
    return snapshot.exists ? asRecord(snapshot.id, snapshot.data()!) : null;
  }

  async markProvisioned(invitationId: string, uid: string): Promise<InvitationRecord> {
    const reference = this.collection.doc(invitationId);
    await reference.update({ uid, status: 'provisioned', updatedAt: FieldValue.serverTimestamp() });
    return (await this.get(invitationId))!;
  }

  markFailed(invitationId: string, reason: string): Promise<void> {
    return this.collection.doc(invitationId).update({ status: 'failed', lastEmailError: reason, updatedAt: FieldValue.serverTimestamp() });
  }

  markEmailSent(invitationId: string): Promise<void> {
    return this.collection.doc(invitationId).update({
      status: 'email_sent',
      emailAttempts: FieldValue.increment(1),
      lastEmailError: FieldValue.delete(),
      updatedAt: FieldValue.serverTimestamp(),
    });
  }

  markEmailFailed(invitationId: string, reason: string): Promise<void> {
    return this.collection.doc(invitationId).update({
      status: 'email_failed',
      emailAttempts: FieldValue.increment(1),
      lastEmailError: reason,
      updatedAt: FieldValue.serverTimestamp(),
    });
  }

  async beginCompletion(invitationId: string, uid: string): Promise<CompletionStart> {
    const reference = this.collection.doc(invitationId);
    return this.firestore.runTransaction(async (transaction) => {
      const snapshot = await transaction.get(reference);
      if (!snapshot.exists) throw new Error('Invitation not found.');
      const invitation = asRecord(invitationId, snapshot.data()!);
      if (invitation.uid !== uid) throw new Error('Invitation does not belong to this user.');
      if (invitation.status === 'activated') return { invitation, alreadyActivated: true };
      if (invitation.status === 'activation_started' && invitation.activationUid !== uid) {
        throw new Error('Invitation activation is already in progress.');
      }
      if (!['provisioned', 'email_sent', 'email_failed', 'activation_started'].includes(invitation.status)) {
        throw new Error('Invitation cannot be activated in its current state.');
      }
      transaction.update(reference, {
        status: 'activation_started',
        activationUid: uid,
        updatedAt: FieldValue.serverTimestamp(),
      });
      return { invitation: { ...invitation, status: 'activation_started', activationUid: uid }, alreadyActivated: false };
    });
  }

  finishCompletion(invitationId: string, uid: string): Promise<void> {
    return this.collection.doc(invitationId).update({
      status: 'activated',
      activationUid: uid,
      activatedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
  }
}

export function hashIdempotencyKey(adminUid: string, key: string): string {
  return createHash('sha256').update(`${adminUid}:${key}`).digest('hex');
}
