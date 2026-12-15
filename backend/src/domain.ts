export type CustomClaims = Record<string, unknown>;

export type VerifiedIdentity = {
  uid: string;
  email?: string;
  claims: CustomClaims;
};

export type InvitationStatus =
  | 'reserved'
  | 'provisioned'
  | 'email_sent'
  | 'email_failed'
  | 'activation_started'
  | 'activated'
  | 'failed';

export type InvitationRecord = {
  id: string;
  idempotencyHash: string;
  adminUid: string;
  email: string;
  managerName?: string;
  societeId: string;
  role: 'SOCIETE';
  status: InvitationStatus;
  uid?: string;
  activationUid?: string;
  emailAttempts: number;
  lastEmailError?: string;
  createdAt: Date;
  updatedAt: Date;
};

export type CreateInvitationCommand = {
  email: string;
  managerName?: string;
  idempotencyKey: string;
};
