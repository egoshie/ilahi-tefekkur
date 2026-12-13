'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const {
  newTicketId, verifyUnityCallback, canReuseTicket, canRedeemTicket, TICKET_TTL,
} = require('../unity-ai-rewards');

const secret = 'test-only-signing-secret';
const sid = '0123456789abcdef0123456789abcdef';

function signed(params) {
  const message = Object.keys(params).sort()
    .map((key) => `${key}=${params[key]}`).join(',');
  return {...params, hmac: crypto.createHmac('md5', secret)
    .update(message).digest('hex')};
}

test('signed Unity callback includes every parameter and hides raw offer ID', () => {
  const params = signed({sid, oid: 'offer-1', campaign: 'test'});
  const result = verifyUnityCallback(params, secret);
  assert.equal(result.sid, sid);
  assert.equal(result.offerKey.length, 64);
  assert.equal(verifyUnityCallback({...params, campaign: 'other'}, secret), null);
  assert.equal(verifyUnityCallback(params, 'wrong'), null);
  assert.equal(verifyUnityCallback(params, ''), null);
});

test('reject malformed or ambiguous query parameters', () => {
  const valid = signed({sid, oid: 'offer-1'});
  for (const query of [
    {...valid, sid: [sid, sid]},
    {...valid, oid: '../offer'},
    {...valid, hmac: 'bad'},
    {...valid, extra: {nested: 'x'}},
    signed({sid, oid: 'offer-1', extra: 'a,b=c'}),
  ]) {
    assert.equal(verifyUnityCallback(query, secret), null);
  }
});

test('opaque ticket IDs are random and do not contain the UID', () => {
  const first = newTicketId();
  assert.match(first, /^[a-f0-9]{32}$/);
  assert.notEqual(first, newTicketId());
});

test('only pending, unexpired tickets and previously unseen offers redeem', () => {
  const now = 10000;
  const ticket = {uid: 'owner-a', status: 'pending', expiresAt: now + TICKET_TTL};
  assert.equal(canRedeemTicket(ticket, now, false), true);
  assert.equal(canRedeemTicket(ticket, now, true), false);
  assert.equal(canRedeemTicket({...ticket, status: 'earned'}, now, false), false);
  assert.equal(canRedeemTicket(ticket, ticket.expiresAt, false), false);
  assert.equal(canRedeemTicket(undefined, now, false), false);
  assert.equal(canReuseTicket(ticket, 'owner-a', now), true);
  assert.equal(canReuseTicket(ticket, 'owner-b', now), false);
  assert.equal(canReuseTicket(ticket, 'owner-a', ticket.expiresAt), false);
  assert.equal(canReuseTicket({...ticket, status: 'earned'}, 'owner-a',
    ticket.expiresAt + 1), true);
});
