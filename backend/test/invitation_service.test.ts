import { describe, expect, it } from 'vitest';

import type { InvitationRecord, VerifiedIdentity } from '../src/domain.js';
import type { EmailSender, InvitationEmail } from '../src/email/email_sender.js';
import type { AuthUser, CreateAuthUser, FirebaseAuthGateway } from '../src/firebase/firebase_gateway.js';
import type { CompletionStart, InvitationStore, Reservation, ReservationInput } from '../src/invitations/invitation_store.js';
import { AuthorizationError, InvitationService } from '../src/invitations/invitation_service.js';

describe('InvitationService', () => {
  it('creates an undisclosed-password SOCIETE account and sends a reset invitation', async () => {
    const auth = new FakeAuth();
    const store = new MemoryInvitationStore();
    const email = new FakeEmail();
    const service = subject(auth, store, email);

    const invitation = await service.create(admin(), {
      email: 'Manager@Example.com',
      managerName: 'Company Manager',
      idempotencyKey: '1234567890123456',
    });

    expect(invitation.status).toBe('email_sent');
    expect(invitation.societeId).toMatch(/^soc_/);
    expect(auth.created[0]?.password).not.toBeUndefined();
    expect(email.messages[0]?.passwordResetLink).toContain('https://firebase.test/reset');
    expect(auth.users.get(invitation.uid!)?.customClaims).toMatchObject({
      role: 'SOCIETE',
      societeId: invitation.societeId,
      invitePending: true,
    });
  });

  it('rejects callers without a verified ADMIN claim', async () => {
    await expect(
      subject(new FakeAuth(), new MemoryInvitationStore(), new FakeEmail()).create(
        { uid: 'not-admin', claims: {} },
        { email: 'manager@example.com', idempotencyKey: '1234567890123456' },
      ),
    ).rejects.toBeInstanceOf(AuthorizationError);
  });

  it('keeps a provisioned account when email delivery fails so it can be resent', async () => {
    const auth = new FakeAuth();
    const store = new MemoryInvitationStore();
    const email = new FakeEmail(true);
    const service = subject(auth, store, email);

    const invitation = await service.create(admin(), {
      email: 'manager@example.com',
      idempotencyKey: '1234567890123456',
    });

    expect(invitation.status).toBe('email_failed');
    expect(auth.users.has(invitation.uid!)).toBe(true);
  });

  it('completes only the original UID, preserves role and societeId, and is idempotent', async () => {
    const auth = new FakeAuth();
    const store = new MemoryInvitationStore();
    const service = subject(auth, store, new FakeEmail());
    const invitation = await service.create(admin(), {
      email: 'manager@example.com',
      idempotencyKey: '1234567890123456',
    });
    const uid = invitation.uid!;
    const companyIdentity: VerifiedIdentity = {
      uid,
      claims: { role: 'SOCIETE', societeId: invitation.societeId, invitePending: true },
    };

    const first = await service.complete(invitation.id, companyIdentity);
    const second = await service.complete(invitation.id, companyIdentity);

    expect(first.emailVerified).toBe(false);
    expect(second.invitation.status).toBe('activated');
    expect(auth.users.get(uid)?.customClaims).toMatchObject({
      role: 'SOCIETE',
      societeId: invitation.societeId,
      invitePending: false,
    });
  });

  it('rejects replay attempts by another authenticated UID before changing invitation state', async () => {
    const auth = new FakeAuth();
    const store = new MemoryInvitationStore();
    const service = subject(auth, store, new FakeEmail());
    const invitation = await service.create(admin(), {
      email: 'manager@example.com',
      idempotencyKey: '1234567890123456',
    });

    await expect(
      service.complete(invitation.id, {
        uid: 'attacker',
        claims: { role: 'SOCIETE', societeId: invitation.societeId, invitePending: true },
      }),
    ).rejects.toBeInstanceOf(AuthorizationError);
    expect((await store.get(invitation.id))?.status).toBe('email_sent');
  });
});

function admin(): VerifiedIdentity {
  return { uid: 'admin-1', claims: { role: 'ADMIN' } };
}

function subject(auth: FakeAuth, store: MemoryInvitationStore, email: FakeEmail): InvitationService {
  return new InvitationService(auth, store, email, {
    invitationContinueUrl: 'https://auth.example.com/company-activation',
  });
}

class FakeAuth implements FirebaseAuthGateway {
  readonly users = new Map<string, AuthUser>();
  readonly created: CreateAuthUser[] = [];
  private nextUid = 1;

