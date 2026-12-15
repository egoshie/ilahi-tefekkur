import '../../core/services/database_seeder.dart';
import '../../core/services/offline_sacred_repository.dart';
import '../../l10n/language.dart';
import '../../l10n/readings.dart';
import 'history_sources.dart';

enum SourceProblem { missing, limit, unsupported, image }

String surahName(int n, String lang) => switch (lang) {
      'en' => surahNamesEn[n - 1],
      'ar' => surahNamesAr[n - 1],
      _ => OfflineSacredRepository.kSurahNamesTr[n - 1]
    };

/// These are the only routes available to chat. Identifiers have no URI,
/// entitlement, account or playback state fields.
class GuideAction {
  final String name;
  final int? number;
  final int? firstVerse, lastVerse;
  const GuideAction._(this.name, [this.number, this.firstVerse, this.lastVerse]);
  String get id => firstVerse != null
      ? '$name:$number:$firstVerse:$lastVerse'
      : number == null ? name : '$name:$number';
  String get marker => '[[HUZUR_ACTION:$id]]';
  static const tabs = {
    'home': 0,
    'quran': 1,
    'zikr': 2,
    'tools': 3,
    'hifz': 4,
    'planner': 5
  };
  static const _keywords = {
    'rewards':
        'huzur odulleri|huzur odullerini|huzur rewards|rewards|oduller|مكافات هوزور|مكافات',
    'profile':
        'profil|profilim|profilimi|hesabimi|profile|settings|ayarlar|dil secimi|account deletion|الملف الشخصي|حسابي|الاعدادات',
    'community':
        'dua birak|dua toplulugu|topluluk dualari|share a prayer|community prayers|ادعية المجتمع|شارك دعاء',
    'world': 'huzur dunya|huzur dunyayi|huzur world|عالم هوزور',
    'names':
        'esma|esmaul husna|esmaul husnayi|esmaul|names of allah|99 names|اسماء الله الحسنى',
    'hifz': 'hifz|hifzi|ezber|memorization|memorisation|الحفظ|تحفيظ',
    'planner':
        'plan|gunluk planim|planlayici|planner|reminders|hatirlatici|المخطط|خطتي',
    'zikr':
        'zikir|zikri|zikirmatik|zikirmatigi|tesbih|tespih|dhikr|tasbih|zikr|ذكر|الذكر|المسبحة',
    'tools':
        'araclar|pusula|kible|tools|qibla|compass|hijri|hicri|camiler|mosques|القبلة|البوصلة|الادوات',
    'saved': 'favoriler|favorilerim|favorites|favourites|المفضلة',
    'search': 'ayet ara|metin ara|search scriptures|البحث في النصوص',
    'torah':
        'tevrat|tevrati|eski ahit|torah|old testament|التوراة|العهد القديم',
    'gospel':
        'incil|incili|yeni ahit|gospel|new testament|الانجيل|العهد الجديد',
    'compare':
        'karsilastir|karsilastirmali|compare|comparison|تدبر مقارن|مقارنة',
    'premium':
        'premium|huzur ozel|abonelik|subscription|lifetime|restore purchases|اشتراك|الاشتراك|هوزور الخاص',
    'privacy': 'gizlilik|privacy|الخصوصية',
    'eula':
        'kullanim kosullari|kullanim sartlari|terms of use|eula|شروط الاستخدام',
    'home':
        'ana sayfa|anasayfa|home|namaz vakitleri|prayer times|مواقيت الصلاة|الرئيسية',
    'quran': 'kuran|kurani|mushaf|quran|المصحف|القران',
  };

