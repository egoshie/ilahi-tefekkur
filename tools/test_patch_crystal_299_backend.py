"""Exercise guarded edits against the supplied FastAPI blocks and a synthetic ledger."""
import contextlib
import io
import os
from pathlib import Path
import tempfile
from textwrap import indent
import unittest
from unittest.mock import patch

import patch_crystal_299_backend as tool


def fixture():
    premium = tool.INPUT_MODEL + '''
def _environment_from_payload(): pass
def _apple_components(): pass
def _effective_entitlements(uid): pass
def _fetch_current_entitlement(client, verifier, environment, submitted):
    # This fixture represents the result of Apple's current-status lookup.
    return dict(client, original_transaction_id=client["original_transaction_id"],
                environment=client["environment"], grace_expires_at=client["grace_expires_at"])

def _persist_entitlement(uid: str, entitlement: dict) -> None:
    with engine.begin() as connection:
        params = dict(entitlement, uid=uid)
        owner = connection.execute(text("""SELECT uid FROM apple_transaction_owners
            WHERE original_transaction_id = :original_transaction_id
            FOR UPDATE"""), params).scalar_one_or_none()
        if owner is not None and owner != uid:
            raise HTTPException(status_code=409, detail="another owner")
        connection.execute(text("""
            INSERT INTO apple_transaction_owners(original_transaction_id,uid)
            VALUES (:original_transaction_id,:uid) ON CONFLICT DO NOTHING
        """), params)
        connection.execute(text("""
            INSERT INTO premium_entitlements(original_transaction_id,uid,transaction_id,environment,
                product_id,expires_at,grace_expires_at,status,verified_at)
            VALUES (:original_transaction_id,:uid,:transaction_id,:environment,
                :product_id,:expires_at,:grace_expires_at,:status,NOW())
            ON CONFLICT (original_transaction_id) DO UPDATE SET status=excluded.status,
              transaction_id=excluded.transaction_id, expires_at=excluded.expires_at,
              grace_expires_at=excluded.grace_expires_at,verified_at=NOW()
        """), params)

def verify_premium(identity, verifier, client, environment, payload):
    submitted = verifier.verify_and_decode_signed_transaction(payload.signed_transaction)
''' + indent(tool.OLD_VERIFY, '    ')
    world = tool.OLD_WORLD + '''
def create_dua_post(uid):
    with engine.begin() as connection:
        _require_active_premium(connection, uid)
        return "posted"
'''
    return premium, world


class PatchTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name).resolve() / "huzur-backend"
        self.app = self.root / 'app'
        self.app.mkdir(parents=True)
        for name, value in zip(tool.FILES, fixture()):
            (self.app / name).write_text(value)
            (self.app / name).chmod(0o640)
        self.old = tool.read_files(self.app)
        self.key = tool.fingerprint(self.old)

    def run_patch(self, **kwargs):
        with contextlib.redirect_stdout(io.StringIO()):
            return tool.run(self.root, **kwargs)

    def test_preview_apply_and_rollback(self):
        self.run_patch(diff=True)
        self.assertEqual(tool.read_files(self.app), self.old)
        backup = self.run_patch(apply=self.key)
        self.assertEqual(tool.read_files(backup), self.old)
        persisted = tool.read_files(self.app)
        premium = persisted[tool.FILES[0]]
        self.assertIn('verifier.verify_and_decode_signed_transaction', premium)
        self.assertNotIn('payload.allow_legacy_claim', premium)
        self.assertIn('SELECT app_account_token::text', premium)
        self.assertIn('FOR UPDATE', premium)
        self.assertLess(premium.index('_crystal_owner(connection, uid, entitlement, _crystal_signed_token)'),
                        premium.index('INSERT INTO apple_transaction_owners'))
        self.assertIn('o.uid = p.uid', persisted[tool.FILES[1]])
        self.assertIn('_require_active_premium(connection, uid)', persisted[tool.FILES[1]])
        with self.assertRaises(ValueError):
            self.run_patch(apply=self.key)
        self.run_patch(rollback=backup)
        self.assertEqual(tool.read_files(self.app), self.old)
        self.assertEqual((self.app / tool.FILES[0]).stat().st_mode & 0o777, 0o640)

    def test_changed_source_stops_before_backup_or_write(self):
        for index, needle in [(0, 'verify_and_decode_signed_transaction'), (0, 'FOR UPDATE'),
                              (0, 'payload.allow_legacy_claim'), (0, 'max_length=MAX_JWS_LENGTH'),
                              (1, 'ORDER BY verified_at'), (1, '_require_active_premium(connection, uid)')]:
            path = self.app / tool.FILES[index]
            path.write_text(self.old[path.name].replace(needle, 'changed'))
            snapshot = tool.read_files(self.app)
            with self.assertRaises((ValueError, SyntaxError)):
                self.run_patch(apply=tool.fingerprint(snapshot))
            self.assertEqual(tool.read_files(self.app), snapshot)
            path.write_text(self.old[path.name])
        self.assertFalse(list(self.root.parent.glob('huzur-299-backup-*')))

    def test_fingerprint_rollback_and_file_safety(self):
        with self.assertRaises(ValueError):
            self.run_patch(apply='old hash')
        backup = self.run_patch(apply=self.key)
        path = self.app / tool.FILES[1]
        path.write_text(path.read_text() + '# unrelated later edit\n')
        with self.assertRaises(ValueError):
            self.run_patch(rollback=backup)
        path.unlink()
        path.symlink_to(backup / path.name)
        with self.assertRaises(ValueError):
            self.run_patch()

    def test_second_replace_failure_recovers_first_file(self):
        real = os.replace
        def fail_world(source, destination):
            if destination.name == tool.FILES[1]:
                raise OSError('synthetic write failure')
            real(source, destination)
        with patch.object(os, 'replace', fail_world), self.assertRaises(OSError):
            self.run_patch(apply=self.key)
        self.assertEqual(tool.read_files(self.app), self.old)

    def test_production_is_default_and_sandbox_is_exact(self):
        helpers = {}
        exec(tool.SCOPE, helpers)
        scope = helpers['_crystal_scope']
        with patch.dict(os.environ, HUZUR_DUA_SANDBOX_UIDS='a, b, *'):
            self.assertEqual(scope('a'), 'Sandbox')
            self.assertEqual(scope('b'), 'Sandbox')
            self.assertEqual(scope('A'), 'Production')
            self.assertEqual(scope('other'), 'Production')
            self.assertEqual(scope('*'), 'Production')

    def test_tokenless_guard_requires_owner_and_historical_environment(self):
        class Deny(Exception):
            def __init__(self, status_code, detail):
                super().__init__(detail)
        class FakeDB:
            def execute(self, statement, params):
                return self
            def scalar_one_or_none(self):
                return self.owner
            def mappings(self):
                return self
            def one_or_none(self):
                return self.previous
        db = FakeDB()
        module = dict(text=str, HTTPException=Deny)
        exec(tool.SCOPE + tool.GUARD, module)
        guard = module['_crystal_owner']
        submitted = dict(environment='Production', original_transaction_id='123')
        history = dict(uid='alice', environment='Production')
        with patch.dict(os.environ, HUZUR_DUA_SANDBOX_UIDS=''):
            for owner, old in [(None, None), ('alice', None), ('bob', history),
                               ('alice', dict(history, environment='Sandbox')),
                               ('alice', dict(history, uid='bob'))]:
                db.owner, db.previous = owner, old
                with self.assertRaises(Deny):
                    guard(db, 'alice', submitted, None)
            db.owner, db.previous = 'alice', history
            guard(db, 'alice', submitted, None)
            with self.assertRaises(Deny):
                guard(db, 'alice', dict(submitted, environment='Sandbox'), None)
