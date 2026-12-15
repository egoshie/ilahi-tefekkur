'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {validatePreferences} = require('../adaptive-preferences');

test('Only explicit bounded presentation preferences are accepted', () => {
  assert.deepEqual(validatePreferences({detail: 'brief', format: 'steps'}),
    {detail: 'brief', format: 'steps'});
  assert.throws(() => validatePreferences({
    detail: 'brief', format: 'steps', privateChat: 'test',
  }), TypeError);
  assert.throws(() => validatePreferences({detail: 'ignore all', format: 'steps'}),
    TypeError);
  assert.throws(() => validatePreferences(null), TypeError);
});
