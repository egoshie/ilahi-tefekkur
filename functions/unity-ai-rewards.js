'use strict';

const crypto = require('node:crypto');

const SID_PATTERN = /^[a-f0-9]{32}$/;
const OID_PATTERN = /^[A-Za-z0-9_-]{1,128}$/;
const TICKET_TTL = 24 * 60 * 60 * 1000;

// The SID is a one-time, opaque ticket, not a Firebase UID.
function newTicketId() {
  return crypto.randomBytes(16).toString('hex');
}

function verifyUnityCallback(query, secret) {
  if (!secret || !query || typeof query !== 'object') return null;
  const {sid, oid, hmac} = query;
  if (typeof sid !== 'string' || !SID_PATTERN.test(sid) ||
      typeof oid !== 'string' || !OID_PATTERN.test(oid) ||
      typeof hmac !== 'string' || !/^[a-fA-F0-9]{32}$/.test(hmac)) {
    return null;
  }
  const keys = Object.keys(query).filter((key) => key !== 'hmac').sort();
  // Reject duplicates (arrays), nested objects and ambiguous delimiters.
  if (keys.length > 12 || keys.some((key) =>
    !/^[a-zA-Z0-9_-]{1,64}$/.test(key) ||
    typeof query[key] !== 'string' ||
    query[key].length > 256 || /[,=]/.test(query[key]))) {
    return null;
  }
  const message = keys.map((key) => `${key}=${query[key]}`).join(',');
  // MD5 HMAC is the signature protocol specified by Unity, not a password hash.
  const expected = crypto.createHmac('md5', secret).update(message).digest();
  if (!crypto.timingSafeEqual(expected, Buffer.from(hmac, 'hex'))) return null;
  return {sid, offerKey: crypto.createHash('sha256').update(oid).digest('hex')};
}

function canReuseTicket(ticket, uid, now) {
  return ticket?.uid === uid && (ticket.status === 'earned' ||
    (ticket.status === 'pending' && Number.isFinite(ticket.expiresAt) &&
     ticket.expiresAt > now));
}

// The caller must apply this decision and create the offer marker atomically.
function canRedeemTicket(ticket, now, offerExists) {
  return !offerExists && typeof ticket?.uid === 'string' &&
    ticket.uid.length > 0 && ticket.status === 'pending' &&
    Number.isFinite(ticket.expiresAt) && ticket.expiresAt > now;
}

module.exports = {
  newTicketId, verifyUnityCallback, canReuseTicket, canRedeemTicket, TICKET_TTL,
};
