import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { HuzurStore } from '../store.mjs';

function fixture(t) {
  const dir = mkdtempSync(join(tmpdir(), 'huzur-test-'));
  const file = join(dir, 'huzur.sqlite');
  let clock = 1000;
  const store = new HuzurStore(file, { now: () => clock, reservationMs: 100 });
  t.after(() => { store.close(); rmSync(dir, { recursive: true, force: true }); });
  return { store, file, tick: (ms) => { clock += ms; } };
}

test('Apple subject maps to a stable account; sessions expire and revoke', (t) => {
  const { store, tick } = fixture(t);
  const id = store.accountForVerifiedAppleSubject('test-subject-a');
  assert.equal(store.accountForVerifiedAppleSubject('test-subject-a'), id);
  assert.notEqual(store.accountForVerifiedAppleSubject('test-subject-b'), id);
  const a = store.issueSession(id, 50);
  assert.equal(store.authenticate(a.token), id);
  assert.equal(store.db.prepare('SELECT token_hash FROM sessions').get().token_hash.length, 64);
  tick(50);
  assert.equal(store.authenticate(a.token), null);
  const b = store.issueSession(id);
  store.revokeSession(b.token);
  assert.equal(store.authenticate(b.token), null);
});

test('Three reservations, no fourth request, no duplicate consumption', (t) => {
  const { store } = fixture(t);
  const id = store.accountForVerifiedAppleSubject('test-a');
  for (let i = 0; i < 3; i++) assert.equal(store.reserve(id, `request-id-${i}`).allowed, true);
  assert.equal(store.reserve(id, 'request-id-0').allowed, false);
  assert.equal(store.reserve(id, 'request-id-3').allowed, false);
  assert.equal(store.finish(id, 'request-id-0', true).changed, true);
  assert.equal(store.finish(id, 'request-id-0', true).changed, false);
  assert.equal(store.quota(id).usedCount, 1);
  store.finish(id, 'request-id-1', false);
  assert.equal(store.reserve(id, 'request-id-3').allowed, true);
});

test('Expired reservations release capacity without affecting completed questions', (t) => {
  const { store, tick } = fixture(t);
  const id = store.accountForVerifiedAppleSubject('test-a');
  store.reserve(id, 'request-id-0');
  store.finish(id, 'request-id-0', true);
  store.reserve(id, 'request-id-1');
  tick(100);
  assert.equal(store.quota(id).available, 2);
  assert.equal(store.finish(id, 'request-id-1', true).changed, false);
  assert.equal(store.quota(id).usedCount, 1);
});

test('Separate accounts and database connections share persistent quota safely', (t) => {
  const { store, file } = fixture(t);
  const a = store.accountForVerifiedAppleSubject('test-a');
  const b = store.accountForVerifiedAppleSubject('test-b');
  const second = new HuzurStore(file, { now: () => 1000, reservationMs: 100 });
  try {
    for (let i = 0; i < 3; i++) assert.equal(store.reserve(a, `request-id-${i}`).allowed, true);
    assert.equal(second.reserve(a, 'request-id-3').allowed, false);
    assert.equal(second.reserve(b, 'request-id-0').allowed, true);
    assert.equal(store.quota(b).reservedCount, 1);
  } finally { second.close(); }
});
