import { randomUUID } from 'node:crypto';
import { createDuaPinPreview } from './dua-pin-preview.mjs';

// Local preview only. Never copy production user-generated content into this
// database. New posts are pending until a trusted reviewer approves them.
export class WorldError extends Error {
  constructor(status, code) { super(code); this.status = status; }
}
const fail = (status, code) => { throw new WorldError(status, code); };
const codes = new Set(('AD AE AF AG AI AL AM AO AQ AR AS AT AU AW AX AZ BA BB BD BE BF BG BH BI BJ BL BM BN BO BQ BR BS BT BV BW BY BZ CA CC CD CF CG CH CI CK CL CM CN CO CR CU CV CW CX CY CZ DE DJ DK DM DO DZ EC EE EG EH ER ES ET FI FJ FK FM FO FR GA GB GD GE GF GG GH GI GL GM GN GP GQ GR GS GT GU GW GY HK HM HN HR HT HU ID IE IL IM IN IO IQ IR IS IT JE JM JO JP KE KG KH KI KM KN KP KR KW KY KZ LA LB LC LI LK LR LS LT LU LV LY MA MC MD ME MF MG MH MK ML MM MN MO MP MQ MR MS MT MU MV MW MX MY MZ NA NC NE NF NG NI NL NO NP NR NU NZ OM PA PE PF PG PH PK PL PM PN PR PS PT PW PY QA RE RO RS RU RW SA SB SC SD SE SG SH SI SJ SK SL SM SN SO SR SS ST SV SX SY SZ TC TD TF TG TH TJ TK TL TM TN TO TR TT TV TW TZ UA UG UM US UY UZ VA VC VE VG VI VN VU WF WS YE YT ZA ZM ZW').split(' '));
const names = new Intl.DisplayNames(['tr'], { type: 'region' });
const country = v => {
  if (typeof v !== 'string' || !codes.has(v)) fail(400, 'invalid_country');
  return v;
};
const dayFormatter = new Intl.DateTimeFormat('en-CA', { timeZone: 'Europe/Istanbul', year: 'numeric', month: '2-digit', day: '2-digit' });
function dayKey(ms) {
  const parts = Object.fromEntries(dayFormatter.formatToParts(new Date(ms)).map(p => [p.type,p.value]));
  return parts.year + '-' + parts.month + '-' + parts.day;
}
function validDay(v, now) {
  if (typeof v !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(v) ||
      !Number.isFinite(Date.parse(v)) || new Date(v).toISOString().slice(0, 10) !== v ||
      v > dayKey(now) || v < dayKey(now - 30 * 86_400_000)) fail(400, 'invalid_day');
  return v;
}
const postId = v => typeof v === 'string' && /^[a-f0-9-]{36}$/.test(v);
const reasons = new Set(['spam','inappropriate','personal_information','harassment','other']);
const countryList = [...codes].map(country_code => ({
  country_code, country_name: names.of(country_code)
})).sort((a,b) => a.country_name.localeCompare(b.country_name,'tr'));