  async verifyIdToken(_: string): Promise<VerifiedIdentity> {
    throw new Error('Not used by service tests');
  }

  async getUserByEmail(email: string): Promise<AuthUser | null> {
    return [...this.users.values()].find((user) => user.email === email) ?? null;
  }

  async getUser(uid: string): Promise<AuthUser> {
    const user = this.users.get(uid);
    if (!user) throw new Error('User not found');
    return { ...user, customClaims: { ...user.customClaims } };
  }

  async createUser(input: CreateAuthUser): Promise<AuthUser> {
    this.created.push(input);
    const user: AuthUser = {
      uid: `uid-${this.nextUid++}`,
      email: input.email,
      emailVerified: false,
      customClaims: {},
    };
    this.users.set(user.uid, user);
    return user;
  }

  async deleteUser(uid: string): Promise<void> {
    this.users.delete(uid);
  }

  async setCustomUserClaims(uid: string, claims: Record<string, unknown>): Promise<void> {
    const user = await this.getUser(uid);
    this.users.set(uid, { ...user, customClaims: { ...claims } });
  }

  async generatePasswordResetLink(_: string, continueUrl: string): Promise<string> {
    return `https://firebase.test/reset?continueUrl=${encodeURIComponent(continueUrl)}`;
  }
}

class FakeEmail implements EmailSender {
  readonly messages: InvitationEmail[] = [];
  constructor(private readonly fail = false) {}

  async sendInvitation(message: InvitationEmail): Promise<void> {
    if (this.fail) throw new Error('provider unavailable');
    this.messages.push(message);
  }
}

class MemoryInvitationStore implements InvitationStore {
  private readonly invitations = new Map<string, InvitationRecord>();

  async reserve(input: ReservationInput): Promise<Reservation> {
    const id = `inv_${input.idempotencyHash}`;
    const existing = this.invitations.get(id);
    if (existing) return { invitation: copy(existing), created: false };
    const invitation: InvitationRecord = {
      id,
      ...input,
      role: 'SOCIETE',
      status: 'reserved',
      emailAttempts: 0,
      createdAt: new Date(),
      updatedAt: new Date(),
    };
    this.invitations.set(id, invitation);
    return { invitation: copy(invitation), created: true };
  }

  async get(invitationId: string): Promise<InvitationRecord | null> {
    const invitation = this.invitations.get(invitationId);
    return invitation ? copy(invitation) : null;
  }

  async markProvisioned(invitationId: string, uid: string): Promise<InvitationRecord> {
    return this.update(invitationId, { uid, status: 'provisioned' });
  }

  async markFailed(invitationId: string, reason: string): Promise<void> {
    this.update(invitationId, { status: 'failed', lastEmailError: reason });
  }

  async markEmailSent(invitationId: string): Promise<void> {
    const invitation = this.mustGet(invitationId);
    this.update(invitationId, { status: 'email_sent', emailAttempts: invitation.emailAttempts + 1, lastEmailError: undefined });
  }

  async markEmailFailed(invitationId: string, reason: string): Promise<void> {
    const invitation = this.mustGet(invitationId);
    this.update(invitationId, { status: 'email_failed', emailAttempts: invitation.emailAttempts + 1, lastEmailError: reason });
  }

  async beginCompletion(invitationId: string, uid: string): Promise<CompletionStart> {
    const invitation = this.mustGet(invitationId);
    if (invitation.uid !== uid) throw new Error('Invitation does not belong to this user.');
    if (invitation.status === 'activated') return { invitation: copy(invitation), alreadyActivated: true };
    this.update(invitationId, { status: 'activation_started', activationUid: uid });
    return { invitation: copy(this.mustGet(invitationId)), alreadyActivated: false };
  }

  async finishCompletion(invitationId: string, uid: string): Promise<void> {
    this.update(invitationId, { status: 'activated', activationUid: uid });
  }

  private update(invitationId: string, values: Partial<InvitationRecord>): InvitationRecord {
    const next = { ...this.mustGet(invitationId), ...values, updatedAt: new Date() };
    this.invitations.set(invitationId, next);
    return copy(next);
  }

  private mustGet(invitationId: string): InvitationRecord {
    const invitation = this.invitations.get(invitationId);
    if (!invitation) throw new Error('Invitation not found');
    return invitation;
  }
}

function copy(invitation: InvitationRecord): InvitationRecord {
  return { ...invitation, createdAt: new Date(invitation.createdAt), updatedAt: new Date(invitation.updatedAt) };
}
