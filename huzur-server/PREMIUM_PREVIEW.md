# Independent Premium ledger — sandbox preview

Uses the existing three StoreKit product identifiers. Each account receives a stable UUID appAccountToken; a verified transaction must match that UUID (or, for a missing token only, the existing owner of the original transaction) and the expected app, environment, product and ownership type. Original transaction IDs cannot be claimed by two accounts. Expiry and revocation are recorded; old JWS replay cannot undo a recorded revocation.

The adapter is designed for Apple's official Node SignedDataVerifier (https://github.com/apple/app-store-server-library-node), using operator-supplied trusted Apple root certificates, online checks and Sandbox. No library is installed or Apple API credentials configured by this commit. Tests use synthetic claims and a fake verifier; real Apple signatures are not exercised.

This module is not attached to production authorization or the Flutter purchase flow. Its response always sets is_premium=false and exposes candidate_active only for sandbox inspection. It cannot assign unbound legacy purchases or activate paid features. Do not replace the existing service until verified migration of previous appAccountTokens, live Apple Server API reconciliation and signed notification processing, revocation handling, account deletion and end-to-end StoreKit tests are complete. Keep current production purchase records untouched. Reconciliation is needed because a locally recorded signed transaction may be outdated.

Run npm test with Node 22.13+.
