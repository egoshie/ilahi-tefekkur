import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ilahi_tefekkur/core/services/quran_rewarded_ad_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('local test advertising preference defaults enabled', () async {
    expect(await QuranRewardedAdService.testAdsAllowed(), isTrue);
  });

  test('test advertising preference can be disabled and re-enabled', () async {
    await QuranRewardedAdService.setTestAdsAllowed(false);
    expect(await QuranRewardedAdService.testAdsAllowed(), isFalse);
    await QuranRewardedAdService.setTestAdsAllowed(true);
    expect(await QuranRewardedAdService.testAdsAllowed(), isTrue);
  });

  test('disabling test ads persists across preference reads', () async {
    await QuranRewardedAdService.setTestAdsAllowed(false);
    expect(await QuranRewardedAdService.testAdsAllowed(), isFalse);
    expect(await QuranRewardedAdService.testAdsAllowed(), isFalse);
  });
}
