# Crystal release status

The independent Node backend modules are local previews. The 17.6 merge is complete (68200248fa5276535f648e0df96eecbe4c6ca7c7). The live backend source supplied separately by the owner is a Python FastAPI/PostgreSQL service, with Apple App Store Server Library verification, existing appAccountToken bindings, transaction owners, notification processing, moderation, admin panel and FCM outbox.

Decision: retain the live PostgreSQL data and Python service rather than replace them with a blank SQLite database. Existing Firebase UID is the stable ownership key. Use verified Apple provider subjects to link to the same UID, not a new random ID. No email-based matching. No ownership transfers or automatic claims. Keep tombstones and blocked/disabled identities separate. Reconcile Firestore freeAiUsage completedCount with the new quota ledger; reservations are not completed answers. Cutover requires a controlled write freeze or consistent delta reconciliation. Existing App Store sandbox/production separation needs review; account deletion needs to include new sessions and all migrated records. Source shows Firebase still used for auth, App Check, legacy Firestore cleanup and push delivery.

First run the read-only inventory using the live backend's existing virtual environment:
```sh
cd ~/ilahi_tefekkur
git pull --ff-only origin feature/huzur-16.2
~/huzur-backend/huzurvenv/bin/python tools/backend_migration_audit.py --backend-dir ~/huzur-backend
```
Only aggregate counts are output. This can incur Firestore reads. The inventory is bounded and deliberately fails if incomplete. Never share raw account/receipt exports or keys. No production database changes, restart, data import or authorization are performed. No live migration was run by CI. Tests exercise classification using synthetic data.

Release remains blocked pending migration, Apple session revocation and Keychain, native app attestation, AI/provider consent, APNs production integration, actual iOS integration tests and deployment. The existing App Store upload gate remains unchanged. Do not delete Firebase or point clients at the local preview.
