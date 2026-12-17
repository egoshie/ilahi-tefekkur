-- Staged migration for the uploaded FastAPI/PostgreSQL backend.
-- No public callback or capability is enabled by this migration.
BEGIN;
CREATE TABLE huzur_pin_daily (
  uid varchar(128) NOT NULL REFERENCES huzur_users(uid) ON DELETE CASCADE,
  day_key date NOT NULL,
  views integer NOT NULL DEFAULT 0 CHECK (views BETWEEN 0 AND 4),
  completed integer NOT NULL DEFAULT 0 CHECK (completed BETWEEN 0 AND 2),
  PRIMARY KEY(uid, day_key),
  CHECK (views >= completed * 2)
);
CREATE TABLE huzur_pin_intents (
  id text PRIMARY KEY CHECK (id ~ '^[a-f0-9]{48}$'),
  uid varchar(128) NOT NULL,
  day_key date NOT NULL,
  post_id uuid NOT NULL REFERENCES dua_posts(id) ON DELETE CASCADE,
  expires_at timestamptz NOT NULL,
  ads integer NOT NULL DEFAULT 0 CHECK (ads BETWEEN 0 AND 2),
  pinned_at timestamptz,
  pinned_until timestamptz,
  revoked boolean NOT NULL DEFAULT false,
  FOREIGN KEY(uid, day_key) REFERENCES huzur_pin_daily(uid, day_key) ON DELETE CASCADE,
  CHECK ((ads = 2 AND pinned_at IS NOT NULL AND pinned_until = pinned_at + interval '5 hours')
      OR (ads < 2 AND pinned_at IS NULL AND pinned_until IS NULL))
);
CREATE INDEX huzur_pin_intents_daily ON huzur_pin_intents(uid, day_key);
CREATE INDEX huzur_pin_intents_post ON huzur_pin_intents(post_id, pinned_until);
CREATE TABLE huzur_pin_tokens (
  sid text PRIMARY KEY CHECK (sid ~ '^[a-f0-9]{48}$'),
  intent_id text NOT NULL REFERENCES huzur_pin_intents(id) ON DELETE CASCADE,
  step integer NOT NULL CHECK (step IN (1,2)),
  used boolean NOT NULL DEFAULT false,
  UNIQUE(intent_id, step)
);
-- Only a digest of a provider order identifier is retained, without UID or post.
-- Retain across deletion so a verified provider order cannot be replayed.
CREATE TABLE huzur_pin_orders (
  digest text PRIMARY KEY CHECK (digest ~ '^[a-f0-9]{64}$')
);

CREATE FUNCTION huzur_pin_lock(p_uid text) RETURNS void LANGUAGE sql AS $$
  SELECT pg_advisory_xact_lock(hashtextextended('huzur-pin:' || p_uid, 0));
$$;

CREATE FUNCTION huzur_pin_owned(p_uid text, p_post uuid, p_now timestamptz)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM 1 FROM dua_posts WHERE id=p_post AND author_uid=p_uid
    AND status='active' AND expires_at >= p_now + interval '5 hours' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'post_unavailable'; END IF;
  IF EXISTS (SELECT 1 FROM community_user_restrictions WHERE uid=p_uid
      AND revoked_at IS NULL AND ends_at > p_now) THEN
    RAISE EXCEPTION 'community_restricted';
  END IF;
END;
$$;

CREATE FUNCTION huzur_pin_status(p_uid text, p_id text) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  i huzur_pin_intents%ROWTYPE;
  n timestamptz := clock_timestamp();
  d date := (n AT TIME ZONE 'UTC')::date;
  used integer;
BEGIN
  SELECT * INTO i FROM huzur_pin_intents WHERE id=p_id AND uid=p_uid;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_found'; END IF;
  SELECT completed INTO used FROM huzur_pin_daily WHERE uid=p_uid AND day_key=d;
  RETURN jsonb_build_object('id',i.id,'ads',i.ads,
    'remaining',2-coalesce(used,0),
    'expires_at',floor(extract(epoch FROM i.expires_at)*1000)::bigint,
    'resets_at',floor(extract(epoch FROM ((d+1)::timestamp AT TIME ZONE 'UTC'))*1000)::bigint,
    'pinned_until',CASE WHEN NOT i.revoked AND i.pinned_until > n
      AND EXISTS (SELECT 1 FROM dua_posts WHERE id=i.post_id AND status='active' AND expires_at>n)
      THEN floor(extract(epoch FROM i.pinned_until)*1000)::bigint END);
END;
$$;

CREATE FUNCTION huzur_pin_begin(p_uid text, p_post uuid, p_id text) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  n timestamptz;
  d date;
  q huzur_pin_daily%ROWTYPE;
  i huzur_pin_intents%ROWTYPE;
BEGIN
  PERFORM huzur_pin_lock(p_uid);
  n := clock_timestamp();
  d := (n AT TIME ZONE 'UTC')::date;
  PERFORM huzur_pin_owned(p_uid,p_post,n);
  IF EXISTS (SELECT 1 FROM huzur_pin_intents WHERE post_id=p_post
      AND NOT revoked AND pinned_until>n) THEN RAISE EXCEPTION 'already_pinned'; END IF;
  INSERT INTO huzur_pin_daily(uid,day_key) VALUES(p_uid,d) ON CONFLICT DO NOTHING;
  SELECT * INTO q FROM huzur_pin_daily WHERE uid=p_uid AND day_key=d FOR UPDATE;
  SELECT * INTO i FROM huzur_pin_intents WHERE uid=p_uid AND day_key=d
      AND NOT revoked AND ads<2 AND expires_at>n LIMIT 1;
  IF FOUND THEN
    IF i.post_id<>p_post THEN RAISE EXCEPTION 'pending_intent'; END IF;
    RETURN huzur_pin_status(p_uid,i.id);
  END IF;
  IF q.completed>=2 OR q.views>2 THEN RAISE EXCEPTION 'daily_limit'; END IF;
  INSERT INTO huzur_pin_intents(id,uid,day_key,post_id,expires_at)
    VALUES(p_id,p_uid,d,p_post,least(n+interval '15 minutes',(d+1)::timestamp AT TIME ZONE 'UTC'));
  RETURN huzur_pin_status(p_uid,p_id);
