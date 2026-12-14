"""Guarded, offline Crystal 29.9 FastAPI patch. Does not start services or edit data.

Run check, review the local diff, stop the unit, then apply with the exact
fingerprint. The original two files are backed up before either is replaced.
"""
import argparse
import ast
import difflib
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import tempfile
import textwrap

FILES = ("premium_api.py", "world_api.py")
INPUT_MODEL = '''class VerifyTransactionInput(BaseModel):
    model_config = ConfigDict(extra="forbid")
    signed_transaction: str = Field(min_length=100, max_length=MAX_JWS_LENGTH)
    allow_legacy_claim: bool = False
'''
TOKEN_CHECK = '''submitted_token = getattr(submitted, "appAccountToken", None)
if submitted_token is not None:
    with engine.connect() as connection:
        expected_token = connection.execute(text("""
            SELECT app_account_token::text
            FROM apple_account_tokens
            WHERE uid = :uid
        """), {"uid": identity["uid"]}).scalar_one_or_none()
    if (
        expected_token is None
        or str(expected_token).lower() != str(submitted_token).lower()
    ):
        raise HTTPException(
            status_code=403,
            detail="Apple purchase account token does not match this Huzur account.",
        )
'''
OLD_VERIFY = TOKEN_CHECK + '''else:
    if not payload.allow_legacy_claim:
        raise HTTPException(
            status_code=403,
            detail="Restore purchases to link this older Apple transaction.",
        )
entitlement = _fetch_current_entitlement(client, verifier, environment, submitted)
_persist_entitlement(identity["uid"], entitlement)
is_premium, active = _effective_entitlements(identity["uid"])
return {
    "verified": True,
    "is_premium": is_premium,
    "product_id": entitlement["product_id"],
    "status": entitlement["status"],
    "environment": entitlement["environment"],
    "expires_at": entitlement["expires_at"].isoformat() if entitlement["expires_at"] else None,
    "active_entitlements": active,
}
'''
OLD_WORLD = '''def _require_active_premium(connection, uid: str) -> None:
    entitlement = connection.execute(
        text("""
            SELECT product_id
            FROM premium_entitlements
            WHERE uid = :uid
              AND (
                (status = 'active' AND (expires_at IS NULL OR expires_at > NOW()))
                OR
                (status = 'billing_grace_period'
                 AND grace_expires_at IS NOT NULL
                 AND grace_expires_at > NOW())
              )
            ORDER BY verified_at DESC
            LIMIT 1
        """),
        {"uid": uid},
    ).scalar_one_or_none()
    if entitlement is None:
        raise HTTPException(
            status_code=403,
            detail="Dua paylaşımı için sunucuda doğrulanmış aktif Huzur Özel gerekir.",
        )
'''
OWNER_SQL = '''SELECT uid FROM apple_transaction_owners
WHERE original_transaction_id = :original_transaction_id
FOR UPDATE'''
# The request cannot select the ledger. Sandbox is opt-in per test UID.
SCOPE = '''def _crystal_scope(uid):
    import os
    test_uids = {v.strip() for v in os.environ.get("HUZUR_DUA_SANDBOX_UIDS", "").split(",")
                 if v.strip() and v.strip() != "*"}
    return "Sandbox" if uid and uid in test_uids else "Production"


'''
ACTIVE = """FROM premium_entitlements p
JOIN apple_transaction_owners o
  ON o.original_transaction_id = p.original_transaction_id AND o.uid = p.uid
WHERE p.uid = :uid AND lower(p.environment::text) = lower(:scope)
  AND p.verified_at IS NOT NULL
  AND (
    (p.product_id = 'com.ilahi.tefekkur.lifetime_access'
     AND p.status = 'active' AND p.expires_at IS NULL)
    OR (p.product_id IN ('com.ilahi.tefekkur.monthly','com.ilahi.tefekkur.annual')
        AND ((p.status = 'active' AND p.expires_at > NOW())
          OR (p.status = 'billing_grace_period' AND p.grace_expires_at > NOW())))
  )
ORDER BY p.verified_at DESC"""
NEW_WORLD = SCOPE + '''def _require_active_premium(connection, uid: str) -> None:
    entitlement = connection.execute(text("""
        SELECT p.product_id
''' + textwrap.indent(ACTIVE, '        ') + '''
        LIMIT 1 FOR SHARE OF p
    """), {"uid": uid, "scope": _crystal_scope(uid)}).scalar_one_or_none()
    if entitlement is None:
        raise HTTPException(
            status_code=403,
            detail="Dua paylaşımı için sunucuda doğrulanmış aktif Huzur Özel gerekir.",
        )
'''
GUARD = '''def _crystal_owner(connection, uid, entitlement, signed_token):
    scope = _crystal_scope(uid)
    original = str(entitlement["original_transaction_id"])
    if (str(entitlement["environment"]).lower() != scope.lower()
            or not original.isascii() or not original.isdecimal() or original.startswith("0")):
        raise HTTPException(status_code=403, detail="apple_environment_mismatch")
    params = {"oid": original}
    # Serialize the absent-row case as well as existing owners. The original
    # unique constraint and post-insert owner check are left in place.
    connection.execute(text("""
        SELECT pg_advisory_xact_lock(hashtextextended(CAST(:oid AS text), 0))
    """), params)
    owner = connection.execute(text("""
        SELECT uid FROM apple_transaction_owners
        WHERE original_transaction_id = :oid FOR UPDATE
    """), params).scalar_one_or_none()
    if owner is not None and owner != uid:
        raise HTTPException(status_code=409, detail="purchase_already_bound")
    old = connection.execute(text("""
        SELECT uid, environment FROM premium_entitlements
        WHERE original_transaction_id = :oid FOR UPDATE
    """), params).mappings().one_or_none()
    if old is not None and (old["uid"] != uid or str(old["environment"]).lower() != scope.lower()):
        raise HTTPException(status_code=409, detail="purchase_account_or_environment_mismatch")
    if signed_token is None:
        if owner != uid or old is None:
            raise HTTPException(status_code=403, detail="legacy_claim_requires_review")
    else:
        # Re-check inside the write transaction in case the account changed
        # while the Apple Server API request was in flight.
        expected = connection.execute(text("""
            SELECT app_account_token::text FROM apple_account_tokens
            WHERE uid = :uid FOR SHARE
        """), {"uid": uid}).scalar_one_or_none()
        if not expected or str(expected).lower() != str(signed_token).lower():
            raise HTTPException(status_code=403, detail="purchase_account_mismatch")


'''
NEW_VERIFY = TOKEN_CHECK + '''# The legacy flag is accepted for wire compatibility but cannot grant a claim.
scope = _crystal_scope(identity["uid"])
if str(getattr(environment, "value", environment)).lower() != scope.lower():
    raise HTTPException(status_code=403, detail="apple_environment_mismatch")
entitlement = _fetch_current_entitlement(client, verifier, environment, submitted)
original = str(entitlement["original_transaction_id"])
if (original != str(submitted.originalTransactionId)
        or str(entitlement["environment"]).lower() != scope.lower()):
    raise HTTPException(status_code=409, detail="apple_transaction_mismatch")
_persist_entitlement(identity["uid"], entitlement, _crystal_signed_token=submitted_token)
# Check the persisted current entitlement, not another plan or a stale JWS.
with engine.connect() as connection:
    rows = connection.execute(text("""
        SELECT p.original_transaction_id, p.transaction_id, p.product_id, p.status,
               p.expires_at, p.grace_expires_at
''' + textwrap.indent(ACTIVE, '        ') + '''
    """), {"uid": identity["uid"], "scope": scope}).mappings().all()
match = next((r for r in rows if str(r["original_transaction_id"]) == original
              and str(r["transaction_id"]) == str(entitlement["transaction_id"])
              and r["product_id"] == entitlement["product_id"]), None)
expiry = match["expires_at"] if match else None
grace = match["grace_expires_at"] if match and match["status"] == "billing_grace_period" else None
return {
    "verified": True,
    "uid": identity["uid"],
    "original_transaction_id": original,
    "is_premium": match is not None,
    "product_id": entitlement["product_id"],
    "status": match["status"] if match else "inactive",
    "environment": scope,
    "expires_at": expiry.isoformat() if expiry else None,
    "grace_expires_at": grace.isoformat() if grace else None,
    "active_entitlements": [dict(r) for r in rows],
}
'''