  static GuideAction? parse(String id) {
    if (_keywords.containsKey(id)) return GuideAction._(id);
    final verses = RegExp(r'^listenverses:([1-9]\d{0,2}):([1-9]\d{0,2}):([1-9]\d{0,2})
    final match = RegExp(r'^(open|listen):([1-9]\d{0,2})$').firstMatch(id);
    if (match == null) return null;
    final n = int.parse(match[2]!);
    return n <= 114 ? GuideAction._(match[1]!, n) : null;
  }

  static final _tag =
      RegExp(r'\[\[HUZUR_ACTION:([a-z]+(?::[1-9]\d{0,2}){0,3})\]\]');
  static Iterable<GuideAction> fromMessage(
      String answer, String question) sync* {
    final allowed = forQuestion(question).map((a) => a.id).toSet();
    for (final id in _tag.allMatches(answer).map((m) => m[1]!).toSet()) {
      final action = parse(id);
      if (action != null && allowed.contains(id)) yield action;
    }
  }

  /// Only a user-requested contiguous range can become an audio action.
  static GuideAction? requestedVersePlayback(String question) {
    final text = fold(question);
    if (!RegExp('dinle|dinlet|okut|listen|recit|play |استمع|سماع|شغل|تلاوة')
        .hasMatch(text)) return null;
    try {
      final refs = References.parse(question, maxVerses: 30);
      if (refs.isEmpty || refs.any((a) => a.book != 0)) return null;
      final start = refs.first;
      for (var i = 0; i < refs.length; i++) {
        if (refs[i].chapter != start.chapter ||
            refs[i].verse != start.verse + i) return null;
      }
      return GuideAction._('listenverses', start.chapter, start.verse,
          refs.last.verse);
    } on SourceProblem {
      return null;
    }
  }

  static List<GuideAction> forQuestion(String question) {
    final playback = requestedVersePlayback(question);
    if (playback != null) return [playback];
    final text = fold(question);
    final audio = RegExp('dinle|okut|listen|recit|play |استمع|سماع|شغل|تلاوة')
        .hasMatch(text);
    final surah = References.surahIn(text);
    if (surah != null &&
        (audio ||
            RegExp('sure|surah|سورة|oku|read|open|^yasin|افتح|ac\\b')
                .hasMatch(text))) {
      return [
        GuideAction._('open', surah),
        if (audio) GuideAction._('listen', surah)
      ];
    }
    return [
      for (final entry in _keywords.entries)
        if (hasTerm(text, entry.value)) GuideAction._(entry.key)
    ].take(3).toList();
  }

  String label(AppLocalizations t) => switch (name) {
        'open' => t.aiOpenSurah(surahName(number!, t.localeName)),
        'listen' => t.listenToSurah,
        'listenverses' => '${t.adaptiveListenVerses} · ${surahName(number!, t.localeName)} ${firstVerse == lastVerse ? firstVerse : '$firstVerse–$lastVerse'}',
        'home' => t.openHuzurHome,
        'quran' => t.openQuranAndScriptures,
        'hifz' => t.openMemorizationAcademy,
        'planner' => t.openMyDailyPlan,
        'zikr' => t.openDhikrAndTheNamesOf,
        'tools' => t.openQiblaAndTools,
        'premium' => t.exploreHuzurPremium,
        'names' => t.namesOfAllah,
        'world' => t.world,
        'community' => t.communityPrayers,
        'rewards' => t.rewardTitle,
        'profile' => t.myProfile,
        'torah' => t.torahBooks,
        'gospel' => t.gospelBooks,
        'compare' => t.compare,
        'saved' => t.myFavorites,
        'privacy' => t.privacyPolicy,
        'eula' => t.termsOfUse,
        'search' => t.searchLabel,
        _ => t.openSection,
      };
}

typedef VerseAddress = ({int book, int chapter, int verse});

class References {
  static final _surahs = <String, int>{
    for (var i = 1; i <= 114; i++)
      for (final lang in ['tr', 'en', 'ar']) fold(surahName(i, lang)): i,
    'yasin': 36,
    'yasini': 36,
    'ya sin': 36,
    'yaseen': 36,
    'ya seen': 36,
    'ياسين': 36,
    'inshirah': 94,
    'ashsharh': 94,
    'inshiraah': 94,
    'insirah': 94,
    'joseph': 12,
    'yousuf': 12,
    'al fatiha': 1,
    'fatiha': 1,
    'baqarah': 2,
  };
  static final _books = <String, int>{
    for (final book in DatabaseService.kAllBibleBooks)
      for (final alias in bookAliases(book)) fold(alias): book.bookId,
  };
  static RegExp _pattern(Map<String, int> map) {
    final names = map.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    return RegExp(
        r'(?<![\p{L}\p{N}])(' +
            names.map(RegExp.escape).join('|') +
            r')(?![\p{L}\p{N}])',
        unicode: true);
  }

