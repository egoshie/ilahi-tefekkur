# Crystal release status

The independent backend is currently a local preview. New Flutter transport is a testable foundation, not a replacement for production auth or AI screens. No live data or secrets have been migrated. The App Store upload workflow intentionally refuses Crystal uploads on feature/huzur-16.2 until actual production identity and token revocation, Keychain, migration, AI consent, StoreKit entitlement verification, APNs, moderation, HTTPS deployment and iOS acceptance tests are in place. The release gate must be replaced with real automated checks rather than a superficial ready flag.

The user's validated 17.6 VDS commit is not in this GitHub history; integrate it before changing build version or preparing a release. Keep both parents, never force push, and preserve the manual-only upload workflow. Do not delete Firebase data or switch the API origin prematurely.
