import { createHash, randomBytes } from 'node:crypto';
import { createServer } from 'node:http';
import { pathToFileURL } from 'node:url';
import { HuzurStore } from './store.mjs';
import { appleIdentityVerifier } from './apple-identity.mjs';
import { AiError, createAiEngine, geminiProvider } from './ai-engine.mjs';
import { WorldError, createWorldPreview } from './world-preview.mjs';

const digest = s => createHash('sha256').update(s).digest('hex');
const validNonce = s => typeof s === 'string' && /^[A-Za-z0-9_-]{43}$/.test(s);
class HttpError extends Error {
  constructor(status, code) { super(code); this.status = status; }
}

export function authPreview({ store, verifyIdentity, aiEngine, now = Date.now }) {
  const world = createWorldPreview({ store, now });
  store.db.exec(`
    CREATE TABLE IF NOT EXISTS apple_login_challenges (
      nonce_hash TEXT PRIMARY KEY,
      expires_at INTEGER NOT NULL
    );
    CREATE INDEX IF NOT EXISTS apple_login_expiry ON apple_login_challenges(expires_at);
  `);
  let windowStart = now(), requests = 0;
  function limit() {
    if (now() - windowStart >= 60_000) { windowStart = now(); requests = 0; }
    if (++requests > 60) throw new HttpError(429, 'rate_limited');
  }
  async function body(req) {
    if (!/^application\/json(?:;|$)/i.test(req.headers['content-type'] ?? '')) {
      throw new HttpError(415, 'json_required');
    }
    let bytes = 0;
    const chunks = [];
    for await (const chunk of req) {
      bytes += chunk.length;
      if (bytes > 20_000) throw new HttpError(413, 'body_too_large');
      chunks.push(chunk);
    }
    let value;
    try { value = JSON.parse(Buffer.concat(chunks).toString('utf8')); }
    catch { throw new HttpError(400, 'invalid_json'); }
    if (!value || typeof value !== 'object' || Array.isArray(value)) throw new HttpError(400, 'invalid_json');
    return value;
  }
  function send(res, status, data) {
    res.writeHead(status, {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff',
    });
    res.end(JSON.stringify(data));
  }
  function challenge() {
    return store.transaction(() => {
      store.db.prepare('DELETE FROM apple_login_challenges WHERE expires_at <= ?').run(now());
      if (store.db.prepare('SELECT COUNT(*) AS n FROM apple_login_challenges').get().n >= 500) {
        throw new HttpError(429, 'challenge_capacity');
      }
      const nonce = randomBytes(32).toString('base64url');
      const expiresAt = now() + 300_000;
      store.db.prepare('INSERT INTO apple_login_challenges VALUES (?, ?)').run(digest(nonce), expiresAt);
      return { nonce, expiresAt };
    });
  }
  async function login(value) {
    const { nonce, identityToken } = value;
    if (!validNonce(nonce) || typeof identityToken !== 'string' || identityToken.length > 16384) {
      throw new HttpError(400, 'invalid_login');
    }
    if (!store.db.prepare('SELECT 1 FROM apple_login_challenges WHERE nonce_hash = ? AND expires_at > ?')
      .get(digest(nonce), now())) throw new HttpError(401, 'invalid_challenge');
    let identity;
    try { identity = await verifyIdentity(identityToken, nonce); }
    catch { throw new HttpError(401, 'invalid_identity'); }
    // Consume exactly once even if two login requests race.
    const consumed = store.db.prepare('DELETE FROM apple_login_challenges WHERE nonce_hash = ? AND expires_at > ?')
      .run(digest(nonce), now()).changes;
    if (consumed !== 1) throw new HttpError(401, 'invalid_challenge');
    const accountId = store.accountForVerifiedAppleSubject(identity.subject);
    return { accountId, ...store.issueSession(accountId, 3_600_000) };
  }
  const server = createServer(async (req, res) => {
    try {
      if (req.method === 'GET' && req.url === '/health') {
        return send(res, 200, { status: 'ok', mode: 'local-auth-preview' });
      }
      limit();
      if (req.method === 'POST' && req.url === '/v1/auth/challenge') {
        await body(req);
        return send(res, 201, challenge());
      }
      if (req.method === 'POST' && req.url === '/v1/auth/apple') {
        return send(res, 200, await login(await body(req)));
      }
      const bearer = /^Bearer ([A-Za-z0-9_-]{43})$/.exec(req.headers.authorization ?? '')?.[1];
      const accountId = bearer && store.authenticate(bearer);
      const url = new URL(req.url, 'http://localhost');
      const publicPath = req.method === 'GET' &&
        ['/v1/countries', '/v1/world/ranking', '/v1/dua/posts'].includes(url.pathname);
      if (!accountId && (!publicPath || req.headers.authorization)) throw new HttpError(401, 'authentication_required');
      const user = accountId || null;
      const worldResult = await world.route(req.method, url, user, () => body(req));
      if (worldResult !== undefined) return send(res, 200, worldResult);
      if (req.method === 'GET' && req.url === '/v1/me') return send(res, 200, {
        accountId, ...world.profile(accountId),
      });
      if (req.method === 'GET' && req.url === '/v1/ai/quota') return send(res, 200, store.quota(accountId));
      if (req.method === 'POST' && req.url === '/v1/ai/ask') {
        if (!aiEngine) throw new HttpError(503, 'ai_not_configured');
        const input = await body(req);
        try {
          return send(res, 200, await aiEngine.ask(accountId, input));
        } catch (error) {
          if (error instanceof AiError) throw new HttpError(error.status, error.code);
          throw error;
        }
      }
      if (req.method === 'POST' && req.url === '/v1/auth/logout') {
        await body(req);
        store.revokeSession(bearer);
        return send(res, 200, { success: true });
      }
      throw new HttpError(404, 'not_found');
    } catch (error) {
      if (!res.headersSent && !res.destroyed) {
        const expected = error instanceof HttpError || error instanceof WorldError;
        send(res, expected ? error.status : 500,
          { error: expected ? error.message : 'internal_error' });
      }
    }
  });
  server.requestTimeout = 10_000;
  server.headersTimeout = 5000;
  server.keepAliveTimeout = 2000;
  server.maxHeadersCount = 40;
  return server;
}

// Local preview only. Never place this server behind a public reverse proxy.
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  if (process.env.HUZUR_AUTH_PREVIEW !== '1' || !process.env.HUZUR_PREVIEW_DB) {
    throw new Error('Local preview requires HUZUR_AUTH_PREVIEW=1 and HUZUR_PREVIEW_DB');
  }
  process.umask(0o077);
  const store = new HuzurStore(process.env.HUZUR_PREVIEW_DB);
  const aiEngine = process.env.HUZUR_AI_PREVIEW === '1'
    ? createAiEngine({ store, generate: geminiProvider({
        apiKey: process.env.GEMINI_API_KEY, model: process.env.HUZUR_AI_MODEL,
      }) }) : undefined;
  const server = authPreview({
    store,
    aiEngine,
    verifyIdentity: appleIdentityVerifier({ audience: 'com.ilahi.tefekkur.ilahiTefekkur' }),
  });
  server.listen(8787, '127.0.0.1', () => console.log('Local Huzur auth preview: 127.0.0.1:8787'));
  for (const signal of ['SIGINT', 'SIGTERM']) {
    process.once(signal, () => server.close(() => { store.close(); }));
  }
}