def require(ok, message):
    if not ok:
        raise ValueError(message)


def single(items, label):
    found = list(items)
    require(len(found) == 1, "Expected exactly one " + label)
    return found[0]


def named(tree, name):
    return single((n for n in tree.body if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef))
                   and n.name == name), name)


def normalized(node):
    # Only SQL whitespace and Python formatting may differ in the known blocks.
    for item in ast.walk(node):
        if isinstance(item, ast.Constant) and isinstance(item.value, str) and item.value.lstrip().startswith("SELECT "):
            item.value = " ".join(item.value.split())
    return ast.dump(node)


def begin(fn):
    return single((n for n in ast.walk(fn) if isinstance(n, ast.With) and len(n.items) == 1
                   and ast.unparse(n.items[0].context_expr) == 'engine.begin()'
                   and isinstance(n.items[0].optional_vars, ast.Name)), 'engine.begin() in ' + fn.name)


def transform(premium, world):
    """All structural checks run before either file is opened for writing."""
    require('_crystal_' not in premium + world, "Already patched or conflicting helper")
    tree, wt = ast.parse(premium), ast.parse(world)
    require(normalized(named(tree, 'VerifyTransactionInput')) == normalized(ast.parse(INPUT_MODEL).body[0]),
            'VerifyTransactionInput changed')
    for name in ('_environment_from_payload', '_apple_components', '_effective_entitlements'):
        named(tree, name)
    fetch = named(tree, '_fetch_current_entitlement')
    require(all(k in ast.unparse(fetch) for k in ('original_transaction_id', 'environment', 'grace_expires_at')),
            'Unexpected Apple entitlement mapping')
    verify = named(tree, 'verify_premium')
    expected = [normalized(x) for x in ast.parse(OLD_VERIFY).body]
    found = []
    for parent in ast.walk(verify):
        for _, block in ast.iter_fields(parent):
            if not isinstance(block, list) or not block or not isinstance(block[0], ast.stmt):
                continue
            if len(block) >= len(expected) and [normalized(x) for x in block[-len(expected):]] == expected:
                found.append((block[-len(expected)], block[-1]))
    first, last = single(found, 'known verify_premium ending')
    before = ''.join(premium.splitlines(True)[verify.lineno - 1:first.lineno - 1])
    require('verify_and_decode_signed_transaction' in before and 'submitted' in before,
            'Cannot confirm the existing Apple signature verification')
    persist = named(tree, '_persist_entitlement')
    args = persist.args
    require(isinstance(persist, ast.FunctionDef) and not persist.decorator_list and
            len(args.args) == 2 and not any((args.posonlyargs, args.kwonlyargs, args.vararg,
                                             args.kwarg, args.defaults)), 'Unexpected persistence signature')
    transaction = begin(persist)
    require(transaction in persist.body, 'Unexpected nested persistence transaction')
    owner_queries = [' '.join(c.value.split()) for c in ast.walk(transaction)
                     if isinstance(c, ast.Constant) and isinstance(c.value, str)]
    require(' '.join(OWNER_SQL.split()) in owner_queries and
            any('INSERT INTO apple_transaction_owners' in q for q in owner_queries)
            and any('INSERT INTO premium_entitlements' in q for q in owner_queries)
            and '409' in ast.unparse(transaction), 'Ownership lock, conflict or write block changed')
    posting = named(wt, 'create_dua_post')
    call = single((n for n in ast.walk(begin(posting)) if isinstance(n, ast.Call)
                   and ast.unparse(n) == '_require_active_premium(connection, uid)'), 'posting gate')
    require(call.lineno > posting.lineno, 'Unexpected posting code')
    gate = named(wt, '_require_active_premium')
    require(normalized(gate) == normalized(ast.parse(OLD_WORLD).body[0]), 'Dua authorization SQL changed')

    # Splice complete statements only. Do not regenerate or reformat unrelated code.
    lines = premium.splitlines(True)
    header = ''.join(lines[persist.lineno - 1:persist.body[0].lineno - 1])
    require(re.fullmatch(r'def _persist_entitlement\([^()]*\)\s*(?:->\s*[^:\n]+)?\s*:\s*', header),
            'Unexpected persistence header')
    end = header.rindex(')')
    header = header[:end].rstrip().rstrip(',') + ', *, _crystal_signed_token=None' + header[end:]
    stm = transaction.body[0]
    require(stm.lineno > transaction.lineno, 'Expected a multiline transaction')
    guard = (' ' * stm.col_offset + '_crystal_owner(' + transaction.items[0].optional_vars.id +
             ', ' + args.args[0].arg + ', ' + args.args[1].arg + ', _crystal_signed_token)\n')
    edits = [(first.lineno - 1, last.end_lineno, textwrap.indent(NEW_VERIFY, ' ' * first.col_offset)),
             (persist.lineno - 1, persist.body[0].lineno - 1, SCOPE + GUARD + header),
             (stm.lineno - 1, stm.lineno - 1, guard)]
    for start, stop, content in sorted(edits, reverse=True):
        lines[start:stop] = [content]
    premium = ''.join(lines)
    lines = world.splitlines(True)
    lines[gate.lineno - 1:gate.end_lineno] = [NEW_WORLD]
    world = ''.join(lines)
    for name, source in zip(FILES, (premium, world)):
        compile(source, name, 'exec')
    require('payload.allow_legacy_claim' not in ast.unparse(named(ast.parse(premium), 'verify_premium')),
            'Legacy claim path remains')
    return dict(zip(FILES, (premium, world)))


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


