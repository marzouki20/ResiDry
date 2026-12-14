import { randomBytes, randomUUID } from 'node:crypto';

import type { AppConfig } from '../config.js';
import type { CreateInvitationCommand, InvitationRecord, VerifiedIdentity } from '../domain.js';
import type { EmailSender } from '../email/email_sender.js';
import type { FirebaseAuthGateway } from '../firebase/firebase_gateway.js';
import { hashIdempotencyKey } from './firestore_invitation_store.js';
import type { InvitationStore } from './invitation_store.js';

export class AuthorizationError extends Error {}
export class ConflictError extends Error {}
export class NotFoundError extends Error {}
export class InvalidActivationError extends Error {}

export class InvitationService {
  constructor(
    private readonly auth: FirebaseAuthGateway,
    private readonly invitations: InvitationStore,
    private readonly email: EmailSender,
    private readonly config: Pick<AppConfig, 'invitationContinueUrl'>,
  ) {}

  async create(admin: VerifiedIdentity, command: CreateInvitationCommand): Promise<InvitationRecord> {
    this.requireAdmin(admin);
    const email = command.email.trim().toLowerCase();
    const reservation = await this.invitations.reserve({
      idempotencyHash: hashIdempotencyKey(admin.uid, command.idempotencyKey),
      adminUid: admin.uid,
      email,
      managerName: command.managerName?.trim() || undefined,
      societeId: `soc_${randomUUID()}`,
      role: 'SOCIETE',
    });
    if (!reservation.created) return reservation.invitation;

    let createdUid: string | undefined;
    try {
      const existing = await this.auth.getUserByEmail(email);
      if (existing) throw new ConflictError('An authentication account already uses this email.');
      const user = await this.auth.createUser({
        email,
        displayName: command.managerName?.trim() || undefined,
        password: randomBytes(48).toString('base64url'),
      });
      createdUid = user.uid;
      await this.auth.setCustomUserClaims(user.uid, {
        role: 'SOCIETE',
        societeId: reservation.invitation.societeId,
        invitePending: true,
      });
      const invitation = await this.invitations.markProvisioned(
        reservation.invitation.id,
        user.uid,
      );
      try {
        await this.sendInvitation(invitation);
      } catch {
        // An email provider can accept a message and still time out. Keep the
        // account and invitation so an ADMIN can safely resend it later.
      }
      return (await this.invitations.get(invitation.id))!;
    } catch (error) {
      if (createdUid) {
        try {
          await this.auth.deleteUser(createdUid);
        } catch {
          // Keep the backend record for an operational retry/audit if cleanup fails.
        }
      }
      await this.invitations.markFailed(reservation.invitation.id, safeError(error));
      throw error;
    }
  }

  async resend(admin: VerifiedIdentity, invitationId: string): Promise<InvitationRecord> {
    this.requireAdmin(admin);
    const invitation = await this.requireInvitation(invitationId);
    if (!invitation.uid) throw new InvalidActivationError('Invitation account provisioning has not completed.');
    if (invitation.status === 'activated') throw new ConflictError('This invitation has already been activated.');
    await this.sendInvitation(invitation);
    return (await this.invitations.get(invitation.id))!;
  }

  async complete(invitationId: string, identity: VerifiedIdentity): Promise<{ invitation: InvitationRecord; emailVerified: boolean }> {
    const original = await this.requireInvitation(invitationId);
    if (original.uid !== identity.uid) {
      throw new AuthorizationError('Invitation does not belong to this user.');
    }
    if (identity.claims.role !== 'SOCIETE' || identity.claims.societeId !== original.societeId) {
      throw new AuthorizationError('The signed-in account does not have the invitation claims.');
    }
    const start = await this.invitations.beginCompletion(invitationId, identity.uid);
    const invitation = start.invitation;
    const user = await this.auth.getUser(identity.uid);
    const currentClaims = user.customClaims;
    if (currentClaims.role !== 'SOCIETE' || currentClaims.societeId !== invitation.societeId) {
      throw new AuthorizationError('The current Firebase claims do not match this invitation.');
    }

    if (!start.alreadyActivated) {
      await this.auth.setCustomUserClaims(identity.uid, {
        ...currentClaims,
        role: 'SOCIETE',
        societeId: invitation.societeId,
        invitePending: false,
      });
      await this.invitations.finishCompletion(invitationId, identity.uid);
    }
    return { invitation: (await this.invitations.get(invitationId))!, emailVerified: user.emailVerified };
  }

  private async sendInvitation(invitation: InvitationRecord): Promise<void> {
    try {
      const continueUrl = new URL(this.config.invitationContinueUrl);
      continueUrl.searchParams.set('invitationId', invitation.id);
      const resetLink = await this.auth.generatePasswordResetLink(invitation.email, continueUrl.toString());
      await this.email.sendInvitation({
        to: invitation.email,
        managerName: invitation.managerName,
        passwordResetLink: resetLink,
      });
      await this.invitations.markEmailSent(invitation.id);
    } catch (error) {
      await this.invitations.markEmailFailed(invitation.id, safeError(error));
      throw error;
    }
  }

  private requireAdmin(identity: VerifiedIdentity): void {
    if (identity.claims.role !== 'ADMIN') {
      throw new AuthorizationError('ADMIN custom claim is required.');
    }
  }

  private async requireInvitation(invitationId: string): Promise<InvitationRecord> {
    const invitation = await this.invitations.get(invitationId);
    if (!invitation) throw new NotFoundError('Invitation not found.');
    return invitation;
  }
}

function safeError(error: unknown): string {
  return error instanceof Error ? error.message.slice(0, 500) : 'Unknown backend error';
}
