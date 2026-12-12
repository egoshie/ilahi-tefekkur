# Crystal 17.9 — Premium account isolation / internal TestFlight
Based on Crystal 17.8; existing Firebase and production backend retained.
- Only authenticated, account-scoped backend confirmation may enable Premium. Local StoreKit entitlements are candidates for verification, not authorization.
- Account changes clear state and invalidate outstanding responses; premium API requests bind to initiating UID. Explicit restore is the only flow permitted to request a legacy claim.
- Quran reader displays remaining device-local completed-surah quota; first three completed plays free, subsequent playlists require a rewarded test ad unless current Huzur account is verified Premium.
- Test ad IDs only; no live ads. Do not submit this branch as Firebase-free 18.0 or publish it publicly.
- Internal acceptance: verify account A Premium, sign out, account B free on same device/Apple purchase account, 4th completed-play gate, ad dismissal without reward, rewarded unlock, sign back into A, restore using rightful account, expired/revoked subscription and connection failure. Do not buy again simply to test. Backend deployment and real-device behavior not verified by unit tests.
