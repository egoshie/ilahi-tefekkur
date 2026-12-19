import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/adaptive_release_scope.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/adaptive_cloud.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/reviewed_sources.dart';

void main() {
  test('199.99.99 keeps unverified online additions unavailable', () async {
    expect(AdaptiveReleaseScope.prayerPins(null), isFalse);
    expect(AdaptiveReleaseScope.cloudPreferences, isFalse);
    expect(AdaptiveReleaseScope.sharedCorrections, isFalse);
    await expectLater(AdaptiveCloud.download('test'), throwsStateError);
    expect(await ReviewedSources.read('test'), isEmpty);
    expect(await ReviewedSources.canReview('test'), isFalse);
    await expectLater(
        ReviewedSources.submit('test', 0, 2, 153), throwsStateError);
  });
}
