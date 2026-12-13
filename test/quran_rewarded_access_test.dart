import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/quran_background_audio_service.dart';

void main() {
  group('Rewarded Quran access', () {
    test('first three completed surah playbacks are free', () {
      for (var completed = 0; completed < 3; completed++) {
        expect(
          QuranBackgroundAudioNotifier.canStartPlaylist(
            uid: 'account-a',
            isPremium: false,
            completedSurahCount: completed,
          ),
          isTrue,
        );
      }
    });

    test('fourth and later require a fresh reward', () {
      for (final completed in [3, 4, 100]) {
        expect(
          QuranBackgroundAudioNotifier.canStartPlaylist(
            uid: 'account-a',
            isPremium: false,
            completedSurahCount: completed,
          ),
          isFalse,
        );
        expect(
          QuranBackgroundAudioNotifier.canStartPlaylist(
            uid: 'account-a',
            isPremium: false,
            completedSurahCount: completed,
            earnedReward: true,
          ),
          isTrue,
        );
      }
    });

    test('premium bypasses ad requirement', () {
      expect(
        QuranBackgroundAudioNotifier.canStartPlaylist(
          uid: 'account-a',
          isPremium: true,
          completedSurahCount: 100,
        ),
        isTrue,
      );
    });
  });
}
