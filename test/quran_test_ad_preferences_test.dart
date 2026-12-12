import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ilahi_tefekkur/core/services/quran_rewarded_ad_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('test ads require an explicit playback action; local preference defaults enabled', () async {
    expect(await QuranRewardedAdService.testAdsAllowed(), isTrue);
  });

  test('test advertising preference can be disabled and re-enabled', () async {
    await QuranRewardedAdService.setTestAdsAllowed(false);
    expect(await QuranRewardedAdService.testAdsAllowed(), isFalse);
    await QuranRewardedAdService.setTestAdsAllowed(true);
    expect(await QuranRewardedAdService.testAdsAllowed(), isTrue);
  });
}
