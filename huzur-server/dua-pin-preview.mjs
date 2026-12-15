import {createHmac, randomBytes, timingSafeEqual} from 'node:crypto';

export const PIN_MS = 5 * 60 * 60 * 1000;
const DAY_MS = 24 * 60 * 60 * 1000;
const INTENT_MS = 15 * 60 * 1000;

export class PinError extends Error {
  constructor(code) { super(code); this.code = code; }
}
const fail = code => { throw new PinError(code); };
const day = ms => new Date(ms).toISOString().slice(0, 10);
const midnight = ms => (Math.floor(ms / DAY_MS) + 1) * DAY_MS;
const id = () => randomBytes(24).toString('hex');

// PREVIEW ONLY. Production is FastAPI/PostgreSQL, not this SQLite database.
// A signed callback is required; a Flutter SDK completion is not evidence.
// The callback URL must be configured with the exact product discriminator
// by Unity support. No fallback secret and no client-facing redeem method.
export function createDuaPinPreview({store, now = Date.now, secret}) {
  if (typeof secret !== 'string' || secret.length < 16) {
    throw new TypeError('Unity callback secret required');
  }
  const db = store.db;
  db.exec(
    'CREATE TABLE IF NOT EXISTS preview_pin_intents (' +
    'id TEXT PRIMARY KEY, uid TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,' +
    'post_id TEXT NOT NULL REFERENCES preview_duas(id) ON DELETE CASCADE,' +
    'day_key TEXT NOT NULL, created_at INTEGER NOT NULL, expires_at INTEGER NOT NULL,' +
    'ads INTEGER NOT NULL CHECK(ads BETWEEN 0 AND 2), pinned_at INTEGER, pinned_until INTEGER,' +
    'removed INTEGER NOT NULL DEFAULT 0 CHECK(removed IN (0,1)));' +
    'CREATE TABLE IF NOT EXISTS preview_pin_sids (' +
    'sid TEXT PRIMARY KEY, intent_id TEXT NOT NULL REFERENCES preview_pin_intents(id) ON DELETE CASCADE,' +
    'step INTEGER NOT NULL CHECK(step IN (1,2)), used INTEGER NOT NULL DEFAULT 0,' +
    'UNIQUE(intent_id,step));' +
    // Keep provider order identifiers across account deletion to prevent replay.
    'CREATE TABLE IF NOT EXISTS preview_pin_orders (oid TEXT PRIMARY KEY);' +
    'CREATE INDEX IF NOT EXISTS preview_pin_daily ON preview_pin_intents(uid,day_key);'
  );
  function owned(uid, post, time) {
    const row = db.prepare("SELECT * FROM preview_duas WHERE id=? AND uid=? AND status='active' AND expires_at>=?").get(post, uid, time + PIN_MS);
    if (!row) fail('post_unavailable');
  }
  function status(uid, intent) {
    const row = db.prepare('SELECT * FROM preview_pin_intents WHERE id=? AND uid=?').get(intent, uid);
    if (!row) fail('not_found');
    const time = now();
    const used = db.prepare('SELECT COUNT(*) AS n FROM preview_pin_intents WHERE uid=? AND day_key=? AND pinned_at IS NOT NULL').get(uid, day(time)).n;
    return {
      id: row.id, ads: row.ads, remaining: Math.max(0, 2 - used),
      expires_at: row.expires_at, resets_at: midnight(time),
      pinned_until: !row.removed && row.pinned_until > time ? row.pinned_until : null,
    };
  }
  function begin(uid, post) {
    if (!uid) fail('authentication_required');
    return store.transaction(() => {
      const time = now();
      owned(uid, post, time);
      const active = db.prepare('SELECT 1 FROM preview_pin_intents WHERE post_id=? AND removed=0 AND pinned_until>?').get(post, time);
      if (active) fail('already_pinned');
      const pending = db.prepare('SELECT * FROM preview_pin_intents WHERE uid=? AND day_key=? AND expires_at>? AND pinned_at IS NULL AND removed=0').get(uid, day(time), time);
      if (pending) {
        if (pending.post_id !== post) fail('pending_intent');
        return status(uid, pending.id);
      }
      const used = db.prepare('SELECT COUNT(*) AS n FROM preview_pin_intents WHERE uid=? AND day_key=? AND pinned_at IS NOT NULL').get(uid, day(time)).n;
      const views = db.prepare('SELECT COALESCE(SUM(ads),0) AS n FROM preview_pin_intents WHERE uid=? AND day_key=?').get(uid, day(time)).n;
      if (used >= 2 || views > 2) fail('daily_limit');
      const intent = id();
      db.prepare('INSERT INTO preview_pin_intents(id,uid,post_id,day_key,created_at,expires_at,ads) VALUES(?,?,?,?,?,?,0)')
        .run(intent,uid,post,day(time),time,Math.min(time + INTENT_MS,midnight(time)));
      return status(uid,intent);
    });
  }
  function issue(uid, intent) {
    return store.transaction(() => {
      const time = now();
      const row = db.prepare('SELECT * FROM preview_pin_intents WHERE id=? AND uid=?').get(intent,uid);
      if (!row || row.removed || row.expires_at <= time || row.ads >= 2) fail('intent_unavailable');
      owned(uid,row.post_id,time);
      const step = row.ads + 1;
      const previous = db.prepare('SELECT sid FROM preview_pin_sids WHERE intent_id=? AND step=? AND used=0').get(intent,step);
      if (previous) return {sid:previous.sid};
      const sid = id();
      db.prepare('INSERT INTO preview_pin_sids(sid,intent_id,step) VALUES(?,?,?)').run(sid,intent,step);
      return {sid};
    });
  }
  function redeem(query) {
    // Only allow the agreed signed fields. Reject ambiguous separators, duplicate
    // keys and non-string input in the HTTP adapter before calling this method.
    if (!query || Object.keys(query).sort().join(',') !== 'hmac,oid,productid,sid' ||
        query.productid !== 'dua_pin_v1' ||
        typeof query.sid !== 'string' || !/^[a-f0-9]{48}$/.test(query.sid) ||
        typeof query.oid !== 'string' || !/^[A-Za-z0-9_-]{1,160}$/.test(query.oid) ||
        typeof query.hmac !== 'string' || !/^[a-fA-F0-9]{32}$/.test(query.hmac)) fail('invalid_callback');
    const payload = ['oid','productid','sid'].map(k => k + '=' + query[k]).join(',');
    const signed = createHmac('md5',secret).update(payload).digest();
    if (!timingSafeEqual(signed,Buffer.from(query.hmac,'hex'))) fail('bad_signature');
    return store.transaction(() => {
      const time = now();
      if (db.prepare('SELECT 1 FROM preview_pin_orders WHERE oid=?').get(query.oid)) fail('duplicate_order');
      const row = db.prepare('SELECT p.*,s.step,s.used FROM preview_pin_sids s JOIN preview_pin_intents p ON p.id=s.intent_id WHERE s.sid=?').get(query.sid);
      if (!row || row.used || row.removed || row.expires_at <= time ||
          row.day_key !== day(time) || row.step !== row.ads + 1 || row.ads >= 2) fail('intent_unavailable');
      owned(row.uid,row.post_id,time);
      const views = db.prepare('SELECT COALESCE(SUM(ads),0) AS n FROM preview_pin_intents WHERE uid=? AND day_key=?').get(row.uid,row.day_key).n;
      const used = db.prepare('SELECT COUNT(*) AS n FROM preview_pin_intents WHERE uid=? AND day_key=? AND pinned_at IS NOT NULL').get(row.uid,row.day_key).n;
      if (views >= 4 || used >= 2) fail('daily_limit');
      db.prepare('INSERT INTO preview_pin_orders VALUES(?)').run(query.oid);
      db.prepare('UPDATE preview_pin_sids SET used=1 WHERE sid=?').run(query.sid);
      db.prepare('UPDATE preview_pin_intents SET ads=?,pinned_at=?,pinned_until=? WHERE id=?')
        .run(row.step,row.step===2?time:null,row.step===2?time+PIN_MS:null,row.id);
      return status(row.uid,row.id);
    });
  }
  function remove(post) {
    db.prepare('UPDATE preview_pin_intents SET removed=1 WHERE post_id=?').run(post);
  }
  function pinned(post) {
    const time = now();
    const row = db.prepare("SELECT p.pinned_at,p.pinned_until FROM preview_pin_intents p JOIN preview_duas d ON d.id=p.post_id WHERE p.post_id=? AND p.removed=0 AND p.pinned_until>? AND d.status='active' AND d.expires_at>? ORDER BY p.pinned_at DESC LIMIT 1").get(post,time,time);
    return row ?? null;
  }
  return {begin, issue, status, redeem, remove, pinned};
}