def fingerprint(files):
    return digest(digest(Path(__file__).read_text()) + ''.join(digest(files[n]) for n in FILES))


def read_files(directory):
    require(directory.is_dir() and not directory.is_symlink(), 'Missing or symbolic directory')
    files = {}
    for name in FILES:
        path = directory / name
        meta = path.lstat()
        require(stat.S_ISREG(meta.st_mode) and meta.st_nlink == 1 and meta.st_uid == os.geteuid()
                and not meta.st_mode & 0o022, 'Expected a single, owner-controlled regular file: ' + name)
        files[name] = path.read_bytes().decode()
    return files


def replace(directory, old, new):
    staged, changed = [], []
    try:
        for name in FILES:
            path = directory / name
            meta = path.stat()
            with tempfile.NamedTemporaryFile(dir=directory, delete=False) as target:
                staged.append(Path(target.name))
                os.fchown(target.fileno(), meta.st_uid, meta.st_gid)
                os.fchmod(target.fileno(), stat.S_IMODE(meta.st_mode))
                target.write(new[name].encode())
                target.flush()
                os.fsync(target.fileno())
        require(read_files(directory) == old, 'Source changed during preparation')
        for name, tmp in zip(FILES, staged):
            os.replace(tmp, directory / name)
            changed.append(name)
        require(read_files(directory) == new, 'Write verification failed')
    except BaseException:
        for name in changed:
            path = directory / name
            if path.read_bytes() == new[name].encode():
                with tempfile.NamedTemporaryFile(dir=directory, delete=False) as target:
                    os.fchmod(target.fileno(), stat.S_IMODE(path.stat().st_mode))
                    target.write(old[name].encode())
                    target.flush()
                    os.fsync(target.fileno())
                os.replace(target.name, path)
        raise
    finally:
        for tmp in staged:
            tmp.unlink(missing_ok=True)


