import type { CustomClaims, VerifiedIdentity } from '../domain.js';

export type CreateAuthUser = {
  email: string;
  displayName?: string;
  password: string;
};

export type AuthUser = {
  uid: string;
  email?: string;
  emailVerified: boolean;
  customClaims: CustomClaims;
};

export interface FirebaseAuthGateway {
  verifyIdToken(idToken: string, checkRevoked: boolean): Promise<VerifiedIdentity>;
  getUserByEmail(email: string): Promise<AuthUser | null>;
  getUser(uid: string): Promise<AuthUser>;
  createUser(input: CreateAuthUser): Promise<AuthUser>;
  deleteUser(uid: string): Promise<void>;
  setCustomUserClaims(uid: string, claims: CustomClaims): Promise<void>;
  generatePasswordResetLink(email: string, continueUrl: string): Promise<string>;
}
