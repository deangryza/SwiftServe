const fs = require('node:fs');
const path = require('node:path');
const { before, after, test } = require('node:test');
const { assertFails, assertSucceeds, initializeTestEnvironment } = require('@firebase/rules-unit-testing');
const { doc, getDoc, setDoc, deleteDoc, serverTimestamp } = require('firebase/firestore');
const { ref, uploadBytes, getBytes } = require('firebase/storage');

let environment;
before(async () => {
  const root = path.resolve(__dirname, '..');
  environment = await initializeTestEnvironment({
    projectId: 'swiftserve-rules-test',
    firestore: { rules: fs.readFileSync(path.join(root, 'firestore.rules'), 'utf8') },
    storage: { rules: fs.readFileSync(path.join(root, 'storage.rules'), 'utf8') },
  });
  await environment.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'users/worker-1'), { role: 'worker', accountStatus: 'active' });
    await setDoc(doc(context.firestore(), 'users/client-1'), { role: 'client', accountStatus: 'active' });
  });
});
after(async () => environment.cleanup());

const item = (db, uid = 'worker-1') => doc(db, `worker_portfolios/${uid}/items/sample-1`);
const valid = () => ({
  title: 'Completed repair', kind: 'work',
  storagePath: 'worker_portfolios/worker-1/sample-1', createdAt: serverTimestamp(),
});

test('worker can add and remove their own work sample; client can view it', async () => {
  const worker = environment.authenticatedContext('worker-1');
  const client = environment.authenticatedContext('client-1');
  await assertSucceeds(setDoc(item(worker.firestore()), valid()));
  await assertSucceeds(getDoc(item(client.firestore())));
  await assertFails(deleteDoc(item(client.firestore())));
  await assertSucceeds(deleteDoc(item(worker.firestore())));
});

test('portfolio metadata rejects impersonation and unsupported fields', async () => {
  const worker = environment.authenticatedContext('worker-1');
  const client = environment.authenticatedContext('client-1');
  await assertFails(setDoc(item(client.firestore()), valid()));
  await assertFails(setDoc(item(worker.firestore()), { ...valid(), storagePath: 'worker_verifications/worker-1/id.jpg' }));
  await assertFails(setDoc(item(worker.firestore()), { ...valid(), verified: true }));
});

test('only owner can upload portfolio image and signed-in client can view it', async () => {
  const worker = environment.authenticatedContext('worker-1');
  const client = environment.authenticatedContext('client-1');
  const image = new Uint8Array([0xff, 0xd8, 0xff]);
  const location = 'worker_portfolios/worker-1/sample-1';
  await assertFails(uploadBytes(ref(client.storage(), location), image, { contentType: 'image/jpeg' }));
  await assertFails(uploadBytes(ref(client.storage(), 'worker_portfolios/client-1/sample-1'), image, { contentType: 'image/jpeg' }));
  await assertFails(uploadBytes(ref(worker.storage(), location), image, { contentType: 'application/pdf' }));
  await assertSucceeds(uploadBytes(ref(worker.storage(), location), image, { contentType: 'image/jpeg' }));
  await assertSucceeds(getBytes(ref(client.storage(), location)));
});
