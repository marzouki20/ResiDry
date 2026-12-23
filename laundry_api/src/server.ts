import { applicationDefault, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import Stripe from 'stripe';

import { buildApp } from './app.js';
import { loadConfig } from './config.js';
import { BrevoSender, NotificationService } from './notifications.js';
import { PaymentService } from './payments.js';
import { FirestoreLaundryStore } from './store.js';

const config = loadConfig();
initializeApp({ credential: applicationDefault(), projectId: config.projectId });
const auth = getAuth();
const store = new FirestoreLaundryStore(getFirestore());
const sender = new BrevoSender(config.brevo);

const app = buildApp({
  verifyToken: async (token) => (await auth.verifyIdToken(token)).uid,
  payments: new PaymentService(
    store,
    config.stripe && new Stripe(config.stripe.secretKey, { timeout: 15_000, maxNetworkRetries: 1 }),
    config.stripe,
  ),
  notifications: new NotificationService(
    store,
    sender,
    async (uid) => (await auth.getUser(uid)).email ?? null,
    (message) => console.error(message),
  ),
  sender,
  logger: true,
});

await app.listen({ host: '0.0.0.0', port: config.port });