export function createWorldPreview({ store, now = Date.now, pinSecret = null }) {
  const db = store.db;
  db.exec(`
    CREATE TABLE IF NOT EXISTS world_profiles (
      uid TEXT PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
      country_code TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS world_batches (
      uid TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
      request_id TEXT NOT NULL, day_key TEXT NOT NULL, country_code TEXT NOT NULL,
      count INTEGER NOT NULL CHECK(count BETWEEN 1 AND 10000),
      PRIMARY KEY(uid, request_id)
    );
    CREATE INDEX IF NOT EXISTS world_batches_day ON world_batches(day_key,country_code);
    CREATE TABLE IF NOT EXISTS preview_duas (
      id TEXT PRIMARY KEY, uid TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
      body TEXT NOT NULL, country_code TEXT NOT NULL, created_at INTEGER NOT NULL,
      expires_at INTEGER NOT NULL, status TEXT NOT NULL CHECK(status IN ('pending','active','hidden','deleted'))
    );
    CREATE INDEX IF NOT EXISTS preview_duas_feed ON preview_duas(status,expires_at,created_at);
    CREATE INDEX IF NOT EXISTS preview_duas_uid ON preview_duas(uid,created_at);
    CREATE TABLE IF NOT EXISTS preview_amens (
      post_id TEXT NOT NULL REFERENCES preview_duas(id) ON DELETE CASCADE,
      uid TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
      PRIMARY KEY(post_id,uid)
    );
    CREATE TABLE IF NOT EXISTS preview_reports (
      post_id TEXT NOT NULL REFERENCES preview_duas(id) ON DELETE CASCADE,
      uid TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
      reason TEXT NOT NULL, PRIMARY KEY(post_id,uid)
    );
    CREATE TABLE IF NOT EXISTS preview_blocks (
      uid TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
      target TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
      PRIMARY KEY(uid,target), CHECK(uid <> target)
    );
  `);
  const pin = pinSecret == null ? null : createDuaPinPreview({store, now, secret:pinSecret});
  const profile = uid => ({
    country_code: db.prepare('SELECT country_code FROM world_profiles WHERE uid=?').get(uid)?.country_code ?? null,
    community_restriction: { active: false },
  });
  function requireUser(uid) { if (!uid) fail(401,'authentication_required'); }
  function blocked(a,b) {
    if (!a || !b) return false;
    return Boolean(db.prepare('SELECT 1 FROM preview_blocks WHERE (uid=? AND target=?) OR (uid=? AND target=?)').get(a,b,b,a));
  }
  function visible(id,uid) {
    const row = db.prepare("SELECT * FROM preview_duas WHERE id=? AND status='active' AND expires_at>?").get(id,now());
    if (!row || blocked(uid,row.uid)) fail(404,'post_not_found');
    return row;
  }
  function amenCount(id) { return db.prepare('SELECT COUNT(*) AS n FROM preview_amens WHERE post_id=?').get(id).n; }
  function present(row,uid) {
    return { id: row.id, body: row.body, country_code: row.country_code,
      country_name: names.of(row.country_code), author_public_id: row.uid,
      is_mine: row.uid === uid, amin_count: amenCount(row.id),
      created_at: new Date(row.created_at).toISOString(),
      ...(pin?.pinned(row.id) ?? {}) };
  }
  function sync(uid,input) {
    const {request_id, count, country_code, day_key} = input;
    if (typeof request_id !== 'string' || !/^[A-Za-z0-9_-]{12,100}$/.test(request_id) ||
        !Number.isSafeInteger(count) || count < 1 || count > 10000) fail(400,'invalid_batch');
    country(country_code);
    // Check replay before checking the age of a day key.
    return store.transaction(() => {
      const old = db.prepare('SELECT * FROM world_batches WHERE uid=? AND request_id=?').get(uid,request_id);
      if (old) {
        if (old.count !== count || old.country_code !== country_code || old.day_key !== day_key) fail(409,'batch_conflict');
        return {accepted:true, duplicate:true};
      }
      validDay(day_key,now());
      const sum = db.prepare('SELECT COALESCE(SUM(count),0) AS n FROM world_batches WHERE uid=? AND day_key=?').get(uid,day_key).n;
      if (sum + count > 100000) fail(429,'daily_limit');
      db.prepare('INSERT INTO world_batches VALUES (?,?,?,?,?)').run(uid,request_id,day_key,country_code,count);
      return {accepted:true, duplicate:false};
    });
  }
  function feed(uid,limit) {
    const rows = db.prepare(`SELECT d.* FROM preview_duas d
      WHERE d.status='active' AND d.expires_at>?
      AND NOT EXISTS (SELECT 1 FROM preview_blocks b
        WHERE (b.uid=? AND b.target=d.uid) OR (b.target=? AND b.uid=d.uid))
      ORDER BY d.created_at DESC, d.id LIMIT ?`).all(now(),uid,uid,limit);
    if (!pin) return {posts:rows.map(row=>present(row,uid))};
    const active = db.prepare(`SELECT d.* FROM preview_duas d
      WHERE d.status='active' AND d.expires_at>?
      AND EXISTS (SELECT 1 FROM preview_pin_intents p
        WHERE p.post_id=d.id AND p.removed=0 AND p.pinned_until>?)
      AND NOT EXISTS (SELECT 1 FROM preview_blocks b
        WHERE (b.uid=? AND b.target=d.uid) OR (b.target=? AND b.uid=d.uid))`
      ).all(now(),now(),uid,uid).map(row=>present(row,uid));
    active.sort((a,b)=>b.pinned_at-a.pinned_at || a.id.localeCompare(b.id));
    const ids=new Set(active.map(row=>row.id));
    return {pin_capability:'s2s-v1',posts:[
      ...active,...rows.filter(row=>!ids.has(row.id)).map(row=>present(row,uid))
    ].slice(0,limit)};
  }
  function create(uid,input) {
    const text = typeof input.body === 'string' ? input.body.trim() : '';
    if (text.length < 8 || text.length > 600) fail(400,'invalid_body');
    const cc = country(input.country_code);
    return store.transaction(() => {
      const recent = db.prepare('SELECT COUNT(*) AS n FROM preview_duas WHERE uid=? AND created_at>?').get(uid,now()-60_000).n;
      if (recent) fail(429,'post_rate_limited');
      const daily = db.prepare('SELECT COUNT(*) AS n FROM preview_duas WHERE uid=? AND created_at>?').get(uid,now()-86_400_000).n;
      if (daily >= 10) fail(429,'post_daily_limit');
      const id = randomUUID();
      db.prepare("INSERT INTO preview_duas VALUES (?,?,?,?,?,?,'pending')").run(id,uid,text,cc,now(),now()+7*86_400_000);
      return {id,status:'pending'};
    });
  }
  // Only a trusted local moderation process may call this; no HTTP endpoint.
  function approve(id) {
    return db.prepare("UPDATE preview_duas SET status='active' WHERE id=? AND status='pending' AND expires_at>?").run(id,now()).changes === 1;
  }
  async function route(method,url,uid,body) {
    const path=url.pathname;
    if(method==='GET' && path==='/v1/countries') return {countries:countryList};
    if(method==='GET' && path==='/v1/world/ranking') {
      const day_key=validDay(url.searchParams.get('day_key') ?? dayKey(now()),now());
      const rows=db.prepare('SELECT country_code,SUM(count) AS total_count FROM world_batches WHERE day_key=? GROUP BY country_code ORDER BY total_count DESC,country_code').all(day_key);
      return {day_key,total_count:rows.reduce((a,b)=>a+b.total_count,0),
        countries:rows.map(r=>({...r,country_name:names.of(r.country_code)}))};
    }
    if(method==='GET' && path==='/v1/dua/posts') {
      const limit=Number(url.searchParams.get('limit') ?? 30);
      if(!Number.isSafeInteger(limit)||limit<1||limit>100) fail(400,'invalid_limit');
      return feed(uid,limit);
    }
    if(path==='/v1/me/country' && method==='PUT') {
      requireUser(uid);
      const cc=country((await body()).country_code);
      db.prepare('INSERT INTO world_profiles VALUES (?,?) ON CONFLICT(uid) DO UPDATE SET country_code=excluded.country_code').run(uid,cc);
      return {success:true,country_code:cc};
    }
    if(path==='/v1/dhikr/batches' && method==='POST') { requireUser(uid); return sync(uid,await body()); }
    if(path==='/v1/dua/posts' && method==='POST') { requireUser(uid); return create(uid,await body()); }
    if(path==='/v1/dua/blocks' && method==='GET') {
      requireUser(uid);
      return {blocked_users:db.prepare('SELECT target AS public_id FROM preview_blocks WHERE uid=? ORDER BY target').all(uid)};
    }
    const block=/^\/v1\/dua\/users\/([a-f0-9-]{36})\/block$/.exec(path);
    if(block && ['POST','DELETE'].includes(method)) {
      requireUser(uid);
      const target=block[1];
      if(target===uid||!db.prepare('SELECT 1 FROM accounts WHERE id=?').get(target)) fail(400,'invalid_target');
      if(method==='POST') db.prepare('INSERT OR IGNORE INTO preview_blocks VALUES (?,?)').run(uid,target);
      else db.prepare('DELETE FROM preview_blocks WHERE uid=? AND target=?').run(uid,target);
      return {success:true};
    }
    const pinStart=/^\/v1\/dua\/posts\/([a-f0-9-]{36})\/pin$/.exec(path);
    const pinStep=/^\/v1\/dua\/pins\/([a-f0-9]{48})\/(ad|status)$/.exec(path);
    if(pin && method==='POST' && (pinStart || pinStep)) {
      requireUser(uid);
      if(pinStart) return pin.begin(uid,pinStart[1]);
      return pinStep[2]==='ad' ? pin.issue(uid,pinStep[1]) : pin.status(uid,pinStep[1]);
    }
    const match=/^\/v1\/dua\/posts\/([a-f0-9-]{36})(?:\/(amin|report))?$/.exec(path);
    if(match) {
      requireUser(uid);
      const [,id,action]=match;
      if(!postId(id)) fail(400,'invalid_post');
      if(method==='DELETE'&&!action) {
        const changed=db.prepare("UPDATE preview_duas SET status='deleted' WHERE id=? AND uid=? AND status<>'deleted'").run(id,uid).changes;
        if(!changed&&!db.prepare("SELECT 1 FROM preview_duas WHERE id=? AND uid=? AND status='deleted'").get(id,uid)) fail(404,'post_not_found');
        return {deleted:true};
      }
      if(method==='POST'&&action==='amin') {
        return store.transaction(()=>{
          const row=visible(id,uid);
          if(row.uid===uid) fail(400,'own_post');
          const added=db.prepare('INSERT OR IGNORE INTO preview_amens VALUES (?,?)').run(id,uid).changes===1;
          return {added,duplicate:!added,amin_count:amenCount(id)};
        });
      }
      if(method==='POST'&&action==='report') {
        const reason=(await body()).reason;
        if(!reasons.has(reason)) fail(400,'invalid_reason');
        return store.transaction(()=>{
          const row=visible(id,uid);
          if(row.uid===uid) fail(400,'own_post');
          const added=db.prepare('INSERT OR IGNORE INTO preview_reports VALUES (?,?,?)').run(id,uid,reason).changes===1;
          const hidden=db.prepare('SELECT COUNT(*) AS n FROM preview_reports WHERE post_id=?').get(id).n>=3;
          if(hidden) db.prepare("UPDATE preview_duas SET status='hidden' WHERE id=?").run(id);
          return {duplicate:!added,hidden};
        });
      }
    }
    return undefined;
  }
  return {route,profile,approve, pin};
}
