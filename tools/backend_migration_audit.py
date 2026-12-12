"""Read-only migration inventory. Run with the existing backend virtualenv.

Only aggregate counts are emitted. No tokens, UIDs, email addresses, connection
strings, credential paths, or document contents are printed or persisted.
"""
import argparse
from collections import Counter
from itertools import islice
import json
from pathlib import Path
import sys

# Identifiers are fixed source constants, never interpolated user input.
UID_COLUMNS = {
    "huzur_users": "uid",
    "apple_account_tokens": "uid",
    "apple_transaction_owners": "uid",
    "premium_entitlements": "uid",
    "dua_posts": "author_uid",
    "dua_amens": "uid",
    "dua_reports": "reporter_uid",
    "dua_public_users": "uid",
    "dua_user_blocks": "blocker_uid",
    "dhikr_batches": "uid",
    "user_dhikr_daily": "uid",
    "huzur_device_push_tokens": "uid",
    "dua_amin_notification_outbox": "author_uid",
    "community_user_restrictions": "uid",
}

def bounded(items, limit):
    rows = list(islice(items, limit + 1))
    if len(rows) > limit:
        raise RuntimeError("scan_limit_exceeded")
    return rows

def identity_inventory(users):
    """Return classifications and safe one-to-one Apple mapping in memory."""
    categories = {}
    subjects = {}
    conflicts = set()
    for user in users:
        uid = user.uid
        apple = [p.uid for p in user.provider_data if p.provider_id == "apple.com"]
        if uid in categories:
            raise ValueError("duplicate_identity")
        if not apple:
            categories[uid] = "disabled" if user.disabled else "no_apple_provider"
            continue
        if len(apple) != 1 or not isinstance(apple[0], str) or not apple[0] or len(apple[0]) > 255 or apple[0] != apple[0].strip():
            categories[uid] = "invalid_apple_provider"
            continue
        subject = apple[0]
        previous = subjects.get(subject)
        if previous is not None:
            conflicts.update((uid, previous))
        else:
            subjects[subject] = uid
        categories[uid] = "disabled" if user.disabled else "apple_eligible"
    for uid in conflicts:
        categories[uid] = "apple_subject_conflict"
    mapping = {subject: uid for subject, uid in subjects.items()
               if categories[uid] == "apple_eligible"}
    return categories, mapping

def classify_uid(uid, categories):
    if uid is None:
        return "null_uid"
    if isinstance(uid, str) and uid.startswith("deleted:"):
        return "deleted_tombstone"
    return categories.get(uid, "not_found_in_auth")

def quota_inventory(documents, categories):
    result = Counter()
    for doc in documents:
        data = doc.to_dict() or {}
        result["documents"] += 1
        result["identity_" + classify_uid(doc.id, categories)] += 1
        completed = data.get("completedCount", 0)
        if type(completed) not in (int, float) or completed not in (0, 1, 2, 3):
            result["invalid_completed_count"] += 1
        else:
            result["completed_total"] += int(completed)
            result["completed_" + str(int(completed))] += 1
        reservations = data.get("reservations", {})
        if not isinstance(reservations, dict):
            result["invalid_reservations"] += 1
        elif reservations:
            # These are raw reservation entries, NOT necessarily active.
            result["documents_with_reservation_entries"] += 1
    return dict(sorted(result.items()))

def postgres_inventory(engine, sql, categories, limit):
    result = {}
    with engine.connect() as connection:
        # Must precede application queries. This transaction cannot write.
        connection.execute(sql("SET TRANSACTION READ ONLY"))
        connection.execute(sql("SET LOCAL statement_timeout = '5s'"))
        connection.execute(sql("SET LOCAL lock_timeout = '1s'"))
        for table, column in UID_COLUMNS.items():
            exists = connection.execute(sql("""
                SELECT EXISTS (SELECT 1 FROM information_schema.columns
                WHERE table_schema='public' AND table_name=:table AND column_name=:column)
            """), {"table":table,"column":column}).scalar_one()
            if not exists:
                result[table] = {"available":False}
                continue
            rows = connection.execute(sql(
                f'SELECT DISTINCT "{column}" FROM public."{table}" LIMIT :cap'
            ), {"cap":limit+1}).scalars()
            values = bounded(rows, limit)
            result[table] = {"available":True,"distinct_uid_count":len(values),
                             "identity_classes":dict(sorted(Counter(classify_uid(v,categories) for v in values).items()))}
        connection.rollback()
    return result

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--backend-dir", required=True, type=Path)
    parser.add_argument("--limit", type=int, default=5000, choices=range(1,50001), metavar="1..50000")
    args=parser.parse_args()
    backend=args.backend_dir.expanduser().resolve()
    if not (backend/"app"/"database.py").is_file() or not (backend/"app"/"firebase.py").is_file():
        print("ERROR: backend source directory not found",file=sys.stderr)
        return 1
    sys.path.insert(0,str(backend))
    phase="configuration"
    try:
        from firebase_admin import auth, firestore
        from sqlalchemy import text
        from app.firebase import firebase_app
        from app.database import engine
        phase="firebase_auth"
        users=bounded(auth.list_users(app=firebase_app).iterate_all(),args.limit)
        categories,mapping=identity_inventory(users)
        phase="postgres_read_only"
        postgres=postgres_inventory(engine,text,categories,args.limit)
        phase="firestore_quota"
        db=firestore.client(app=firebase_app)
        docs=bounded(db.collection("freeAiUsage").select(["completedCount","reservations"]).limit(args.limit+1).stream(timeout=30),args.limit)
        quota=quota_inventory(docs,categories)
        print(json.dumps({
            "mode":"read_only","auth_accounts":len(categories),
            "auth_identity_classes":dict(sorted(Counter(categories.values()).items())),
            "eligible_apple_mapping_count":len(mapping),
            "postgres":postgres,"firestore_free_ai_usage":quota,
            "note":"Inventory only; no account is linked or authorized. Separate services are not an atomic snapshot."
        },indent=2))
        return 0
    except Exception as exc:
        # Never print arbitrary SDK/database exceptions (they can include PII).
        print(json.dumps({"status":"incomplete","phase":phase,"error_type":type(exc).__name__}),file=sys.stderr)
        return 1

if __name__=="__main__":
    raise SystemExit(main())
