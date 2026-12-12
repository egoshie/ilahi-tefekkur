import 'package:flutter_test/flutter_test.dart';

import 'package:ilahi_tefekkur/core/services/hifz_progress_service.dart';
import 'package:ilahi_tefekkur/core/services/zikir_pro_analytics_service.dart';

void main() {
  group('Hıfz Pro tekrar aralıkları', () {
    test('ilk plan öğrenilen/ezberlenen/tekrar gereken durumlarını ayırır', () {
      expect(hifzSuggestedIntervalDays(HifzVerseStatus.learning), 1);
      expect(hifzSuggestedIntervalDays(HifzVerseStatus.memorized), 3);
      expect(hifzSuggestedIntervalDays(HifzVerseStatus.needsReview), 1);
    });

    test('tekrar tamamlandığında aralık kademeli ilerler', () {
      expect(
        hifzSuggestedIntervalDays(HifzVerseStatus.learning, afterReview: true),
        2,
      );
      expect(
        hifzSuggestedIntervalDays(HifzVerseStatus.memorized, afterReview: true),
        7,
      );
      expect(
        hifzSuggestedIntervalDays(HifzVerseStatus.needsReview,
            afterReview: true),
        1,
      );
    });
  });

  test('Zikir Pro tarih aralığı toplamlarını toplar', () {
    final history = <String, Map<String, int>>{
      '2026-11-28': {'sübhanallah': 10, 'elhamdülillah': 4},
      '2026-11-27': {'sübhanallah': 7},
      '2026-11-01': {'allahü ekber': 100},
    };

    expect(
      zikirAnalyticsTotalForDays(
        history,
        days: 2,
        now: DateTime.utc(2026, 11, 28, 12),
      ),
      21,
    );
  });
}