  static final _names = _pattern(_surahs);
  static final _bookNames = _pattern(_books);
  static final _pair = RegExp(
      r'(?<!\d)(\d{1,6})\s*[:：/]\s*(\d{1,6})(?:\s*[-–]\s*(\d{1,6}))?(?!\d)');
  static int? surahIn(String text) {
    final m = _names.firstMatch(text);
    if (m != null) return _surahs[m[1]!];
    final n = RegExp(
            r'(?:surah?|sure|سورة)\s*(\d{1,3})(?!\d)|(\d{1,3})\s*\.?\s*(?:sure|surah)')
        .firstMatch(text);
    if (n == null) return null;
    final number = int.parse(n[1] ?? n[2]!);
    return number >= 1 && number <= 114 ? number : null;
  }

  static bool valid(int surah, int verse) =>
      surah >= 1 &&
      surah <= 114 &&
      verse >= 1 &&
      verse <= OfflineSacredRepository.kSurahAyahCounts[surah - 1];

  static List<VerseAddress> parse(String input, {int maxVerses = 6}) {
    final text = fold(
        input.replaceAll(RegExp(r'(?<=[\d٠-٩۰-۹])\s*(?:-|ile|to|إلى)\s*(?=[\d٠-٩۰-۹])', caseSensitive: false), '–'));
    final result = <VerseAddress>{};
    void add(int book, int chapter, int first, int last) {
      if (first <= 0 ||
          last < first ||
          chapter < 1 ||
          (book == 0
              ? !valid(chapter, last)
              : chapter >
                      DatabaseService.kAllBibleBooks[book - 1].totalChapters ||
                  last > 200)) {
        throw SourceProblem.missing;
      }
      if (last - first >= maxVerses) throw SourceProblem.limit;
      for (int v = first; v <= last; v++) {
        result.add((book: book, chapter: chapter, verse: v));
        if (result.length > maxVerses) throw SourceProblem.limit;
      }
    }

    final spans = <int>{};
    for (final m in _pair.allMatches(text)) {
      final prefix = text
          .substring(0, m.start)
          .trimRight()
          .replaceFirst(RegExp(r'[\s(,]+$'), '');
      final book = _bookNames.allMatches(prefix).lastOrNull;
      final name = _names.allMatches(prefix).lastOrNull;
      final chapter = int.parse(m[1]!);
      final verse = int.parse(m[2]!);
      final last = int.parse(m[3] ?? m[2]!);
      if (RegExp(r'\bsuresi$').hasMatch(prefix) &&
          (name == null || prefix.substring(name.end).trim() != 'suresi')) {
        throw SourceProblem.missing;
      }
      if (RegExp(r'(?:^|\s)(?:surah|سورة)\s+[\p{L}]+$', unicode: true)
              .hasMatch(prefix) &&
          (name == null || name.end != prefix.length)) {
        throw SourceProblem.missing;
      }
      // Yunus can be a surah (10) or a book (Jonah). Do not map
      // an explicit surah reference to the shorter Bible book.
      final namedSurah = name != null &&
          name.end == prefix.length &&
          _surahs[name[1]] == chapter;
      if (RegExp(r'(?:^|\s)(?:saat|time|الساعة)$').hasMatch(prefix)) continue;
      if (book != null && book.end == prefix.length && !namedSurah) {
        add(_books[book[1]!]!, chapter, verse, last);
      } else {
        if (name != null &&
            RegExp(r'^(?:\s*(?:suresi|sûresi|surah))?$')
                .hasMatch(prefix.substring(name.end)) &&
            _surahs[name[1]] != chapter) {
          throw SourceProblem.missing;
        }
        add(0, chapter, verse, last);
      }
      spans.add(m.start);
    }
    for (final name in _names.allMatches(text)) {
      final suffix = text.substring(name.end);
      final verse = RegExp(
              r'^\s*(?:(?:suresi(?:nin|nde)?|surah)\s*)?(?:(?:ayet|verse|ayah|اية|الاية)\s*)?(\d{1,6})(?:\s*[-–]\s*(\d{1,6}))?(?!\d)')
          .firstMatch(suffix);
      if (verse != null &&
          !spans.contains(
              name.end + verse.start + verse[0]!.indexOf(verse[1]!))) {
        add(0, _surahs[name[1]]!, int.parse(verse[1]!),
            int.parse(verse[2] ?? verse[1]!));
      }
    }
    return result.toList();
  }
}
).firstMatch(id);
    if (verses != null) {
      final n = int.parse(verses[1]!);
      final a = int.parse(verses[2]!);
      final b = int.parse(verses[3]!);
      if (!References.valid(n, a) || !References.valid(n, b) ||
          b < a || b - a >= 30) return null;
      return GuideAction._('listenverses', n, a, b);
    }
    final match = RegExp(r'^(open|listen):([1-9]\d{0,2})$').firstMatch(id);
    if (match == null) return null;
    final n = int.parse(match[2]!);
    return n <= 114 ? GuideAction._(match[1]!, n) : null;
  }

  static final _tag =
      RegExp(r'\[\[HUZUR_ACTION:([a-z]+(?::[1-9]\d{0,2})?)\]\]');
  static Iterable<GuideAction> fromMessage(
      String answer, String question) sync* {
    final allowed = forQuestion(question).map((a) => a.id).toSet();
    for (final id in _tag.allMatches(answer).map((m) => m[1]!).toSet()) {
      final action = parse(id);
      if (action != null && allowed.contains(id)) yield action;
    }
  }

  static List<GuideAction> forQuestion(String question) {
    final text = fold(question);
    final audio = RegExp('dinle|okut|listen|recit|play |استمع|سماع|شغل|تلاوة')
        .hasMatch(text);
    final surah = References.surahIn(text);
    if (surah != null &&
        (audio ||
            RegExp('sure|surah|سورة|oku|read|open|^yasin|افتح|ac\\b')
                .hasMatch(text))) {
      return [
        GuideAction._('open', surah),
        if (audio) GuideAction._('listen', surah)
      ];
    }
    return [
      for (final entry in _keywords.entries)
        if (hasTerm(text, entry.value)) GuideAction._(entry.key)
    ].take(3).toList();
  }

  String label(AppLocalizations t) => switch (name) {
        'open' => t.aiOpenSurah(surahName(number!, t.localeName)),
        'listen' => t.listenToSurah,
        'home' => t.openHuzurHome,
        'quran' => t.openQuranAndScriptures,
        'hifz' => t.openMemorizationAcademy,
        'planner' => t.openMyDailyPlan,
        'zikr' => t.openDhikrAndTheNamesOf,
        'tools' => t.openQiblaAndTools,
        'premium' => t.exploreHuzurPremium,
        'names' => t.namesOfAllah,
        'world' => t.world,
        'community' => t.communityPrayers,
        'rewards' => t.rewardTitle,
        'profile' => t.myProfile,
        'torah' => t.torahBooks,
        'gospel' => t.gospelBooks,
        'compare' => t.compare,
        'saved' => t.myFavorites,
        'privacy' => t.privacyPolicy,
        'eula' => t.termsOfUse,
        'search' => t.searchLabel,
        _ => t.openSection,
      };
}

