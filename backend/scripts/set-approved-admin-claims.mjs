import { applicationDefault, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import readline from 'node:readline/promises';
import { stdin as input, stdout as output } from 'node:process';

const PROJECT_ID = 'residry-f6dbc';
const TARGET_UID = 'V57kNLrSRmTDIuRih3YVU3QV2kp1';
const CONFIRMATION = `GRANT ADMIN CLAIMS TO ${TARGET_UID}`;

initializeApp({
  credential: applicationDefault(),
  projectId: PROJECT_ID,
});

const auth = getAuth();
const user = await auth.getUser(TARGET_UID);

console.log(`Project: ${PROJECT_ID}`);
console.log(`Verified UID: ${user.uid}`);
console.log(`Email: ${user.email ?? '(no email)'}`);
console.log('Existing custom claims:', JSON.stringify(user.customClaims ?? {}));
console.log('Requested changes: role=ADMIN, residentAdmin=true');
console.log('All existing custom claims will be preserved.');

const rl = readline.createInterface({ input, output });
const answer = await rl.question(`Type exactly "${CONFIRMATION}" to continue: `);
rl.close();

if (answer.trim() !== CONFIRMATION) {
  console.log('Confirmation did not match. No changes were made.');
  process.exit(0);
}

const mergedClaims = {
  ...(user.customClaims ?? {}),
  role: 'ADMIN',
  residentAdmin: true,
};

await auth.setCustomUserClaims(TARGET_UID, mergedClaims);

const verifiedUser = await auth.getUser(TARGET_UID);
console.log(`Claims updated for UID ${verifiedUser.uid}.`);
console.log('Updated custom claims:', JSON.stringify(verifiedUser.customClaims ?? {}));
console.log('The user must sign in again or refresh their ID token before Flutter sees the new claims.');
