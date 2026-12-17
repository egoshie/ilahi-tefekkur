# Crystal Adaptive Intelligence 100.0.2 — release acceptance

Development branch: feature/crystal-100.0.2-adaptive. Version 1.0.0+100.0.2. iOS 15 minimum. Preserve 100.0.1 and existing production entitlements.

## CI and private signed archive

From an authenticated terminal:

    gh run list --repo egoshie/ilahi-tefekkur --branch feature/crystal-100.0.2-adaptive --limit 6
    gh workflow run build_ios_ipa.yml --repo egoshie/ilahi-tefekkur --ref feature/crystal-100.0.2-adaptive -f check_unused_build=100.0.2 -f upload_to_app_store=false

The second command reads Apple build metadata only; check the result before preparing a signed archive. If the candidate has been used, do not reuse it. The archive workflow checks all three CI successes for the exact commit and validates app/widget version and signing. Once these pass:

    gh workflow run build_ios_ipa.yml --repo egoshie/ilahi-tefekkur --ref feature/crystal-100.0.2-adaptive -f upload_to_app_store=false

This creates an encrypted signed IPA artifact and encrypted symbols if signing and encryption secrets are valid. It does not upload to Apple. Do not expose signing credentials or encryption keys. The scoped 100.0.2 candidate disables prayer pins, cloud sync and shared corrections. An explicitly acknowledged internal TestFlight upload can be requested after exact-commit CI, signing and Apple build-number validation. Do not promote to public distribution before real-device acceptance.

## Firebase staging acceptance — deferred online features

Review the actual project and deploy only to an explicitly approved staging environment, using the existing authenticated Firebase CLI configuration. Relevant functions: adaptivePreferences, deleteAdaptivePreferencesForAccount, adaptiveCorrections. Firestore client access remains denied. Confirm Apple authentication, limited-use App Check, account deletion (including bulk deletion behavior), quota transactions and reviewer custom claim authorization in an emulator or staging project. Confirm no chat text is written to the shared catalog and that rollback works. Test an offline client with the bundled source fallback. No Firebase deployment is performed by this document.

## Production prayer pins — deferred to a later build

The repository contains a Node/SQLite preview, not the live FastAPI/PostgreSQL service. Obtain the exact current production source (without secrets or user data) and schema; review existing publish eligibility, moderation, feed ordering, account deletion, notifications and transaction boundaries. Confirm Unity support has enabled signed server callbacks and that the installed iOS SDK passes the documented opaque token. Integrate and test the production migration and callback independently, including concurrent reservations, replay, UTC rollover, expiry and ownership. Never accept a client completion flag as evidence. Keep pin_capability absent until verified. No VDS deployment is performed by this document.

## Real device acceptance

Exercise iOS 15 and current iOS, compact phones, Dynamic Type and RTL. Verify Apple login, purchase/restore, quota and rewards, offline fallback, widget, audio range and single verse, assistant history and memory opt-in/disable, cloud deletion, correction review and rollback. For vision use the blinded rubric in tools/score_assistant_images.py; report results only after collecting the full test set. Licensed hadith data and full visual/editorial acceptance remain outstanding. A green CI result is not proof of live integration or App Store readiness.

For internal evaluation only, after all three checks pass and the build number is confirmed unused:

    gh workflow run build_ios_ipa.yml --repo egoshie/ilahi-tefekkur --ref feature/crystal-100.0.2-adaptive -f internal_testflight=true -f upload_to_app_store=true

This uploads the signed archive to App Store Connect; it does not submit for public review or add testers. Restrict testing to the internal group. Test the existing features on device and complete public-release checks separately. Do not automatically release publicly.
