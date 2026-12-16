import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  arrayUnion,
  collection,
  doc,
  getDoc,
  getDocs,
  query,
  runTransaction,
  setDoc,
  updateDoc,
  where,
  serverTimestamp,
} from 'firebase/firestore';

const here = path.dirname(fileURLToPath(import.meta.url));
const projectId = 'residry-firestore-rules-test';
const rules = fs.readFileSync(path.join(here, '..', '..', 'firestore.rules'), 'utf8');
let testEnv;

const residentAuth = (uid) => ({ uid, token: { role: 'RESIDENT' } });
const adminAuth = { uid: 'admin-uid', token: { role: 'ADMIN', residentAdmin: true } };

async function seed() {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await setDoc(doc(db, 'users', 'resident-a'), {
      firstName: 'Resident', lastName: 'A', email: 'a@example.com',
      phone: '+216 20 000 001', role: 'Résident',
    });
    await setDoc(doc(db, 'users', 'resident-b'), {
      firstName: 'Resident', lastName: 'B', email: 'b@example.com',
      phone: '+216 20 000 002', role: 'Résident',
    });
    await setDoc(doc(db, 'users', 'resident-c'), {
      firstName: 'Resident', lastName: 'C', email: 'c@example.com',
      phone: '+216 20 000 003', role: 'RESIDENT',
    });
    await setDoc(doc(db, 'residences', 'res-1'), {
      name: 'Test Residence', address: '1 Test Street', city: 'Tunis',
      capacity: 20, latitude: 36.8, longitude: 10.1, radius: 300, status: 'active',
    });
    await setDoc(doc(db, 'apartments', 'apt-1'), {
      residenceId: 'res-1', number: 'A-1', floor: '1', capacity: 2,
      residentIds: ['resident-a'],
    });
    await setDoc(doc(db, 'apartments', 'apt-full'), {
      residenceId: 'res-1', number: 'A-2', floor: '1', capacity: 1,
      residentIds: ['resident-a'],
    });
    await setDoc(doc(db, 'apartmentMetadata', 'apt-1'), {
      residenceId: 'res-1', number: 'A-1', floor: '1', capacity: 2,
      isAvailable: true,
    });
    await setDoc(doc(db, 'apartmentMetadata', 'apt-full'), {
      residenceId: 'res-1', number: 'A-2', floor: '1', capacity: 1,
      isAvailable: false,
    });
    await setDoc(doc(db, 'apartments', 'apt-concurrent'), {
      residenceId: 'res-1', number: 'A-3', floor: '1', capacity: 1,
      residentIds: [],
    });
    await setDoc(doc(db, 'apartmentMetadata', 'apt-concurrent'), {
      residenceId: 'res-1', number: 'A-3', floor: '1', capacity: 1,
      isAvailable: true,
    });
  });
}

function dbFor(auth) {
  return testEnv.authenticatedContext(auth.uid, auth.token).firestore();
}

