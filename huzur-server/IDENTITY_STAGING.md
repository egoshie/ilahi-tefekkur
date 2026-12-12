# Crystal PostgreSQL identity staging

The read-only production inventory reported 2 Apple-linked accounts, no conflicts, both UIDs in huzur_users, one UID with Premium ownership, and no freeAiUsage documents. Counts can change. The next tool rechecks these expected counts and refuses inconsistent mappings.

Default mode is a read-only plan. Explicit --stage creates only huzur_crystal_stage.identity_snapshot, with a SHA-256 Apple subject digest, unchanged legacy UID and completed AI count. It is a sensitive internal staging snapshot, not anonymous data or an authorization source. No raw identities are printed. It never overwrites an existing differing snapshot, never changes existing user/purchase records and never restarts the API. PostgreSQL transaction rollback protects against partial writes. Source reads from Firebase and PostgreSQL are not an atomic snapshot, so do not use it for login before final reconciliation under a controlled cutover. The staged schema must be removed or integrated into account deletion before production activation.

Five synthetic tests cover mapping, counts, reservations and conflict refusal. They do not verify actual database permissions or exercise the production database. If stage fails due to permission, do not elevate privileges or change existing schema grants without review.

From ~/ilahi_tefekkur use the existing backend Python virtual environment:
```sh
~/huzur-backend/huzurvenv/bin/python tools/prepare_crystal_identity.py --backend-dir ~/huzur-backend --expected-accounts 2 --expected-quota-docs 0
```
After verifying the read-only plan and confirming staging, append --stage. No live authentication or public API is activated. No Firebase resources are deleted.
