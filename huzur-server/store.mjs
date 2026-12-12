import { DatabaseSync } from 'node:sqlite';
import { createHash, randomBytes, randomUUID } from 'node:crypto';

const hash = (token) => createHash('sha256').update(token).digest('hex');
const validId = (id) => typeof id === 'string' && /^[A-Za-z0-9_-]{12,100}$/.test(id);

// Internal storage layer. Do not expose account/session issuance as HTTP routes.
// The caller must first verify Apple's signature, audience, issuer and nonce.
export class HuzurStore {
  constructor(filename, { now = Date.now, freeLimit = 3, reservationMs = 900_000 } = {}) {
    if (!Number.isSafeInteger(freeLimit) || freeLimit < 1 ||
        !Number.isSafeInteger(reservationMs) || reservationMs < 1) {
      throw new TypeError('Invalid quota settings');
    }
    this.db = new DatabaseSync(filename);
    this.now = now;
    this.freeLimit = freeLimit;
    this.reservationMs = reservationMs;
    this.db.exec(`
      PRAGMA foreign_keys = ON;
      PRAGMA busy_timeout = 5000;
      PRAGMA journal_mode = WAL;
      CREATE TABLE IF NOT EXISTS accounts (
        id TEXT PRIMARY KEY,
        apple_subject TEXT NOT NULL UNIQUE,
        created_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS sessions (
        token_hash TEXT PRIMARY KEY,
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        expires_at INTEGER NOT NULL
      );
      CREATE INDEX IF NOT EXISTS sessions_expiry ON sessions(expires_at);
      CREATE TABLE IF NOT EXISTS ai_requests (
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        request_id TEXT NOT NULL,
        status TEXT NOT NULL CHECK(status IN ('reserved','completed','released')),
        expires_at INTEGER NOT NULL,
        PRIMARY KEY(account_id, request_id)
      );
      CREATE INDEX IF NOT EXISTS ai_requests_status ON ai_requests(account_id, status, expires_at);
    `);
  }

  close() { this.db.close(); }

  transaction(fn) {
    this.db.exec('BEGIN IMMEDIATE');
    try {
      const result = fn();
      this.db.exec('COMMIT');
      return result;
    } catch (error) {
      this.db.exec('ROLLBACK');
      throw error;
    }
  }

  // This accepts only a subject obtained from a verified Apple identity token.
  accountForVerifiedAppleSubject(subject) {
    if (typeof subject !== 'string' || subject.length < 1 || subject.length > 255) {
      throw new TypeError('Invalid Apple subject');
    }
    return this.transaction(() => {
      this.db.prepare('INSERT OR IGNORE INTO accounts VALUES (?, ?, ?)')
        .run(randomUUID(), subject, this.now());
      return this.db.prepare('SELECT id FROM accounts WHERE apple_subject = ?')
        .get(subject).id;
    });
  }

  issueSession(accountId, ttlMs = 86_400_000) {
    if (!Number.isSafeInteger(ttlMs) || ttlMs <= 0 || ttlMs > 30 * 86_400_000) {
      throw new TypeError('Invalid session lifetime');
    }
    const token = randomBytes(32).toString('base64url');
    const expiresAt = this.now() + ttlMs;
    this.db.prepare('INSERT INTO sessions VALUES (?, ?, ?)')
      .run(hash(token), accountId, expiresAt);
    return { token, expiresAt };
  }

  authenticate(token) {
    if (typeof token !== 'string' || !/^[A-Za-z0-9_-]{43}$/.test(token)) return null;
    return this.db.prepare('SELECT account_id FROM sessions WHERE token_hash = ? AND expires_at > ?')
      .get(hash(token), this.now())?.account_id ?? null;
  }

  revokeSession(token) {
    if (typeof token !== 'string' || !/^[A-Za-z0-9_-]{43}$/.test(token)) return;
    this.db.prepare('DELETE FROM sessions WHERE token_hash = ?').run(hash(token));
  }

  releaseExpired(accountId, now) {
    this.db.prepare("UPDATE ai_requests SET status = 'released' WHERE account_id = ? AND status = 'reserved' AND expires_at <= ?")
      .run(accountId, now);
  }

  counts(accountId) {
    const row = this.db.prepare(`SELECT
      COALESCE(SUM(CASE WHEN status = 'completed' THEN 1 ELSE 0 END), 0) AS used,
      COALESCE(SUM(CASE WHEN status = 'reserved' THEN 1 ELSE 0 END), 0) AS reserved
      FROM ai_requests WHERE account_id = ?`).get(accountId);
    return { usedCount: row.used, reservedCount: row.reserved, limit: this.freeLimit,
      available: Math.max(0, this.freeLimit - row.used - row.reserved) };
  }

  quota(accountId) {
    return this.transaction(() => {
      this.releaseExpired(accountId, this.now());
      return this.counts(accountId);
    });
  }

  reserve(accountId, requestId) {
    if (!validId(requestId)) throw new TypeError('Invalid request id');
    return this.transaction(() => {
      const now = this.now();
      this.releaseExpired(accountId, now);
      const existing = this.db.prepare('SELECT status FROM ai_requests WHERE account_id = ? AND request_id = ?')
        .get(accountId, requestId);
      // Replays must not authorize a second AI generation. A new attempt needs a new ID.
      if (existing) return { allowed: false, status: existing.status, ...this.counts(accountId) };
      const before = this.counts(accountId);
      if (before.available === 0) return { allowed: false, status: 'quota_exhausted', ...before };
      this.db.prepare("INSERT INTO ai_requests VALUES (?, ?, 'reserved', ?)")
        .run(accountId, requestId, now + this.reservationMs);
      return { allowed: true, status: 'reserved', ...this.counts(accountId) };
    });
  }

  finish(accountId, requestId, succeeded) {
    if (!validId(requestId) || typeof succeeded !== 'boolean') throw new TypeError('Invalid request');
    return this.transaction(() => {
      this.releaseExpired(accountId, this.now());
      const changed = this.db.prepare("UPDATE ai_requests SET status = ? WHERE account_id = ? AND request_id = ? AND status = 'reserved'")
        .run(succeeded ? 'completed' : 'released', accountId, requestId).changes;
      return { changed: changed === 1, ...this.counts(accountId) };
    });
  }
}