async function main() {
  testEnv = await initializeTestEnvironment({ projectId, firestore: { rules } });
  try {
    await seed();

    const residentA = dbFor(residentAuth('resident-a'));
    const residentB = dbFor(residentAuth('resident-b'));
    const residentC = dbFor({ uid: 'resident-c', token: {} });
    const admin = dbFor(adminAuth);

    await assertSucceeds(getDoc(doc(residentA, 'users', 'resident-a')));
    await assertFails(getDoc(doc(residentA, 'users', 'resident-b')));
    await assertSucceeds(updateDoc(doc(residentA, 'users', 'resident-a'), {
      firstName: 'Updated', phone: '+216 20 000 010',
    }));
    await assertFails(updateDoc(doc(residentA, 'users', 'resident-a'), { role: 'ADMIN' }));
    await assertFails(updateDoc(doc(residentA, 'users', 'resident-b'), { firstName: 'Stolen' }));
    await assertFails(setDoc(doc(residentA, 'users', 'new-admin'), {
      role: 'ADMIN', username: 'attacker', email: 'attacker@example.com',
      updatedAt: serverTimestamp(),
    }));
    await assertSucceeds(getDocs(query(
      collection(residentC, 'residences'),
      where('status', '==', 'active'),
    )));
    await assertSucceeds(getDoc(doc(residentC, 'apartmentMetadata', 'apt-1')));
    await assertFails(updateDoc(doc(residentC, 'users', 'resident-c'), {
      role: 'ADMIN',
    }));
    await assertSucceeds(setDoc(doc(residentC, 'associationRequests', 'request-c'), {
      residentUid: 'resident-c', residentName: 'Resident C', residenceId: 'res-1',
      apartmentId: 'apt-1', status: 'pending', createdAt: serverTimestamp(),
    }));

    const activeResidences = query(collection(residentA, 'residences'), where('status', '==', 'active'));
    await assertSucceeds(getDocs(activeResidences));
    await assertFails(getDoc(doc(residentA, 'apartments', 'apt-1')));
    await assertFails(getDoc(doc(residentB, 'apartments', 'apt-1')));
    await assertSucceeds(getDoc(doc(residentA, 'apartmentMetadata', 'apt-1')));
    await assertSucceeds(getDocs(query(
      collection(residentA, 'apartmentMetadata'),
      where('residenceId', '==', 'res-1'),
    )));
    await assertFails(updateDoc(doc(residentA, 'apartmentMetadata', 'apt-1'), { isAvailable: false }));
    await assertSucceeds(getDoc(doc(admin, 'apartments', 'apt-1')));
    await assertSucceeds(runTransaction(admin, async (transaction) => {
      transaction.set(doc(admin, 'apartments', 'apt-created'), {
        residenceId: 'res-1', number: 'A-4', floor: '1', capacity: 2,
        residentIds: [],
      });
      transaction.set(doc(admin, 'apartmentMetadata', 'apt-created'), {
        residenceId: 'res-1', number: 'A-4', floor: '1', capacity: 2,
        isAvailable: true,
      });
    }));
    await assertFails(setDoc(doc(admin, 'apartments', 'apt-without-metadata'), {
      residenceId: 'res-1', number: 'A-5', floor: '1', capacity: 2,
      residentIds: [],
    }));

    const request = doc(residentA, 'associationRequests', 'request-1');
    await assertSucceeds(setDoc(request, {
      residentUid: 'resident-a', residentName: 'Resident A', residenceId: 'res-1',
      apartmentId: 'apt-1', status: 'pending', createdAt: serverTimestamp(),
    }));
    await assertSucceeds(getDoc(request));
    await assertFails(getDoc(doc(residentB, 'associationRequests', 'request-1')));
    await assertSucceeds(getDocs(query(
      collection(residentA, 'associationRequests'),
      where('residentUid', '==', 'resident-a'),
    )));
    await assertFails(getDocs(query(
      collection(residentB, 'associationRequests'),
      where('residentUid', '==', 'resident-a'),
    )));

    await assertFails(setDoc(doc(residentB, 'associationRequests', 'bad-request'), {
      residentUid: 'resident-b', residentName: 'Resident B', residenceId: 'res-1',
      apartmentId: 'apt-full', status: 'pending', createdAt: serverTimestamp(),
    }));

    await assertSucceeds(runTransaction(admin, async (transaction) => {
      transaction.update(doc(admin, 'apartments', 'apt-1'), {
        residentIds: arrayUnion('resident-b'),
      });
      transaction.update(doc(admin, 'apartmentMetadata', 'apt-1'), {
        isAvailable: false,
      });
      transaction.update(doc(admin, 'associationRequests', 'request-1'), {
        status: 'approved', reviewedBy: 'admin-uid', reviewedAt: serverTimestamp(),
      });
    }));
    await assertFails(updateDoc(doc(residentA, 'apartments', 'apt-1'), {
      residentIds: arrayUnion('resident-b'),
    }));
    await assertFails(updateDoc(doc(admin, 'apartments', 'apt-full'), {
      residentIds: ['resident-a', 'resident-b'],
    }));
    await assertFails(updateDoc(doc(admin, 'apartmentMetadata', 'apt-1'), {
      isAvailable: true,
    }));

    const concurrent = await Promise.allSettled([
      runTransaction(admin, async (transaction) => {
        transaction.update(doc(admin, 'apartments', 'apt-concurrent'), {
          residentIds: arrayUnion('resident-a'),
        });
        transaction.update(doc(admin, 'apartmentMetadata', 'apt-concurrent'), {
          isAvailable: false,
        });
      }),
      runTransaction(admin, async (transaction) => {
        transaction.update(doc(admin, 'apartments', 'apt-concurrent'), {
          residentIds: arrayUnion('resident-b'),
        });
        transaction.update(doc(admin, 'apartmentMetadata', 'apt-concurrent'), {
          isAvailable: false,
        });
      }),
    ]);
    assert.equal(concurrent.filter((result) => result.status === 'fulfilled').length, 1);

    await assertSucceeds(getDoc(doc(admin, 'users', 'resident-b')));
    await assertSucceeds(updateDoc(doc(admin, 'users', 'resident-b'), { phone: '+216 20 000 099' }));
    console.log('Firestore rules tests passed.');
  } finally {
    await testEnv.cleanup();
  }
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