def run(root, apply=None, rollback=None, diff=False):
    require(root.is_absolute() and root.resolve() == root, 'Use the physical absolute backend path')
    directory = root / 'app'
    current = read_files(directory)
    if rollback:
        backup = Path(rollback)
        require(backup.parent == root.parent and backup.name.startswith('huzur-299-backup-')
                and backup.resolve() == backup, 'Unexpected backup location')
        original = read_files(backup)
        manifest = json.loads((backup / 'manifest.json').read_text())
        require(manifest == {'root': str(root), 'fingerprint': fingerprint(original)},
                'Backup or patch tool has changed')
        patched = transform(*(original[n] for n in FILES))
        require(all(current[n] in (patched[n], original[n]) for n in FILES), 'Refusing rollback over later edits')
        replace(directory, current, original)
        print('RESTORED')
        return
    new = transform(*(current[n] for n in FILES))
    token = fingerprint(current)
    if apply is None:
        if diff:
            for name in FILES:
                print(''.join(difflib.unified_diff(current[name].splitlines(True), new[name].splitlines(True),
                                                   name, name, n=0)))
        print('CHECKED', token)
        return
    require(apply == token, 'Source or patch changed after check')
    backup = Path(tempfile.mkdtemp(prefix='huzur-299-backup-', dir=root.parent))
    for name in FILES:
        (backup / name).write_bytes(current[name].encode())
    (backup / 'manifest.json').write_text(json.dumps({'root': str(root), 'fingerprint': token}))
    require(read_files(backup) == current, 'Incomplete backup')
    print('BACKUP', backup, flush=True)
    replace(directory, current, new)
    print('APPLIED')
    return backup


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path('/home/ubuntu/huzur-backend'))
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--check', action='store_true')
    mode.add_argument('--diff', action='store_true')
    mode.add_argument('--apply', metavar='CHECKED_SHA256')
    mode.add_argument('--rollback', type=Path, metavar='BACKUP')
    cli = parser.parse_args()
    os.umask(0o077)
    try:
        run(cli.root, cli.apply, cli.rollback, cli.diff)
    except (ValueError, SyntaxError, OSError, KeyError) as error:
        raise SystemExit('Stopped: ' + str(error)) from None