END;
$$;

CREATE FUNCTION huzur_pin_issue(p_uid text,p_id text,p_sid text) RETURNS text
LANGUAGE plpgsql AS $$
DECLARE
  i huzur_pin_intents%ROWTYPE;
  n timestamptz;
  existing text;
BEGIN
  PERFORM huzur_pin_lock(p_uid);
  n := clock_timestamp();
  SELECT * INTO i FROM huzur_pin_intents WHERE id=p_id AND uid=p_uid;
  IF NOT FOUND OR i.revoked OR i.ads>=2 OR i.expires_at<=n
      OR i.day_key<>(n AT TIME ZONE 'UTC')::date THEN RAISE EXCEPTION 'intent_unavailable'; END IF;
  PERFORM huzur_pin_owned(p_uid,i.post_id,n);
  SELECT sid INTO existing FROM huzur_pin_tokens WHERE intent_id=p_id AND step=i.ads+1 AND NOT used;
  IF FOUND THEN RETURN existing; END IF;
  INSERT INTO huzur_pin_tokens(sid,intent_id,step) VALUES(p_sid,p_id,i.ads+1);
  RETURN p_sid;
END;
$$;

-- INTERNAL ONLY: call only AFTER independent provider signature verification.
-- The API must never expose this function to a client or accept a client completion flag.
CREATE FUNCTION huzur_pin_accept_verified(p_sid text,p_order_digest text) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  i huzur_pin_intents%ROWTYPE;
  s huzur_pin_tokens%ROWTYPE;
  q huzur_pin_daily%ROWTYPE;
  n timestamptz;
  owner text;
BEGIN
  SELECT a.uid INTO owner FROM huzur_pin_tokens t JOIN huzur_pin_intents a ON a.id=t.intent_id WHERE t.sid=p_sid;
  IF NOT FOUND THEN RAISE EXCEPTION 'intent_unavailable'; END IF;
  PERFORM huzur_pin_lock(owner);
  n := clock_timestamp();
  SELECT * INTO s FROM huzur_pin_tokens WHERE sid=p_sid;
  IF NOT FOUND THEN RAISE EXCEPTION 'intent_unavailable'; END IF;
  SELECT * INTO i FROM huzur_pin_intents WHERE id=s.intent_id AND uid=owner;
  IF NOT FOUND OR s.used OR i.revoked OR i.ads>=2 OR s.step<>i.ads+1
      OR i.expires_at<=n OR i.day_key<>(n AT TIME ZONE 'UTC')::date THEN
    RAISE EXCEPTION 'intent_unavailable';
  END IF;
  PERFORM huzur_pin_owned(owner,i.post_id,n);
  SELECT * INTO q FROM huzur_pin_daily WHERE uid=owner AND day_key=i.day_key FOR UPDATE;
  IF NOT FOUND OR q.views>=4 OR q.completed>=2 THEN RAISE EXCEPTION 'daily_limit'; END IF;
  INSERT INTO huzur_pin_orders(digest) VALUES(p_order_digest) ON CONFLICT DO NOTHING;
  IF NOT FOUND THEN RAISE EXCEPTION 'duplicate_order'; END IF;
  UPDATE huzur_pin_tokens SET used=true WHERE sid=p_sid;
  UPDATE huzur_pin_daily SET views=views+1, completed=completed+CASE WHEN s.step=2 THEN 1 ELSE 0 END
    WHERE uid=owner AND day_key=i.day_key;
  UPDATE huzur_pin_intents SET ads=s.step,
    pinned_at=CASE WHEN s.step=2 THEN n END,
    pinned_until=CASE WHEN s.step=2 THEN n+interval '5 hours' END WHERE id=i.id;
  RETURN huzur_pin_status(owner,i.id);
END;
$$;

CREATE FUNCTION huzur_pin_revoke_hidden() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.status<>'active' THEN
    UPDATE huzur_pin_intents SET revoked=true WHERE post_id=NEW.id AND NOT revoked;
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER huzur_pin_hidden AFTER UPDATE OF status ON dua_posts
FOR EACH ROW WHEN (OLD.status IS DISTINCT FROM NEW.status)
EXECUTE FUNCTION huzur_pin_revoke_hidden();

CREATE VIEW huzur_active_pins AS
SELECT i.post_id,max(i.pinned_until) AS pinned_until,max(i.pinned_at) AS pinned_at
FROM huzur_pin_intents i JOIN dua_posts p ON p.id=i.post_id
WHERE NOT i.revoked AND i.pinned_until>now() AND p.status='active' AND p.expires_at>now()
GROUP BY i.post_id;

-- No grants to public roles. Use only the trusted backend database role.
REVOKE ALL ON FUNCTION huzur_pin_lock(text),huzur_pin_owned(text,uuid,timestamptz),
  huzur_pin_status(text,text),huzur_pin_begin(text,uuid,text),huzur_pin_issue(text,text,text),
  huzur_pin_accept_verified(text,text),huzur_pin_revoke_hidden() FROM PUBLIC;
REVOKE ALL ON huzur_pin_daily,huzur_pin_intents,huzur_pin_tokens,huzur_pin_orders,huzur_active_pins FROM PUBLIC;
COMMIT;
