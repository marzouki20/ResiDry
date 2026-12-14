import type { FastifyRequest } from 'fastify';

import type { VerifiedIdentity } from '../domain.js';
import type { FirebaseAuthGateway } from '../firebase/firebase_gateway.js';
import { AuthorizationError } from '../invitations/invitation_service.js';

export async function authenticateRequest(
  request: FastifyRequest,
  auth: FirebaseAuthGateway,
): Promise<VerifiedIdentity> {
  const header = request.headers.authorization;
  if (!header?.startsWith('Bearer ')) {
    throw new AuthorizationError('A Firebase Bearer token is required.');
  }
  const token = header.substring('Bearer '.length).trim();
  if (!token) throw new AuthorizationError('A Firebase Bearer token is required.');
  return auth.verifyIdToken(token, true);
}
