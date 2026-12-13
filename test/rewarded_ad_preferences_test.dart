import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ilahi_tefekkur/core/services/quran_rewarded_ad_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('local rewarded advertising preference defaults enabled', () async {
    expect(await QuranRewardedAdService.adsAllowed(), isTrue);
  });

  test('rewarded advertising preference can be disabled and re-enabled',
      () async {
    await QuranRewardedAdService.setAdsAllowed(false);
    expect(await QuranRewardedAdService.adsAllowed(), isFalse);
    await QuranRewardedAdService.setAdsAllowed(true);
    expect(await QuranRewardedAdService.adsAllowed(), isTrue);
  });

  test('disabling rewarded ads persists across preference reads', () async {
    await QuranRewardedAdService.setAdsAllowed(false);
    expect(await QuranRewardedAdService.adsAllowed(), isFalse);
    expect(await QuranRewardedAdService.adsAllowed(), isFalse);
  });
}
