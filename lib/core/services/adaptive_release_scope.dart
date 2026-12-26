import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'quran_rewarded_ad_service.dart';

/// Discovery grants no reward. The server checks the profile and owner again
/// when issuing each single-use ticket. Pilot visibility is also restricted
/// to a sandbox receipt or a developer opted in to a local pilot build.
abstract final class AdaptiveReleaseScope {
  static const _bridge = MethodChannel('com.ilahi.tefekkur/native_bridge');

  static Future<bool> canShowPins(Map<String, dynamic> feed) async {
    if (prayerPins(feed)) return true;
    if (feed['phase'] != 'pilot' ||
        feed['can_pin'] != true ||
        !_matches(feed)) {
      return false;
    }
    try {
      return await _bridge
              .invokeMethod<bool>('isPinPilotReceipt')
              .timeout(const Duration(seconds: 4)) ==
          true;
    } catch (_) {
      return false;
    }
  }

  static bool _matches(Map<String, dynamic>? feed) {
    if (feed == null ||
        feed['capability'] != 's2s-v2' ||
        feed['game_id'] != QuranRewardedAdService.activeGameId ||
        feed['placement'] != QuranRewardedAdService.activePlacementId ||
        feed['posts'] is! List ||
        feed['server_ms'] is! int ||
        (feed['server_ms'] as int) <= 0) {
      return false;
    }
    return true;
  }

  static bool prayerPins(Map<String, dynamic>? feed) {
    if (feed == null || !_matches(feed)) return false;
    return (feed['phase'] == 'live' && feed['verified_pair'] == true) ||
        (!kReleaseMode &&
            const bool.fromEnvironment('HUZUR_PIN_PILOT') &&
            feed['phase'] == 'pilot' &&
            feed['can_pin'] == true);
  }

  static bool get cloudPreferences =>
      const bool.fromEnvironment('HUZUR_SYNC_READY');
  static bool get sharedCorrections =>
      const bool.fromEnvironment('HUZUR_REVIEW_READY');
}
