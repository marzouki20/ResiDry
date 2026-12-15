import Fastify, { type FastifyInstance } from 'fastify';
import { z } from 'zod';

import type { AppConfig } from '../config.js';
import type { EmailSender } from '../email/email_sender.js';
import type { FirebaseAuthGateway } from '../firebase/firebase_gateway.js';
import type { InvitationStore } from '../invitations/invitation_store.js';
import {
  AuthorizationError,
  ConflictError,
  InvitationService,
  InvalidActivationError,
  NotFoundError,
} from '../invitations/invitation_service.js';
import { authenticateRequest } from './authentication.js';

const invitationBody = z
  .object({
    email: z.string().trim().email().max(320),
    managerName: z.string().trim().min(1).max(120).optional(),
  })
  .strict();

const completeBody = z.object({}).strict();

export type BackendDependencies = {
  auth: FirebaseAuthGateway;
  invitations: InvitationStore;
  email: EmailSender;
  config: Pick<AppConfig, 'invitationContinueUrl'>;
};

export function buildApp(dependencies: BackendDependencies): FastifyInstance {
  const app = Fastify({ logger: true });
  const service = new InvitationService(
    dependencies.auth,
    dependencies.invitations,
    dependencies.email,
    dependencies.config,
  );

  app.post('/v1/admin/company-invitations', async (request, reply) => {
    const identity = await authenticateRequest(request, dependencies.auth);
    const body = invitationBody.parse(request.body);
    const idempotencyKey = request.headers['idempotency-key'];
    if (typeof idempotencyKey !== 'string' || idempotencyKey.trim().length < 16 || idempotencyKey.length > 200) {
      return reply.code(400).send({ error: 'A 16-200 character Idempotency-Key header is required.' });
    }
    const invitation = await service.create(identity, { ...body, idempotencyKey: idempotencyKey.trim() });
    return reply.code(invitation.status === 'email_failed' ? 202 : 201).send(toResponse(invitation));
  });

  app.post('/v1/admin/company-invitations/:invitationId/resend', async (request, reply) => {
    const identity = await authenticateRequest(request, dependencies.auth);
    const invitationId = z.string().regex(/^inv_[a-f0-9]{64}$/).parse((request.params as { invitationId?: string }).invitationId);
    const invitation = await service.resend(identity, invitationId);
    return reply.code(invitation.status === 'email_failed' ? 202 : 200).send(toResponse(invitation));
  });

  app.post('/v1/company-invitations/:invitationId/complete', async (request, reply) => {
    const identity = await authenticateRequest(request, dependencies.auth);
    const invitationId = z.string().regex(/^inv_[a-f0-9]{64}$/).parse((request.params as { invitationId?: string }).invitationId);
    completeBody.parse(request.body ?? {});
    const result = await service.complete(invitationId, identity);
    return reply.code(200).send({
      invitationId: result.invitation.id,
      status: result.invitation.status,
      societeId: result.invitation.societeId,
      emailVerified: result.emailVerified,
    });
  });

  app.setErrorHandler((error, request, reply) => {
    if (error instanceof AuthorizationError) return reply.code(403).send({ error: 'Forbidden.' });
    if (error instanceof NotFoundError) return reply.code(404).send({ error: 'Not found.' });
    if (error instanceof ConflictError) return reply.code(409).send({ error: 'Conflict.' });
    if (error instanceof InvalidActivationError) return reply.code(409).send({ error: 'Invalid invitation state.' });
    if (error instanceof z.ZodError) return reply.code(400).send({ error: 'Invalid request.' });
    request.log.error(error);
    return reply.code(500).send({ error: 'Internal server error.' });
  });

  return app;
}

function toResponse(invitation: { id: string; societeId: string; status: string; email: string }) {
  return {
    invitationId: invitation.id,
    societeId: invitation.societeId,
    status: invitation.status,
    managerEmail: invitation.email,
  };
}
