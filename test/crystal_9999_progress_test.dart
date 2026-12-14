import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/models/v42_models.dart';
import 'package:ilahi_tefekkur/core/services/user_progress_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  SavedVerseRef item(int n) => SavedVerseRef(
      key: 'verse-$n',
      tradition: 'quran',
      reference: '1:$n',
      arabic: '',
      turkish: '',
      savedAtEpochMs: n);
  for (final favorite in [true, false]) {
    test(
        'Parallel ${favorite ? 'favorites' : 'bookmarks'} preserve old and new items',
        () async {
      final key = favorite ? 'v42_favorites' : 'v42_bookmarks';
      SharedPreferences.setMockInitialValues({
        key: [jsonEncode(item(1).toJson())]
      });
      final store = UserProgressNotifier();
      addTearDown(store.dispose);
      final toggle = favorite ? store.toggleFavorite : store.toggleBookmark;
      await Future.wait([toggle(item(2)), toggle(item(3))]);
      final prefs = await SharedPreferences.getInstance();
      List<String> keys() => prefs
          .getStringList(key)!
          .map((e) => jsonDecode(e)['key'] as String)
          .toList();
      expect(keys(), ['verse-3', 'verse-2', 'verse-1']);
      await Future.wait([toggle(item(2)), toggle(item(2))]);
      expect(keys(), unorderedEquals(['verse-1', 'verse-2', 'verse-3']));
    });
  }
}
