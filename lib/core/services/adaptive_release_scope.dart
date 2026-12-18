/// Build opt-ins require separate deployments and end-to-end verification.
abstract final class AdaptiveReleaseScope {
  static bool get prayerPins =>
      const bool.fromEnvironment('HUZUR_PIN_S2S_VERIFIED');
  static bool get cloudPreferences =>
      const bool.fromEnvironment('HUZUR_SYNC_READY');
  static bool get sharedCorrections =>
      const bool.fromEnvironment('HUZUR_REVIEW_READY');
}