typedef VerseAddress = ({int book, int chapter, int verse});

class References {
  static final _surahs = <String, int>{
    for (var i = 1; i <= 114; i++)
      for (final lang in ['tr', 'en', 'ar']) fold(surahName(i, lang)): i,
    'yasin': 36,
    'yasini': 36,
    'ya sin': 36,
    'yaseen': 36,
    'ya seen': 36,
    'ياسين': 36,
    'inshirah': 94,
    'ashsharh': 94,
    'inshiraah': 94,
    'insirah': 94,
    'joseph': 12,
    'yousuf': 12,
    'al fatiha': 1,
    'fatiha': 1,
    'baqarah': 2,
  };
  static final _books = <String, int>{
    for (final book in DatabaseService.kAllBibleBooks)
      for (final alias in bookAliases(book)) fold(alias): book.bookId,
  };
  static RegExp _pattern(Map<String, int> map) {
    final names = map.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    return RegExp(
        r'(?<![\p{L}\p{N}])(' +
            names.map(RegExp.escape).join('|') +
            r')(?![\p{L}\p{N}])',
        unicode: true);
  }

  static final _names = _pattern(_surahs);
  static final _bookNames = _pattern(_books);
  static final _pair = RegExp(
      r'(?<!\d)(\d{1,6})\s*[:：/]\s*(\d{1,6})(?:\s*[-–]\s*(\d{1,6}))?(?!\d)');
  static int? surahIn(String text) {
    final m = _names.firstMatch(text);
    if (m != null) return _surahs[m[1]!];
    final n = RegExp(
            r'(?:surah?|sure|سورة)\s*(\d{1,3})(?!\d)|(\d{1,3})\s*\.?\s*(?:sure|surah)')
        .firstMatch(text);
    if (n == null) return null;
    final number = int.parse(n[1] ?? n[2]!);
    return number >= 1 && number <= 114 ? number : null;
  }

