import fs from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import admin from 'firebase-admin';

const args = new Set(process.argv.slice(2));
const apply = args.has('--apply');
const backupArgument = process.argv.indexOf('--backup');
const backupPath = backupArgument >= 0 ? process.argv[backupArgument + 1] : null;
const emulator = Boolean(process.env.FIRESTORE_EMULATOR_HOST);

if (!emulator && process.env.ALLOW_PRODUCTION_METADATA_MIGRATION !== 'yes') {
  throw new Error(
    'Refusing non-Emulator access. Set ALLOW_PRODUCTION_METADATA_MIGRATION=yes only after review.',
  );
}
if (apply && !backupPath) {
  throw new Error('An explicit --backup <path> is required with --apply.');
}
if (backupArgument >= 0 && !backupPath) {
  throw new Error('The --backup option requires a file path.');
}

admin.initializeApp({
  projectId: process.env.GCLOUD_PROJECT ?? 'residry-firestore-rules-test',
});
const db = admin.firestore();

function asString(value, field, id) {
  if (typeof value !== 'string' || value.trim().length === 0) {
    throw new Error(`Apartment ${id} has an invalid ${field}.`);
  }
  return value.trim();
}

function metadataFor(document) {
  const data = document.data();
  const id = document.id;
  const residenceId = asString(data.residenceId, 'residenceId', id);
  const number = asString(data.number, 'number', id);
  if (number.length > 40) throw new Error(`Apartment ${id} has an invalid number.`);
  const floor = typeof data.floor === 'string' ? data.floor.trim() : '';
  if (floor.length > 40) throw new Error(`Apartment ${id} has an invalid floor.`);
  if (!Number.isInteger(data.capacity) || data.capacity < 1) {
    throw new Error(`Apartment ${id} has an invalid capacity.`);
  }
  const residentIds = Array.isArray(data.residentIds) ? data.residentIds : [];
  if (!residentIds.every((value) => typeof value === 'string')) {
    throw new Error(`Apartment ${id} has invalid residentIds.`);
  }
  if (residentIds.length > data.capacity) {
    throw new Error(`Apartment ${id} exceeds its capacity.`);
  }
  return {
    residenceId,
    number,
    floor,
    capacity: data.capacity,
    isAvailable: residentIds.length < data.capacity,
  };
}

function serialize(value) {
  if (value?.toDate instanceof Function) return value.toDate().toISOString();
  if (Array.isArray(value)) return value.map(serialize);
  if (value && typeof value === 'object') {
    return Object.fromEntries(Object.entries(value).map(([key, item]) => [key, serialize(item)]));
  }
  return value;
}

const apartments = await db.collection('apartments').get();
const records = apartments.docs.map((document) => ({
  id: document.id,
  source: serialize(document.data()),
  metadata: metadataFor(document),
}));
const residenceIds = [...new Set(records.map((record) => record.metadata.residenceId))];
const residenceSnapshots = residenceIds.length === 0
  ? []
  : await db.getAll(
      ...residenceIds.map((id) => db.collection('residences').doc(id)),
    );
const missingResidences = residenceSnapshots
  .filter((snapshot) => !snapshot.exists)
  .map((snapshot) => snapshot.id);
if (missingResidences.length > 0) {
  throw new Error(`Migration aborted; missing residences: ${missingResidences.join(', ')}`);
}
const existingMetadata = await db.collection('apartmentMetadata').get();

if (backupPath) {
  const target = path.resolve(backupPath);
  if (fs.existsSync(target)) throw new Error(`Backup already exists: ${target}`);
  fs.mkdirSync(path.dirname(target), { recursive: true });
  fs.writeFileSync(
    target,
    `${JSON.stringify({
      generatedAt: new Date().toISOString(),
      apartments: records,
      existingMetadata: existingMetadata.docs.map((document) => ({
        id: document.id,
        data: serialize(document.data()),
      })),
    }, null, 2)}\n`,
    'utf8',
  );
  console.log(`Backup written to ${target}`);
}

console.log(`${apply ? 'Validated' : 'Dry-run'} ${records.length} apartment records.`);
if (!apply) {
  console.log('No Firestore writes performed. Use --apply and --backup <new-file> after review.');
  process.exit(0);
}

let batch = db.batch();
let pending = 0;
for (const record of records) {
  batch.set(db.collection('apartmentMetadata').doc(record.id), record.metadata);
  pending += 1;
  if (pending === 400) {
    await batch.commit();
    batch = db.batch();
    pending = 0;
  }
}
if (pending > 0) await batch.commit();

const written = await db.collection('apartmentMetadata').get();
const byId = new Map(written.docs.map((document) => [document.id, document.data()]));
for (const record of records) {
  const actual = byId.get(record.id);
  if (JSON.stringify(actual) !== JSON.stringify(record.metadata)) {
    throw new Error(`Verification failed for apartmentMetadata/${record.id}.`);
  }
}
console.log(`Migration and verification completed for ${records.length} apartments.`);
