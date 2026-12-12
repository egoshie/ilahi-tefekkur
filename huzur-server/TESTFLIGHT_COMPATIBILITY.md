# Crystal 17.7 compatibility test

This separate branch is based on the merged 17.6 source and tested Crystal UI. It deliberately keeps existing Firebase auth, App Check, live HTTPS Python API, purchases, and community notifications. The independent backend modules remain inactive. No staging identity records are used for login. Do not market this build as Firebase-free 18.0.

The regular development branch feature/huzur-16.2 retains its Crystal release gate and is not modified. The existing signed IPA workflow runs only on explicit workflow_dispatch; upload_to_app_store defaults to false. For an internal TestFlight test, the repository owner must manually dispatch the workflow on testflight/crystal-17.7 with upload_to_app_store=true. Verify that 17.7 is an unused build number in App Store Connect first. The normal analysis, Flutter tests, signing, archive, integrity checks and encrypted artifacts remain required. No upload to App Store Connect has yet been attempted. Apple processing or tester availability is not guaranteed.

Do not submit to public App Review from this branch as the completed migration. Keep the existing backend running; use existing user accounts and verify login, purchase restore, prayers, widgets, AI, dua, moderation, zikir and notifications on a real iPhone. No production migration or Firebase deletion is performed here.
