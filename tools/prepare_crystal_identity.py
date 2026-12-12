"""Prepare an inert PostgreSQL identity snapshot; never activate authentication.

Default is read-only. --stage writes only a new staging table in its own schema.
Existing application data, Firebase and service configuration are untouched.
Do not treat this snapshot as authorization; final cutover needs a write freeze,
fresh identity checks, deletion/revocation handling and device attestation.
"""
import argparse
import hashlib
import json
from pathlib import Path
import sys

from backend_migration_audit import bounded, identity_inventory

def build_rows(users, docs, pg_uids, expected_accounts, expected_quota_docs):
    categories, mapping = identity_inventory(users)
    if len(categories) != expected_accounts or len(mapping) != expected_accounts:
        raise ValueError("account_inventory_changed_or_ineligible")
    if set(categories) != set(pg_uids):
        raise ValueError("postgres_account_inventory_mismatch")
    if len(docs) != expected_quota_docs:
        raise ValueError("quota_inventory_changed")
    counts = {}
    for doc in docs:
        if doc.id not in categories or doc.id in counts:
            raise ValueError("unknown_or_duplicate_quota_owner")
        data = doc.to_dict() or {}
        # Reject reservations, including expired entries, until independently
        # reconciled. Never silently drop an in-flight request.
        reservations = data.get("reservations", {})
        if not isinstance(reservations, dict) or reservations:
            raise ValueError("quota_reservations_require_reconciliation")
        completed = data.get("completedCount", 0)
        if type(completed) not in (int, float) or completed not in (0, 1, 2, 3):
            raise ValueError("invalid_quota_count")
        counts[doc.id] = int(completed)
    return sorted((hashlib.sha256(subject.encode("utf-8")).hexdigest(), uid,
                   counts.get(uid, 0)) for subject, uid in mapping.items())

def snapshot_status(existing, proposed):
    if existing == proposed:
        return "already_staged"
    if existing:
        raise ValueError("existing_snapshot_differs")
    return "ready_to_stage"

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--backend-dir", required=True, type=Path)
    parser.add_argument("--expected-accounts", required=True, type=int)
    parser.add_argument("--expected-quota-docs", required=True, type=int)
    parser.add_argument("--stage", action="store_true")
    args = parser.parse_args()
    if not 1 <= args.expected_accounts <= 5000 or not 0 <= args.expected_quota_docs <= 5000:
        parser.error("expected counts outside supported range")
    backend = args.backend_dir.expanduser().resolve()
    if not (backend / "app" / "database.py").is_file() or not (backend / "app" / "firebase.py").is_file():
        parser.error("backend source not found")
    sys.path.insert(0, str(backend))
    phase = "configuration"
    try:
        from firebase_admin import auth, firestore
        from sqlalchemy import text
        from app.firebase import firebase_app
        from app.database import engine

        phase = "source_inventory"
        users = bounded(auth.list_users(app=firebase_app).iterate_all(), 5000)
        docs = bounded(firestore.client(app=firebase_app).collection("freeAiUsage")
                       .select(["completedCount", "reservations"]).limit(5001)
                       .stream(timeout=30), 5000)
        phase = "postgres_staging"
        with engine.begin() as conn:
            if not args.stage:
                conn.execute(text("SET TRANSACTION READ ONLY"))
            conn.execute(text("SET LOCAL statement_timeout = '5s'"))
            conn.execute(text("SET LOCAL lock_timeout = '1s'"))
            if args.stage:
                # Serializes only instances of this tool, not live writers.
                conn.execute(text("SELECT pg_advisory_xact_lock(1800261212)"))
            pg_uids = bounded(conn.execute(text(
                "SELECT uid FROM public.huzur_users LIMIT 5001")).scalars(), 5000)
            rows = build_rows(users, docs, pg_uids, args.expected_accounts, args.expected_quota_docs)
            if args.stage:
                conn.execute(text("CREATE SCHEMA IF NOT EXISTS huzur_crystal_stage"))
                conn.execute(text("""
                    CREATE TABLE IF NOT EXISTS huzur_crystal_stage.identity_snapshot (
                      apple_subject_sha256 VARCHAR(64) PRIMARY KEY,
                      legacy_uid VARCHAR(128) NOT NULL UNIQUE,
                      completed_ai SMALLINT NOT NULL CHECK (completed_ai BETWEEN 0 AND 3)
                    )
                """))
                conn.execute(text("REVOKE ALL ON SCHEMA huzur_crystal_stage FROM PUBLIC"))
                conn.execute(text("REVOKE ALL ON huzur_crystal_stage.identity_snapshot FROM PUBLIC"))
                existing = sorted(tuple(r) for r in bounded(conn.execute(text(
                    "SELECT apple_subject_sha256,legacy_uid,completed_ai FROM huzur_crystal_stage.identity_snapshot LIMIT 5001")), 5000))
                status = snapshot_status(existing, rows)
                if status == "ready_to_stage":
                    conn.execute(text("""
                        INSERT INTO huzur_crystal_stage.identity_snapshot
                        (apple_subject_sha256,legacy_uid,completed_ai)
                        VALUES (:subject,:uid,:completed)
                    """), [{"subject":s,"uid":u,"completed":n} for s,u,n in rows])
                    status = "staged"
                verified = sorted(tuple(r) for r in bounded(conn.execute(text(
                    "SELECT apple_subject_sha256,legacy_uid,completed_ai FROM huzur_crystal_stage.identity_snapshot LIMIT 5001")), 5000))
                if verified != rows:
                    raise ValueError("staging_verification_failed")
            else:
                status = "read_only_plan"
        print(json.dumps({"status":status,"accounts":len(rows),
                          "quota_documents":len(docs),
                          "completed_ai_total":sum(r[2] for r in rows),
                          "authentication_enabled":False,
                          "production_records_changed":False,
                          "snapshot_is_not_atomic_across_services":True},indent=2))
        return 0
    except Exception as exc:
        print(json.dumps({"status":"failed","phase":phase,"error_type":type(exc).__name__}),file=sys.stderr)
        return 1

if __name__ == "__main__":
    raise SystemExit(main())
