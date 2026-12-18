import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/assistant_guide.dart';

void main() {
  for (final e in {
    'Bakara Suresi’nin 255. ayetini dinlet.': 'listenverses:2:255:255',
    'Yusuf Suresi’nin 86 ile 92. ayetleri arasını oku.': 'readverses:12:86:92',
    'Yusuf 86’dan 92’ye kadar dinlet.': 'listenverses:12:86:92',
    'Dua Bırak bölümünü aç.': 'community',
    'Huzur Ödülleri’ne git.': 'rewards',
    'Play Yusuf 86 to 92': 'listenverses:12:86:92',
    'استمع إلى سورة يوسف ٨٦ إلى ٩٢': 'listenverses:12:86:92',
  }.entries) {
    test(e.key,
        () => expect(GuideAction.forQuestion(e.key).firstOrNull?.id, e.value));
  }
  test('No whole surah fallback on invalid verse',
      () => expect(GuideAction.forQuestion('Yusuf 150 dinle'), isEmpty));
  test('Exact verse and range navigation is validated locally', () {
    expect(GuideAction.requestedVersePlayback('Bakara 2:255 dinlet')?.id,
        'listenverses:2:255:255');
    expect(GuideAction.requestedVersePlayback('Yusuf 12:86–92 dinle')?.id,
        'listenverses:12:86:92');
    expect(
        GuideAction.requestedVersePlayback('Yusuf 86 ile 92 ayetlerini dinle')
            ?.id,
        'listenverses:12:86:92');
    expect(GuideAction.requestedVersePlayback('İnşirah 94:9 dinle'), isNull);
    expect(GuideAction.parse('listenverses:12:92:86'), isNull);
    // The local player is bounded by the actual source; generated context
    // stays limited to six verses independently.
    expect(GuideAction.parse('listenverses:2:1:31')?.lastVerse, 31);
    expect(GuideAction.parse('listenverses:2:1:287'), isNull);
    expect(GuideAction.passage('Play 2:1–286')?.lastVerse, 286);
    expect(GuideAction.forQuestion('Yusuf 12:86, 12:92 dinle'), isEmpty);
    expect(() => References.parse('2:1–31'), throwsA(SourceProblem.limit));
    expect(GuideAction.requestedVersePlayback('Yasin Suresini dinle'), isNull);
    expect(
        GuideAction.fromMessage('[[HUZUR_ACTION:listenverses:2:255:255]]',
                'Bakara 2:255 dinlet')
            .single
            .id,
        'listenverses:2:255:255');
    expect(
        GuideAction.fromMessage(
            '[[HUZUR_ACTION:listenverses:2:255:255]]', 'Mülk 67:2 dinlet'),
        isEmpty);
  });
}
