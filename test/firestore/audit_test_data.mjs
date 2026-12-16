import fs from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import admin from 'firebase-admin';

const argv = process.argv.slice(2);
const valuesFor = (flag) => argv.flatMap((value, index) =>
  value === flag && argv[index + 1] ? [argv[index + 1]] : []);
const residenceIds = valuesFor('--residence');
const apartmentIds = valuesFor('--apartment');
const requestIds = valuesFor('--request');
const userIds = valuesFor('--uid');
const backupArgument = argv.indexOf('--backup');
const backupPath = backupArgument >= 0 ? argv[backupArgument + 1] : null;

if (argv.includes('--delete')) {
  throw new Error('This audit script never deletes data.');
}
if (residenceIds.length === 0 && apartmentIds.length === 0 && requestIds.length === 0 && userIds.length === 0) {
  throw new Error('Provide at least one explicit --residence, --apartment, --request or --uid.');
}
if (!process.env.FIRESTORE_EMULATOR_HOST && process.env.ALLOW_PRODUCTION_TEST_AUDIT !== 'yes') {
  throw new Error(
    'Refusing non-Emulator access. Set ALLOW_PRODUCTION_TEST_AUDIT=yes only for an approved read-only audit.',
  );
}
if (backupArgument >= 0 && !backupPath) throw new Error('--backup requires a file path.');

admin.initializeApp({
  projectId: process.env.GCLOUD_PROJECT ?? 'residry-firestore-rules-test',
});
const db = admin.firestore();

const getByIds = async (collectionName, ids) => {
  if (ids.length === 0) return [];
  const snapshots = await db.getAll(...ids.map((id) => db.collection(collectionName).doc(id)));
  return snapshots.filter((snapshot) => snapshot.exists);
};
const serialize = (value) => {
  if (value?.toDate instanceof Function) return value.toDate().toISOString();
  if (Array.isArray(value)) return value.map(serialize);
  if (value && typeof value === 'object') {
    return Object.fromEntries(Object.entries(value).map(([key, item]) => [key, serialize(item)]));
  }
  return value;
};
const record = (collectionName, snapshot) => ({
  path: `${collectionName}/${snapshot.id}`,
  id: snapshot.id,
  data: serialize(snapshot.data()),
});

const residences = await getByIds('residences', residenceIds);
const apartmentsByResidence = [];
for (const residenceId of residenceIds) {
  const snapshot = await db.collection('apartments').where('residenceId', '==', residenceId).get();
  apartmentsByResidence.push(...snapshot.docs);
}
const apartments = new Map(
  [...(await getByIds('apartments', apartmentIds)), ...apartmentsByResidence]
    .map((snapshot) => [snapshot.id, snapshot]),
);
const allApartmentIds = [...apartments.keys()];
const metadata = await getByIds('apartmentMetadata', allApartmentIds);

const requestMap = new Map(
  (await getByIds('associationRequests', requestIds))
    .map((snapshot) => [snapshot.id, snapshot]),
);
const requestQueries = [
  ...residenceIds.map((id) => ['residenceId', id]),
  ...allApartmentIds.map((id) => ['apartmentId', id]),
  ...userIds.map((id) => ['residentUid', id]),
];
for (const [field, value] of requestQueries) {
  const snapshot = await db
    .collection('associationRequests')
    .where(field, '==', value)
    .get();
  for (const document of snapshot.docs) requestMap.set(document.id, document);
}
const requests = [...requestMap.values()];

const usersByReference = new Map();
for (const userId of userIds) {
  const snapshot = await getByIds('users', [userId]);
  if (snapshot[0]) usersByReference.set(snapshot[0].id, snapshot[0]);
}
for (const residenceId of residenceIds) {
  const snapshot = await db.collection('users').where('residenceId', '==', residenceId).get();
  for (const document of snapshot.docs) usersByReference.set(document.id, document);
}
for (const apartmentId of allApartmentIds) {
  const snapshot = await db.collection('users').where('apartmentId', '==', apartmentId).get();
  for (const document of snapshot.docs) usersByReference.set(document.id, document);
}

const report = {
  generatedAt: new Date().toISOString(),
  readOnly: true,
  counts: {
    residences: residences.length,
    apartments: apartments.size,
    apartmentMetadata: metadata.length,
    associationRequests: requests.length,
    userProfilesReferencingTargets: usersByReference.size,
  },
  documents: {
    residences: residences.map((snapshot) => record('residences', snapshot)),
    apartments: [...apartments.values()].map((snapshot) => record('apartments', snapshot)),
    apartmentMetadata: metadata.map((snapshot) => record('apartmentMetadata', snapshot)),
    associationRequests: requests.map((snapshot) => record('associationRequests', snapshot)),
    users: [...usersByReference.values()].map((snapshot) => ({
      path: `users/${snapshot.id}`,
      id: snapshot.id,
      references: {
        residenceId: snapshot.data().residenceId ?? null,
        apartmentId: snapshot.data().apartmentId ?? null,
      },
    })),
  },
  deletionOrder: [
    'associationRequests test documents',
    'apartmentMetadata documents',
    'apartments documents',
    'residences documents',
    'only explicitly approved USER profile reference fields',
  ],
};

console.log(JSON.stringify(report, null, 2));
if (backupPath) {
  const target = path.resolve(backupPath);
  if (fs.existsSync(target)) throw new Error(`Backup already exists: ${target}`);
  fs.mkdirSync(path.dirname(target), { recursive: true });
  fs.writeFileSync(target, `${JSON.stringify(report, null, 2)}\n`, 'utf8');
  console.error(`Read-only backup written to ${target}`);
}
