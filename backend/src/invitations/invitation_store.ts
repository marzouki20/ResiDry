import type { InvitationRecord } from '../domain.js';

export type ReservationInput = Omit<
  InvitationRecord,
  'id' | 'status' | 'uid' | 'activationUid' | 'emailAttempts' | 'createdAt' | 'updatedAt'
>;

export type Reservation = { invitation: InvitationRecord; created: boolean };
export type CompletionStart = { invitation: InvitationRecord; alreadyActivated: boolean };

export interface InvitationStore {
  reserve(input: ReservationInput): Promise<Reservation>;
  get(invitationId: string): Promise<InvitationRecord | null>;
  markProvisioned(invitationId: string, uid: string): Promise<InvitationRecord>;
  markFailed(invitationId: string, reason: string): Promise<void>;
  markEmailSent(invitationId: string): Promise<void>;
  markEmailFailed(invitationId: string, reason: string): Promise<void>;
  beginCompletion(invitationId: string, uid: string): Promise<CompletionStart>;
  finishCompletion(invitationId: string, uid: string): Promise<void>;
}
