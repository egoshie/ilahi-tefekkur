# Crystal 100.0.2 — development status

Base: 100.0.1, commit 835b215682367d85b0c56bd6fbcf37cf1e192008. Scoped internal TestFlight candidate; public release is not authorized.

Implemented in source:
- Cross-chat retrieval is relevance-filtered and limited to four matching turns; unrelated conversations are excluded, explicit name recall is supported, and serialized context is capped at 12,000 characters.
- Address-only shared correction pipeline in source: explicit submit, UTC quota, Apple UID/App Check, reviewer-only moderation, immutable catalog revisions and rollback; optional catalog read falls back to bundled sources. A claim-gated reviewer screen displays bundled evidence and revision history, with explicit approval and rollback confirmation. Firebase deployment and real integration acceptance remain required.
- Per-account opt-in presentation preferences and separately enabled cross-chat context. Feedback is stored locally; rejected answers are excluded from future memory context.
- Optional explicit Firebase callable upload/download/delete of four bounded presentation preferences (length, format, answer language, learning style) only; no raw chats. Requires deployment and real-device validation. Account deletion trigger is included.
- Visual transcript matching scans original Arabic only, rejects non-unique matches, and avoids using translations or headings as image evidence. Text-answer regeneration requires explicit confirmation and uses the ordinary access flow. Explicit verse/quotation requests skip the shared catalog network call.
- Graphite/navy assistant styling, three languages, and provider-neutral normal chat wording; accurate provider disclosures remain in consent and legal documents.
- Bounded local topic-to-verse address index for common Turkish, English and Arabic questions. Multi-topic retrieval interleaves addresses; explicit verse requests retain priority. The index does not ingest feedback or publish personal data.
- Exact validated single-verse and contiguous range playback (up to 30 verses), using the existing player and reward gate.
- Isolated prayer-pin server prototype and synthetic tests: two signed reward callbacks, two completed pins per UTC day, four verified views maximum, five-hour expiry, ownership/moderation/expiry checks and replay protection. Capability-gated Flutter UI, iOS opaque reward token bridge and preview feed ordering are now implemented. Not connected to production. The prototype is not a production database migration.

Remaining before distribution:
- Run validation and unsigned iOS compilation on the final commit, resolve any failures, and exercise on a device.
- Verify the actual production FastAPI/PostgreSQL source, Unity server-side callback configuration and supported SDK correlation method. Do not trust client ad-completion flags for public pin privileges. Implement and test production migration, endpoint authorization, feed ordering and account/day concurrency. Verify the staged UI on device. Confirm existing prayer publishing eligibility separately.
- Deploy and validate adaptivePreferences, deleteAdaptivePreferencesForAccount and adaptiveCorrections, including deletion behavior, App Check, reviewer permissions and concurrency. No deployment was performed by these commits.
- Seed and validate the reviewed source catalog with actual editorial review, complete real-device design, accessibility, navigation and blinded visual acceptance. Current RAG uses verified bundled Quran addresses and approved additions; a licensed hadith corpus has not been integrated. Wikipedia uses fixed topics only. Never publish private chat data or claim model retraining.
- App Store upload is intentionally blocked in the branch workflow. Remove the release gate only after acceptance of the remaining work.

No live server, stable branch, App Store release, or production user data was changed.

Unity S2S requires explicit activation by Unity support and a configured secret callback. The app's capability gate stays closed unless the API advertises `pin_capability: s2s-v1`. Only opaque single-use tokens go to Unity; no prayer, chat or Firebase UID is provided. The production adapter must verify callbacks independently of client results.

Production SQL migration, conditional FastAPI adapter, signature verification and a source-hash-checked overlay generator are staged under production-backend/. The live server and capability remain unchanged. PostgreSQL fixture and Python signature tests are configured in Production PostgreSQL pin staging; real schema, proxy, Unity and device acceptance remain blocking.

## 100.0.2 reduced release scope
Owner requested postponement of prayer pinning. The client explicitly disables pins even if the server advertises capability. New cloud preference synchronization and shared corrections are also disabled at UI, route and callable boundaries pending verified Firebase deployment; local adaptive memory, bundled Quran retrieval, verified navigation, vision text matching, existing ads, community posting and premium remain available. The prepared backend and Firebase code are retained. No new service deployment is required for these deferred features. The workflow permits an explicitly acknowledged internal TestFlight upload only after all three exact-commit CI checks, signing and Apple build-number validation. This is not App Store review submission or public release. Real-device and production acceptance are still required before public distribution.
