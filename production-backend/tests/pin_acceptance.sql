BEGIN;
INSERT INTO huzur_users VALUES ('a'),('b');
INSERT INTO dua_posts(id,author_uid,expires_at) VALUES
 ('00000000-0000-0000-0000-000000000001','a',now()+interval '24 hours'),
 ('00000000-0000-0000-0000-000000000002','a',now()+interval '24 hours'),
 ('00000000-0000-0000-0000-000000000003','a',now()+interval '24 hours'),
 ('00000000-0000-0000-0000-000000000004','b',now()+interval '24 hours');
DO $$
DECLARE
  p1 uuid := '00000000-0000-0000-0000-000000000001';
  p2 uuid := '00000000-0000-0000-0000-000000000002';
  p3 uuid := '00000000-0000-0000-0000-000000000003';
  i1 text := repeat('a',48);
  i2 text := repeat('b',48);
  s1 text := repeat('1',48);
  s2 text := repeat('2',48);
  s3 text := repeat('3',48);
  s4 text := repeat('4',48);
  result jsonb;
BEGIN
  BEGIN
    PERFORM huzur_pin_begin('b',p1,i1);
    RAISE EXCEPTION 'ownership bypass';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'post_unavailable' THEN RAISE; END IF;
  END;
  result := huzur_pin_begin('a',p1,i1);
  IF result->>'ads'<>'0' THEN RAISE EXCEPTION 'bad initial state'; END IF;
  IF huzur_pin_issue('a',i1,s1)<>s1 THEN RAISE EXCEPTION 'bad token'; END IF;
  IF huzur_pin_issue('a',i1,s2)<>s1 THEN RAISE EXCEPTION 'non-idempotent issue'; END IF;
  result := huzur_pin_accept_verified(s1,repeat('1',64));
  IF result->>'ads'<>'1' OR result->>'pinned_until' IS NOT NULL THEN RAISE EXCEPTION 'premature pin'; END IF;
  PERFORM huzur_pin_issue('a',i1,s2);
  BEGIN
    PERFORM huzur_pin_accept_verified(s2,repeat('1',64));
    RAISE EXCEPTION 'order replay bypass';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'duplicate_order' THEN RAISE; END IF;
  END;
  result := huzur_pin_accept_verified(s2,repeat('2',64));
  IF result->>'ads'<>'2' OR result->>'pinned_until' IS NULL OR result->>'remaining'<>'1' THEN
    RAISE EXCEPTION 'bad completion';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM huzur_active_pins WHERE post_id=p1) THEN RAISE EXCEPTION 'missing pin'; END IF;
  UPDATE dua_posts SET status='hidden' WHERE id=p1;
  UPDATE dua_posts SET status='active' WHERE id=p1;
  IF EXISTS (SELECT 1 FROM huzur_active_pins WHERE post_id=p1) THEN RAISE EXCEPTION 'moderation bypass'; END IF;
  DELETE FROM dua_posts WHERE id=p1;
  PERFORM huzur_pin_begin('a',p2,i2);
  PERFORM huzur_pin_issue('a',i2,s3);
  PERFORM huzur_pin_accept_verified(s3,repeat('3',64));
  PERFORM huzur_pin_issue('a',i2,s4);
  PERFORM huzur_pin_accept_verified(s4,repeat('4',64));
  DELETE FROM dua_posts WHERE id=p2;
  BEGIN
    PERFORM huzur_pin_begin('a',p3,repeat('c',48));
    RAISE EXCEPTION 'daily quota bypass';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'daily_limit' THEN RAISE; END IF;
  END;
  INSERT INTO community_user_restrictions VALUES ('b',NULL,now()+interval '1 day');
  BEGIN
    PERFORM huzur_pin_begin('b','00000000-0000-0000-0000-000000000004',repeat('d',48));
    RAISE EXCEPTION 'restriction bypass';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'community_restricted' THEN RAISE; END IF;
  END;
  DELETE FROM dua_posts WHERE author_uid='a';
  DELETE FROM huzur_users WHERE uid='a';
  IF EXISTS(SELECT 1 FROM huzur_pin_daily WHERE uid='a') OR
      EXISTS(SELECT 1 FROM huzur_pin_intents WHERE uid='a') OR
      (SELECT count(*) FROM huzur_pin_orders)<>4 THEN RAISE EXCEPTION 'deletion/replay retention failure'; END IF;
END;
$$;
ROLLBACK;
