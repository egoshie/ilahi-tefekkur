# Production backend staging — Crystal 100.0.2

Source reviewed: owner-provided HUZUR_BACKEND_100_0_2_SOURCE.zip (21 source/migration files). The live API uses FastAPI, SQLAlchemy and PostgreSQL. The public repository contains only the new migration and synthetic tests, not the uploaded backend or credentials. The archive lacks the original base schema, requirements lock, Unity callback configuration and production tests.

## Staged SQL
The migration adds separate UTC daily counters, opaque intent/token identifiers, order digest replay protection, post/account cascade cleanup, and a moderation-aware active pin view. It preserves existing Premium publishing eligibility. Per-account transaction advisory locks serialize pin mutations. The migration alone does not expose an HTTP callback or modify the feed. The staged FastAPI adapter verifies signed callbacks before invoking accept_verified; the SQL function must never be exposed directly. All functions are invoker-security and public execute privileges are revoked.

The synthetic fixture tests actual PostgreSQL behavior, not the live schema. Before applying, inspect the real schema, role ownership, indexes, deletion order and migration history; use a disposable restored schema and verify concurrent transactions. Confirm the database role has the intended privileges. Do not run the migration on the production database yet.

## Required integration
- Verify Unity support activation, exact signed callback fields and response contract, installed iOS SDK correlation, and secret handling. Reject unsigned, malformed, duplicate and wrong-product callbacks. Use the provider's authenticated order ID digest; never accept client completion.
- The staged adapter implements authenticated begin/status/ad endpoints, safe error mapping, random tokens and a conditional feed join. Prepare the overlay against the exact reviewed snapshot; test on staging before applying. Never advertise pin_capability until all integration checks pass.
- Validate expiry, moderation, account deletion, retention, concurrency, UTC boundary and real device reward flow on staging. No live VDS/Firebase changes or App Store upload were made.

## Prepare source overlay (not deployment)

    python3 production-backend/prepare_patch.py --backend-dir ~/huzur-backend --output ~/huzur-pin-overlay-100.0.2

The tool verifies SHA-256 of the uploaded world_api.py and main.py, refuses drift, and writes only a separate five-file overlay. It does not read .env, modify the backend, or apply SQL. Review the generated diff and use a disposable restored database first. Existing endpoints remain unchanged when the flag is off.

Unity documentation: https://docs.unity.com/en-us/ads-ios/4.20.0/sdk-integration/s2s-redeem-callbacks . Proposed callback path is /v1/dua/pins/unity/redeem?productid=dua_pin_v1. Unity must confirm the exact callback and installed SDK behavior. The verifier accepts only the four expected fields, verifies the provider HMAC using a constant-time comparison, and hashes the authenticated order ID before storage. The documented success response is plain text 1. Configure HUZUR_PIN_UNITY_SECRET only on the server; HUZUR_PIN_UNITY_CIDRS must contain the current official networks, and trusted proxy handling must be verified. Keep HUZUR_DUA_PIN_ENABLED unset or 0 until real acceptance. Do not log callback query strings or share the secret. The callback is unavailable without all configuration. The current test suite does not prove a real Unity callback, real schema compatibility, or proxy behavior.
