'use strict';

const {test} = require('node:test');
const assert = require('node:assert/strict');
const {updateQuota} = require('../ai-quota');
const functions = require('../index');

test('quota calls load on Admin 14 and reject missing or reused credentials', async () => {
  const call = functions.reserveFreeAiQuestion.run;
  const auth = {uid: 'apple-id'};
  await assert.rejects(call({}), {code: 'unauthenticated'});
  await assert.rejects(call({auth}), {code: 'permission-denied'});
  await assert.rejects(call({auth, app: {alreadyConsumed: true}}), {code: 'permission-denied'});
  await assert.rejects(call({auth, app: {}}), {code: 'invalid-argument'});
});

test('failed calls release only their reservation and successful retries count once', () => {
  let state;
  const apply = (op, id) => {
    const next = updateQuota(state, op, 'ai-request-' + id);
    state = next.state;
    return next.response;
  };
  assert.equal(apply('reserve', 1).completedCount, 0);
  assert.equal(apply('reserve', 1).usedCount, 1);
  assert.equal(apply('reserve', 2).usedCount, 2);
  assert.equal(apply('release', 1).usedCount, 1);
  assert.equal(apply('complete', 1).completed, false);
  assert.equal(apply('complete', 2).completedCount, 1);
  assert.equal(apply('complete', 2).completedCount, 1);
  assert.equal(apply('reserve', 2).allowed, false);
  assert.equal(apply('reserve', 3).allowed, true);
  assert.equal(apply('reserve', 4).allowed, true);
  assert.equal(apply('reserve', 5).allowed, false);
  assert.equal(apply('release', 3).completedCount, 1);
  assert.equal(apply('reserve', 5).allowed, true);
  assert.equal(apply('complete', 4).usedCount, 3);
  assert.equal(apply('complete', 5).completedCount, 3);
  assert.equal(apply('reserve', 6).allowed, false);
});

test('expired or invalid reservations do not charge; legacy usage is retained', () => {
  const id = 'ai-1234567890';
  const data = {completedCount: 2, reservations: {[id]: 1, 'bad-date-1234': Infinity}};
  const {response} = updateQuota(data, 'complete', id, 900001);
  assert.equal(response.completed, false);
  assert.equal(response.completedCount, 2);
  assert.equal(response.remaining, 1);
  assert.throws(() => updateQuota({completedCount: 'bad'}, 'read'));
});

test('unverified password sessions cannot use authenticated legacy calls', async () => {
  for (const name of ['reserveFreeAiQuestion', 'verifyPremium', 'addAmin',
    'syncDhikrBatch', 'adaptivePreferences', 'adaptiveCorrections']) {
    const token = {firebase: {sign_in_provider: 'password'}, email_verified: false};
    await assert.rejects(functions[name].run({auth: {uid: 'fixture', token}, app: {}}),
      {code: 'permission-denied', message: 'Verified account required.'});
  }
});
