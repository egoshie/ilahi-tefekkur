import 'quran_rewarded_ad_service.dart';

/// Discovery grants no reward. The server checks the profile and owner again
/// when issuing each single-use ticket. The store build excludes pilot mode.
abstract final class AdaptiveReleaseScope {
  static bool prayerPins(Map<String, dynamic>? feed) {
    if (feed == null ||
        feed['capability'] != 's2s-v2' ||
        feed['game_id'] != QuranRewardedAdService.gameId ||
        feed['placement'] != QuranRewardedAdService.placementId ||
        feed['posts'] is! List ||
        feed['server_ms'] is! int ||
        (feed['server_ms'] as int) <= 0) {
      return false;
    }
    return (feed['phase'] == 'live' && feed['verified_pair'] == true) ||
        (const bool.fromEnvironment('HUZUR_PIN_PILOT') &&
            feed['phase'] == 'pilot' &&
            feed['can_pin'] == true);
  }

  static bool get cloudPreferences =>
      const bool.fromEnvironment('HUZUR_SYNC_READY');
  static bool get sharedCorrections =>
      const bool.fromEnvironment('HUZUR_REVIEW_READY');
}
