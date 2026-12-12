import test from 'node:test';
import assert from 'node:assert/strict';
import { generateKeyPairSync, sign, randomBytes } from 'node:crypto';
import { once } from 'node:events';
import { appleIdentityVerifier, appleKeySource } from '../apple-identity.mjs';
import { authPreview } from '../auth-preview.mjs';
import { HuzurStore } from '../store.mjs';

const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
const wrongKey = generateKeyPairSync('rsa', { modulusLength: 2048 }).privateKey;
const jwk = { ...publicKey.export({ format: 'jwk' }), kid: 'test-key', alg: 'RS256', use: 'sig' };
const audience = 'com.ilahi.tefekkur.ilahiTefekkur';
const clock = 1_800_000_000_000;
const now = () => clock;
const encode = value => Buffer.from(JSON.stringify(value)).toString('base64url');
const verifier = appleIdentityVerifier({ audience, now, keySource: async () => jwk });

function jwt(nonce, changes = {}, key = privateKey, headerChanges = {}) {
  const payload = {
    iss: 'https://appleid.apple.com', aud: audience, sub: 'test-apple-subject',
    iat: clock / 1000, exp: clock / 1000 + 300, nonce, ...changes,
  };
  const unsigned = encode({ alg: 'RS256', kid: jwk.kid, ...headerChanges }) + '.' + encode(payload);
  return unsigned + '.' + sign('RSA-SHA256', Buffer.from(unsigned), key).toString('base64url');
}

test('Valid signed Apple-style identity token', async () => {
  const nonce = randomBytes(32).toString('base64url');
  assert.deepEqual(await verifier(jwt(nonce), nonce), { subject: 'test-apple-subject' });
});

test('Wrong signature, issuer, audience, expiry, nonce and algorithm are rejected', async () => {
  const nonce = randomBytes(32).toString('base64url');
  for (const token of [
    jwt(nonce, {}, wrongKey), jwt(nonce, { iss: 'https://example.com' }),
    jwt(nonce, { aud: 'another-app' }), jwt(nonce, { exp: clock / 1000 }),
    jwt(nonce, { nonce: 'different' }), jwt(nonce, { iat: clock / 1000 + 1000 }),
    jwt(nonce, {}, privateKey, { alg: 'none' }),
    jwt(nonce, {}, privateKey, { kid: 'unknown' }),
  ]) await assert.rejects(verifier(token, nonce));
});

test('Apple key fetches are coalesced and unknown IDs do not trigger repeated fetches', async () => {
  let calls = 0;
  const source = appleKeySource({ now, fetchImpl: async (url) => {
    assert.equal(url, 'https://appleid.apple.com/auth/keys');
    calls++;
    return { ok: true, json: async () => ({ keys: [jwk] }) };
  } });
  await Promise.all([source(jwk.kid), source(jwk.kid)]);
  await assert.rejects(source('unknown'));
  assert.equal(calls, 1);
});

test('HTTP preview: one-time nonce, protected routes, quota and logout', async (t) => {
  const store = new HuzurStore(':memory:', { now });
  const server = authPreview({ store, verifyIdentity: verifier, now });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(async () => { await new Promise(resolve => server.close(resolve)); store.close(); });
  const root = 'http://127.0.0.1:' + server.address().port;
  const post = (path, data, token) => fetch(root + path, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: 'Bearer ' + token } : {}) },
    body: JSON.stringify(data),
  });
  assert.equal((await fetch(root + '/v1/me')).status, 401);
  const response = await post('/v1/auth/challenge', {});
  assert.equal(response.status, 201);
  assert.equal(response.headers.get('cache-control'), 'no-store');
  const { nonce } = await response.json();
  assert.equal((await post('/v1/auth/apple', { nonce, identityToken: jwt(nonce, {}, wrongKey) })).status, 401);
  const payload = { nonce, identityToken: jwt(nonce) };
  const raced = await Promise.all([post('/v1/auth/apple', payload), post('/v1/auth/apple', payload)]);
  assert.deepEqual(raced.map(r => r.status).sort(), [200, 401]);
  const { token, accountId } = await raced.find(r => r.status === 200).json();
  const headers = { Authorization: 'Bearer ' + token };
  assert.equal((await (await fetch(root + '/v1/me', { headers })).json()).accountId, accountId);
  assert.equal((await (await fetch(root + '/v1/ai/quota', { headers })).json()).available, 3);
  assert.equal((await post('/v1/auth/logout', {}, token)).status, 200);
  assert.equal((await fetch(root + '/v1/me', { headers })).status, 401);
});

test('Expired nonce cannot establish a session', async (t) => {
  let time = clock;
  const localNow = () => time;
  const store = new HuzurStore(':memory:', { now: localNow });
  const server = authPreview({ store, verifyIdentity: verifier, now: localNow });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(async () => { await new Promise(resolve => server.close(resolve)); store.close(); });
  const url = 'http://127.0.0.1:' + server.address().port;
  const post = (path, data) => fetch(url + path, { method: 'POST',
    headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data) });
  const { nonce } = await (await post('/v1/auth/challenge', {})).json();
  time += 300_000;
  assert.equal((await post('/v1/auth/apple', { nonce, identityToken: jwt(nonce) })).status, 401);
});
