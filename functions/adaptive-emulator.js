'use strict';
// Run only inside firebase emulators:exec --only firestore with a demo project.
const test = require('node:test');
const assert = require('node:assert/strict');
const env = process.env;
if (!/^127\.0\.0\.1:\d+$/.test(env.FIRESTORE_EMULATOR_HOST) ||
    !env.GCLOUD_PROJECT?.startsWith('demo-')) throw Error('Local emulator required');
const fn = require('./index');
const db = require('firebase-admin/firestore').getFirestore();
const {removePersonalData} = require('./adaptive-preferences');
const a = 'fixture-account-a';
const b = 'fixture-account-b';
const invoke = (name, uid, data, reviewer = false, app = {}) => fn[name].run({
  auth: {uid, token: {firebase: {sign_in_provider: 'apple.com'}, huzurSourceReviewer: reviewer}},
  app, data: {owner: uid, ...data},
});
const read = {action: 'read'};
const save = {action: 'save', expectedRevision: 0,
  preferences: {detail: 'brief', format: 'steps'}};

test('Only attested calls. No direct client reads or writes', async () => {
  await assert.rejects(invoke('adaptivePreferences', a, read, false, null));
  await assert.rejects(invoke('adaptivePreferences', a, read, false, {alreadyConsumed: true}));
  const base = 'http://' + env.FIRESTORE_EMULATOR_HOST + '/v1/projects/' +
    env.GCLOUD_PROJECT + '/databases/(default)/documents/';
  for (const path of ['adaptivePreferences', 'adaptiveCorrectionCatalog']) {
    const url = base + path + '/' + a;
    assert.equal((await fetch(url)).status, 403);
    assert.equal((await fetch(url, {method: 'PATCH', body: '{"fields":{}}'})).status, 403);
  }
});

test('Two devices contend, stale write cannot revive deletion, account closure wins', async () => {
  await assert.rejects(invoke('adaptivePreferences', a, {...save, owner: b}));
  const op = (data) => invoke('adaptivePreferences', a, data);
  const results = await Promise.allSettled([op(save), op(save)]);
  assert.equal(results.filter((r) => r.status === 'fulfilled').length, 1);
  assert.equal((await op(read)).revision, 1);
  assert.equal((await invoke('adaptivePreferences', b, read)).preferences, null);
  await op({action: 'delete', expectedRevision: 1});
  await assert.rejects(op({...save, expectedRevision: 1}));
  assert.equal((await op(read)).preferences, null);
  await removePersonalData(db, a);
  await assert.rejects(op(save));
  assert.equal((await db.collection('adaptivePreferences').doc(a).get()).exists, false);
});

test('Anonymous reference requires explicit consent and verified admin review', async () => {
  const op = (data, admin = false) => invoke('adaptiveCorrections', b, data, admin);
  const entry = {action: 'submit', chapter: 2, verse: 153, topic: 0, consent: true};
  await assert.rejects(op({...entry, consent: false}));
  await assert.rejects(op({...entry, chat: 'private'}));
  await op(entry);
  const pending = {action: 'pending'};
  await assert.rejects(op(pending));
  const [proposal] = (await op(pending, true)).proposals;
  assert.equal(proposal.uid, undefined);
  assert.deepEqual((await op(read)).topics, []);
  const approve = {action: 'approve', expectedRevision: 0, id: proposal.id, verified: true};
  await assert.rejects(op(approve));
  await op(approve, true);
  assert.equal((await op(read)).topics[0].refs[0].verse, 153);
  await op({action: 'rollback', topic: 0, expectedRevision: 1, target: 0}, true);
  assert.deepEqual((await op(read)).topics, []);
  await op({action: 'rollback', topic: 0, expectedRevision: 2, target: 1}, true);
  assert.equal((await op(read)).topics[0].revision, 3);
  await op(entry);
  const [next] = (await op(pending, true)).proposals;
  await op({action: 'reject', id: next.id}, true);
  await assert.rejects(op({...approve, id: next.id, expectedRevision: 3}, true));
});

test('Google identity is supported with attestation and strict owner binding', async () => {
  const login = (provider, owner) => fn.adaptivePreferences.run({
    auth: {uid: b, token: {firebase: {sign_in_provider: provider}}},
    app: {}, data: {owner, ...read},
  });
  await login('google.com', b);
  await assert.rejects(login('google.com', a));
  await assert.rejects(login('anonymous', b));
});