  static bool valid(int surah, int verse) =>
      surah >= 1 &&
      surah <= 114 &&
      verse >= 1 &&
      verse <= OfflineSacredRepository.kSurahAyahCounts[surah - 1];

  static List<VerseAddress> parse(String input) {
    final text = fold(
        input.replaceAll(RegExp(r'(?<=[\d٠-٩۰-۹])\s*-\s*(?=[\d٠-٩۰-۹])'), '–'));
    final result = <VerseAddress>{};
    void add(int book, int chapter, int first, int last) {
      if (first <= 0 ||
          last < first ||
          chapter < 1 ||
          (book == 0
              ? !valid(chapter, last)
              : chapter >
                      DatabaseService.kAllBibleBooks[book - 1].totalChapters ||
                  last > 200)) {
        throw SourceProblem.missing;
      }
      if (last - first >= 6) throw SourceProblem.limit;
      for (int v = first; v <= last; v++) {
        result.add((book: book, chapter: chapter, verse: v));
        if (result.length > 6) throw SourceProblem.limit;
      }
    }

    final spans = <int>{};
    for (final m in _pair.allMatches(text)) {
      final prefix = text
          .substring(0, m.start)
          .trimRight()
          .replaceFirst(RegExp(r'[\s(,]+$'), '');
      final book = _bookNames.allMatches(prefix).lastOrNull;
      final name = _names.allMatches(prefix).lastOrNull;
      final chapter = int.parse(m[1]!);
      final verse = int.parse(m[2]!);
      final last = int.parse(m[3] ?? m[2]!);
      if (RegExp(r'\bsuresi$').hasMatch(prefix) &&
          (name == null || prefix.substring(name.end).trim() != 'suresi')) {
        throw SourceProblem.missing;
      }
      if (RegExp(r'(?:^|\s)(?:surah|سورة)\s+[\p{L}]+$', unicode: true)
              .hasMatch(prefix) &&
          (name == null || name.end != prefix.length)) {
        throw SourceProblem.missing;
      }
      // Yunus can be a surah (10) or a book (Jonah). Do not map
      // an explicit surah reference to the shorter Bible book.
      final namedSurah = name != null &&
          name.end == prefix.length &&
          _surahs[name[1]] == chapter;
      if (RegExp(r'(?:^|\s)(?:saat|time|الساعة)$').hasMatch(prefix)) continue;
      if (book != null && book.end == prefix.length && !namedSurah) {
        add(_books[book[1]!]!, chapter, verse, last);
      } else {
        if (name != null &&
            RegExp(r'^(?:\s*(?:suresi|sûresi|surah))?$')
                .hasMatch(prefix.substring(name.end)) &&
            _surahs[name[1]] != chapter) {
          throw SourceProblem.missing;
        }
        add(0, chapter, verse, last);
      }
      spans.add(m.start);
    }
    for (final name in _names.allMatches(text)) {
      final suffix = text.substring(name.end);
      final verse = RegExp(
              r'^\s*(?:(?:suresi(?:nin|nde)?|surah)\s*)?(?:(?:ayet|verse|ayah|اية|الاية)\s*)?(\d{1,6})(?:\s*[-–]\s*(\d{1,6}))?(?!\d)')
          .firstMatch(suffix);
      if (verse != null &&
          !spans.contains(
              name.end + verse.start + verse[0]!.indexOf(verse[1]!))) {
        add(0, _surahs[name[1]]!, int.parse(verse[1]!),
            int.parse(verse[2] ?? verse[1]!));
      }
    }
    return result.toList();
  }
}
