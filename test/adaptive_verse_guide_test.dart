import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/assistant_guide.dart';

void main() {
  test('Exact verse and range navigation is validated locally', () {
    expect(GuideAction.requestedVersePlayback('Bakara 2:255 dinlet')?.id,
        'listenverses:2:255:255');
    expect(GuideAction.requestedVersePlayback('Yusuf 12:86–92 dinle')?.id,
        'listenverses:12:86:92');
    expect(GuideAction.requestedVersePlayback('Yusuf 86 ile 92 ayetlerini dinle')?.id,
        'listenverses:12:86:92');
    expect(GuideAction.requestedVersePlayback('İnşirah 94:9 dinle'), isNull);
    expect(GuideAction.parse('listenverses:12:92:86'), isNull);
    expect(GuideAction.parse('listenverses:2:1:31'), isNull);
    expect(GuideAction.requestedVersePlayback('Yasin Suresini dinle'), isNull);
    expect(GuideAction.fromMessage(
        '[[HUZUR_ACTION:listenverses:2:255:255]]',
        'Bakara 2:255 dinlet').single.id, 'listenverses:2:255:255');
    expect(GuideAction.fromMessage(
        '[[HUZUR_ACTION:listenverses:2:255:255]]',
        'Mülk 67:2 dinlet'), isEmpty);
  });
}
