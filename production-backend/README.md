# Production backend staging — Crystal 100.0.2

Source reviewed: owner-provided HUZUR_BACKEND_100_0_2_SOURCE.zip (21 source/migration files). The live API uses FastAPI, SQLAlchemy and PostgreSQL. The public repository contains only the new migration and synthetic tests, not the uploaded backend or credentials. The archive lacks the original base schema, requirements lock, Unity callback configuration and production tests.

## Staged SQL
The migration adds separate UTC daily counters, opaque intent/token identifiers, order digest replay protection, post/account cascade cleanup, and a moderation-aware active pin view. It preserves existing Premium publishing eligibility. Per-account transaction advisory locks serialize pin mutations. It does not expose an HTTP callback, modify the live feed or advertise pin_capability. The internal accept_verified function is not a signature verifier and must never be exposed directly. All functions are invoker-security and public execute privileges are revoked.

The synthetic fixture tests actual PostgreSQL behavior, not the live schema. Before applying, inspect the real schema, role ownership, indexes, deletion order and migration history; use a disposable restored schema and verify concurrent transactions. Confirm the database role has the intended privileges. Do not run the migration on the production database yet.

## Required integration
- Verify Unity support activation, exact signed callback fields and response contract, installed iOS SDK correlation, and secret handling. Reject unsigned, malformed, duplicate and wrong-product callbacks. Use the provider's authenticated order ID digest; never accept client completion.
- Add authenticated begin/status/ad endpoints to FastAPI using existing Firebase Auth/App Check. Map expected database errors to safe HTTP responses; use cryptographically random 48-hex tokens. Apply the migration and integrate the view into the existing blocked-user-aware feed only after testing. Never advertise pin_capability until all of these work. Keep existing feed behavior otherwise.
- Validate expiry, moderation, account deletion, retention, concurrency, UTC boundary and real device reward flow on staging. No live VDS/Firebase changes or App Store upload were made.
