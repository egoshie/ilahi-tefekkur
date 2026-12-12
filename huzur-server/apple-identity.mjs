import { createPublicKey, verify } from 'node:crypto';

const issuer = 'https://appleid.apple.com';
const b64 = /^[A-Za-z0-9_-]+$/;
const invalid = () => new Error('Apple identity token invalid');

function parsePart(part) {
  if (!b64.test(part)) throw invalid();
  const value = JSON.parse(Buffer.from(part, 'base64url').toString('utf8'));
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw invalid();
  return value;
}

// Fetch keys only from Apple's fixed HTTPS endpoint. Cache, bound and
// coalesce refreshes; unknown key IDs cannot force an unbounded fetch loop.
export function appleKeySource({ fetchImpl = fetch, now = Date.now } = {}) {
  let keys = [], expires = 0, attempted = false, lastAttempt = 0, pending;
  async function refresh() {
    if (pending) return pending;
    if (attempted && now() - lastAttempt < 30_000) return;
    attempted = true;
    lastAttempt = now();
    pending = (async () => {
      const response = await fetchImpl(issuer + '/auth/keys', {
        redirect: 'error',
        signal: AbortSignal.timeout(5000),
        headers: { Accept: 'application/json' },
      });
      if (!response.ok) throw new Error('Apple key service unavailable');
      const data = await response.json();
      if (!Array.isArray(data.keys) || data.keys.length < 1 || data.keys.length > 32) {
        throw new Error('Apple key set invalid');
      }
      keys = data.keys;
      expires = now() + 600_000;
    })().finally(() => { pending = undefined; });
    return pending;
  }
  return async (kid) => {
    if (now() >= expires || !keys.some(k => k.kid === kid)) await refresh();
    if (now() >= expires) throw invalid();
    const key = keys.find(k => k.kid === kid);
    if (!key) throw invalid();
    return key;
  };
}

export function appleIdentityVerifier({
  audience,
  keySource = appleKeySource(),
  now = Date.now,
}) {
  if (typeof audience !== 'string' || !audience) throw new TypeError('Apple audience required');
  return async (token, nonce) => {
    if (typeof token !== 'string' || token.length > 16384 ||
        typeof nonce !== 'string' || !/^[A-Za-z0-9_-]{43}$/.test(nonce)) throw invalid();
    const parts = token.split('.');
    if (parts.length !== 3 || !parts.every(p => b64.test(p))) throw invalid();
    const [head, body, signature] = parts;
    const header = parsePart(head);
    if (header.alg !== 'RS256' || typeof header.kid !== 'string' ||
        !/^[A-Za-z0-9_-]{1,100}$/.test(header.kid) || header.crit !== undefined) throw invalid();
    const jwk = await keySource(header.kid);
    if (jwk.kid !== header.kid || jwk.kty !== 'RSA' ||
        (jwk.alg && jwk.alg !== 'RS256') || (jwk.use && jwk.use !== 'sig')) throw invalid();
    const key = createPublicKey({ key: jwk, format: 'jwk' });
    if ((key.asymmetricKeyDetails?.modulusLength ?? 0) < 2048 ||
        !verify('RSA-SHA256', Buffer.from(head + '.' + body), key, Buffer.from(signature, 'base64url'))) throw invalid();
    const claims = parsePart(body);
    const seconds = Math.floor(now() / 1000);
    if (claims.iss !== issuer || claims.aud !== audience ||
        !Number.isSafeInteger(claims.exp) || claims.exp <= seconds ||
        !Number.isSafeInteger(claims.iat) || claims.iat > seconds + 60 ||
        claims.iat < seconds - 600 || claims.exp <= claims.iat ||
        (claims.nbf !== undefined && (!Number.isSafeInteger(claims.nbf) || claims.nbf > seconds)) ||
        claims.nonce !== nonce || typeof claims.sub !== 'string' ||
        claims.sub.length < 1 || claims.sub.length > 255) throw invalid();
    return { subject: claims.sub };
  };
}
