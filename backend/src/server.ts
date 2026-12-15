import { getFirestore } from 'firebase-admin/firestore';

import { loadConfig } from './config.js';
import { UnconfiguredEmailSender } from './email/email_sender.js';
import { createFirebaseAdminGateway } from './firebase/admin_gateway.js';
import { FirestoreInvitationStore } from './invitations/firestore_invitation_store.js';
import { buildApp } from './http/app.js';

const config = loadConfig();
const auth = createFirebaseAdminGateway(config);
const app = buildApp({
  auth,
  invitations: new FirestoreInvitationStore(getFirestore()),
  // Replace only at deployment composition with a provider backed by secrets.
  email: new UnconfiguredEmailSender(),
  config,
});

await app.listen({ host: '0.0.0.0', port: config.port });
