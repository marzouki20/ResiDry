import { applicationDefault, getApps, initializeApp } from 'firebase-admin/app';
import { getAuth, type UserRecord } from 'firebase-admin/auth';

import type { AppConfig } from '../config.js';
import type { CustomClaims, VerifiedIdentity } from '../domain.js';
import type { AuthUser, CreateAuthUser, FirebaseAuthGateway } from './firebase_gateway.js';

function asAuthUser(user: UserRecord): AuthUser {
  return {
    uid: user.uid,
    email: user.email,
    emailVerified: user.emailVerified,
    customClaims: user.customClaims ?? {},
  };
}

export class FirebaseAdminGateway implements FirebaseAuthGateway {
  constructor(private readonly projectId: string) {
    if (getApps().length === 0) {
      initializeApp({ credential: applicationDefault(), projectId });
    }
  }

  private get auth() {
    return getAuth();
  }

  async verifyIdToken(idToken: string, checkRevoked: boolean): Promise<VerifiedIdentity> {
    const decoded = await this.auth.verifyIdToken(idToken, checkRevoked);
    return { uid: decoded.uid, email: decoded.email, claims: decoded };
  }

  async getUserByEmail(email: string): Promise<AuthUser | null> {
    try {
      return asAuthUser(await this.auth.getUserByEmail(email));
    } catch (error: unknown) {
      if (typeof error === 'object' && error !== null && 'code' in error && error.code === 'auth/user-not-found') {
        return null;
      }
      throw error;
    }
  }

  async getUser(uid: string): Promise<AuthUser> {
    return asAuthUser(await this.auth.getUser(uid));
  }

  async createUser(input: CreateAuthUser): Promise<AuthUser> {
    return asAuthUser(await this.auth.createUser(input));
  }

  deleteUser(uid: string): Promise<void> {
    return this.auth.deleteUser(uid);
  }

  setCustomUserClaims(uid: string, claims: CustomClaims): Promise<void> {
    return this.auth.setCustomUserClaims(uid, claims);
  }

  generatePasswordResetLink(email: string, continueUrl: string): Promise<string> {
    return this.auth.generatePasswordResetLink(email, {
      url: continueUrl,
      handleCodeInApp: false,
    });
  }
}

export function createFirebaseAdminGateway(config: AppConfig): FirebaseAdminGateway {
  return new FirebaseAdminGateway(config.firebaseProjectId);
}
