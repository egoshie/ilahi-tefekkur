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

test('New presentation preferences accept only bounded choices', () => {
  const value = {detail: 'brief', format: 'steps', answerLanguage: 'ar', learning: 'examples'};
  assert.deepEqual(validatePreferences(value), value);
  assert.throws(() => validatePreferences({...value, learning: 'private'}), TypeError);
  assert.throws(() => validatePreferences({...value, answerLanguage: 'invalid'}), TypeError);
});
