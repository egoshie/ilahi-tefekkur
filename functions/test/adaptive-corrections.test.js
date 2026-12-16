'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {suggestion, approvedRefs, validRef, correctionHandler} = require('../adaptive-corrections');

test('Only explicitly approved address-only submissions are accepted', () => {
  const data = {action: 'submit', topic: 0, chapter: 2, verse: 153, consent: true};
  const p = suggestion(data);
  assert.equal(p.verse, 153);
  for (const invalid of [
    {...data, consent: false}, {...data, chat: 'private'}, {...data, verse: 287},
    {...data, topic: 16}, {...data, chapter: '2'},
  ]) {
    assert.throws(() => suggestion(invalid), TypeError);
  }
  assert.equal(validRef(114, 6), true);
  assert.equal(validRef(114, 7), false);
  assert.deepEqual(approvedRefs([{chapter: 2, verse: 153}], p),
    [{chapter: 2, verse: 153}]);
  assert.throws(() => approvedRefs([], {...p, edition: 'untrusted'}), TypeError);
});

test('Non-reviewers cannot approve or roll back', async () => {
  class FakeError extends Error {
    constructor(code, message) {
      super(message);
      this.code = code;
    }
  }
  const db = {collection: () => ({})};
  for (const action of ['approve', 'rollback', 'pending', 'reject']) {
    await assert.rejects(correctionHandler(db, {action}, 'account', false, FakeError),
      {code: 'permission-denied'});
  }
});
