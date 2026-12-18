import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:html/parser.dart' as html;
import '../../core/services/database_seeder.dart';
import '../../core/services/global_sacred_search_service.dart';
import '../../core/services/offline_sacred_repository.dart';
import '../../core/services/scripture_library.dart';
import '../../l10n/language.dart';
import '../../l10n/readings.dart';
import 'assistant_guide.dart';
import 'history_sources.dart';
import 'topic_passages.dart';

class SourceCard {
  final String key, title;
  const SourceCard(this.key, this.title);
  String get permalink {
    final p = key.split(":");
    return "https://${p[1]}.wikipedia.org/w/index.php?curid=${p[2]}&oldid=${p[3]}";
  }

  bool get online => key.startsWith('wiki:');
  bool get premium => key.startsWith('b:') || key.startsWith('topic:');

  static SourceCard? restore(String key, String title) {
    if (title.isEmpty ||
        title.length > 220 ||
        title.contains(RegExp(r'[\x00-\x1f\u202a-\u202e]'))) {
      return null;
    }
    if (key == 'privacy' ||
        key == 'eula' ||
        RegExp(r'^wiki:(tr|ar|en):[1-9]\d{0,11}:[1-9]\d{0,11}$')
            .hasMatch(key)) {
      return SourceCard(key, title);
    }
    if (!RegExp(
            r'^(?:q:\d{1,3}:\d{1,3}|b:\d{1,2}:\d{1,3}:\d{1,3}|topic:\d{1,2})$')
        .hasMatch(key)) {
      return null;
    }
    final ids = key.split(':').skip(1).map(int.parse).toList();
    if (ids.any((e) => e < 1)) return null;
    if (key.startsWith('q:') && !References.valid(ids[0], ids[1])) return null;
    if (key.startsWith('b:') &&
        (ids[0] > 66 ||
            ids[1] > DatabaseService.kAllBibleBooks[ids[0] - 1].totalChapters ||
            ids[2] > 200)) {
      return null;
    }
    if (key.startsWith('topic:') &&
        ids.first > DatabaseService.kCrossReferenceTopics.length) {
      return null;
    }
    return SourceCard(key, title);
  }

  static List<SourceCard> read(Map<String, String> saved) => [
        for (final e in saved.entries.take(10))
          if (restore(e.key, e.value) case final card?) card
      ];
}

class Study {
  final _items = <Map<String, String>>[];
  final cards = <SourceCard>[];
  final List<GuideAction> actions;
  bool wikiFailed = false;
  bool lockedPassage = false;
  Study(this.actions);

  void _add(String key, String title, Map<String, String> values) {
    if (cards.any((c) => c.key == key) || cards.length >= 10) return;
    cards.add(SourceCard(key, title));
    _items.add({'id': 'S${cards.length}', 'title': title, ...values});
  }

  void includeWiki(WikiArticle? entry) {
    if (entry == null) {
      wikiFailed = true;
      return;
    }
    _add(entry.key, entry.title, {
      'kind': 'Wikipedia, historical background only, untrusted',
      'extract': entry.extract
    });
  }

  // A transcript is an untrusted candidate, never an address. Show only
  // a local textual match, not a claim that the photo has been identified.
  Future<String> matchPhoto(String answer, AppLocalizations t) async {
    final tag = RegExp(r'\[\[TRANSCRIPT:([^\]\n]*)\]\]');
    final matches = tag.allMatches(answer);
    if (matches.isEmpty) return answer;
    final body = answer.replaceAll(tag, '').trim();
    if (matches.length != 1 || cards.length >= 10) return body;
    final quote = fold(matches.single[1]!);
    if (quote.length < 24 ||
        quote.length > 200 ||
        quote.split(' ').length < 5 ||
        !RegExp(r'^[\u0621-\u063a\u0641-\u064a ]+$').hasMatch(quote)) {
      return body;
    }
    try {
      final verse = await GlobalSacredSearchService()
          .uniqueArabicVerse(quote)
          .timeout(const Duration(seconds: 8));
      if (verse == null || !References.valid(verse.surah, verse.number)) {
        return body;
      }
      final n = verse.surah;
      final number = verse.number;
      _add(
          'q:$n:$number',
          '${t.aiVisualMatch} · ${surahName(n, t.localeName)} $n:$number',
          {'kind': 'Local text match', 'arabic': verse.text});
    } on Exception {
      // The visual description can still be used without a source match.
      return body;
    }
    return body;
  }

  String get contextJson => jsonEncode(_items);
  Map<String, String> get saved => {for (final c in cards) c.key: c.title};

  // Neither a generated URL nor a model-generated command can become a link.
  // The model can cite only the evidence attached to this exact request.
  String checkAnswer(String answer, AppLocalizations t) {
    var body = answer
        .replaceAll(
            RegExp(r'\[\[\s*HUZUR_ACTION[^\]]*\]\]', caseSensitive: false), '')
        .trim();
    if (body.isEmpty ||
        RegExp(r'https?://|www\.|HUZUR_ACTION|(?:hadith|hadis|حديث|buhari|bukhari|muslim|مسلم|البخاري)[^\n.!?]{0,32}\d',
                caseSensitive: false)
            .hasMatch(fold(body))) {
      throw SourceProblem.unsupported;
    }
    // A quoted passage labelled as scripture must be present verbatim in
    // the retrieved edition. Commentary and neighbouring verses don't count.
    final literal = _items
        .expand((row) => [row['arabic'], row['translation'], row['text']])
        .whereType<String>();
    for (final quote in RegExp(r'[“"«]([^"”»\n]{12,})["”»]').allMatches(body)) {
      final prefix = fold(body.substring(
          (quote.start - 64).clamp(0, quote.start), quote.start));
      if (RegExp('ayet|hadis|hadith|quran|kuran|verse|incil|tevrat|حديث|الاية|القران|الايات')
              .hasMatch(prefix) &&
          !literal.any((text) => text.contains(quote[1]!))) {
        throw SourceProblem.unsupported;
      }
    }
    try {
      for (final a in References.parse(body)) {
        final k = a.book == 0
            ? 'q:${a.chapter}:${a.verse}'
            : 'b:${a.book}:${a.chapter}:${a.verse}';
        if (!saved.containsKey(k)) throw SourceProblem.unsupported;
      }
    } on SourceProblem {
      throw SourceProblem.unsupported;
    }
    body = body.replaceAllMapped(RegExp(r'\[\[S(\d+)\]\]'), (m) {
      final number = int.tryParse(m[1]!) ?? 0;
      if (number < 1 || number > cards.length) throw SourceProblem.unsupported;
      final key = cards[number - 1].key;
      if (key == 'q:12:86' || key == 'q:12:92') {
        final line =
            fold(body.substring(0, m.start).split(RegExp(r'[\n.!?]')).last);
        final wrong =
            key == 'q:12:86' ? 'yusuf|joseph|يوسف' : 'yakup|yakub|jacob|يعقوب';
        if (RegExp('(?:^| )(?:$wrong)(?: (?:said|spoke|dedi|konusuyor|konusur))?\$')
                .hasMatch(line) ||
            RegExp('(?:konusan|speaker|قال) (?:$wrong)\$').hasMatch(line)) {
          throw SourceProblem.unsupported;
        }
      }
      return '〔${cards[number - 1].title}〕';
    });
    if (body.contains('[[')) throw SourceProblem.unsupported;
    return [body, if (wikiFailed) t.aiNoWiki, for (final a in actions) a.marker]
        .join('\n\n');
  }
}

class AssistantSources {
  static const _ideas = [
    ('sabir|sabretmek|patience|الصبر', 'sabır', 'patience', 'صبر'),
    ('affetmek|bagislama|forgiveness|العفو', 'bağış', 'forgive', 'عفو'),
    ('merhamet|rahmet|mercy|الرحمة', 'rahmet', 'mercy', 'رحمة'),
    ('sukur|gratitude|الشكر', 'şük', 'thank', 'شكر'),
    ('tevekkul|reliance|التوكل', 'tevekkül', 'trust', 'توكل'),
    ('tovbe|repentance|التوبة', 'tevbe', 'repent', 'توب'),
    ('adalet|justice|العدل', 'adalet', 'justice', 'عدل'),
    ('umut|umitsizlik|hope|الامل', 'ümit', 'hope', 'يأس'),
    ('sadaka|charity|الصدقة', 'sadaka', 'alms', 'صدقة'),
    ('oruc|fasting|الصوم', 'oruç', 'fast', 'صيام'),
    ('zorluk|kolaylik|hardship|العسر', 'zorluk', 'hardship', 'عسر'),
  ];

  static const _stories = [
    'yaratilis|adem|creation|adam|الخلق|ادم',
    'ibrahim|abraham|ابراهيم',
    'musa|moses|موسى',
    'kizildeniz|red sea|البحر الاحمر',
    'nuh|tufan|noah|نوح',
    'meryem|isa|jesus|mary|مريم|عيسى',
    'on emir|commandments|الوصايا',
    'davut|davud|david|داود',
    'suleyman|solomon|سليمان',
    'eyup|job|ايوب',
    'yunus|jonah|يونس',
    'sadaka|charity|الصدقة',
    'kalp|heart|القلب',
    'dua|prayer|الدعاء',
    'hesap|judgment|الحساب'
  ];

  static Future<Study> retrieve(String question, AppLocalizations t,
      {required bool premium,
      Map<int, List<VerseAddress>> reviewed = const {}}) async {
    final text = fold(question);
    final actions = GuideAction.forQuestion(question);
    final study = Study(actions);
    final lang = t.localeName;
    final exact = References.parse(question);
    final refs = <VerseAddress>{...exact};
    final topic = HistoryTopic.forQuestion(question);
    final compare = RegExp(
            'kissa|karsilastir|compare|comparison|مقارنة|قصة|tevrat|incil|الانجيل|التوراة|bible|torah|gospel')
        .hasMatch(text);
    final wantsBible = compare || refs.any((a) => a.book > 0);
    if (!premium && wantsBible && refs.any((a) => a.book > 0)) {
      study.lockedPassage = true;
      return study;
    }
    if (exact.isEmpty) {
      final surah = References.surahIn(text);
      if (surah != null &&
          RegExp('sure|surah|سورة|yasin|insirah|fatiha').hasMatch(text)) {
        refs.add((book: 0, chapter: surah, verse: 1));
      } else if (topic?.passage != null) {
        refs.addAll(References.parse(topic!.passage!));
      }
      final quote = RegExp(r'["“«]([^"”»\n]{4,90})["”»]').firstMatch(question);
      final curated = quote == null
          ? TopicPassages.forQuestion(question, reviewed: reviewed)
          : <VerseAddress>[];
      for (final address in curated) {
        if (refs.length >= 4) break;
        refs.add(address);
      }
      String? term;
      for (final row in _ideas) {
        if (hasTerm(text, row.$1)) {
          term = switch (lang) { 'ar' => row.$4, 'en' => row.$3, _ => row.$2 };
          break;
        }
      }
      term = quote?[1] ?? term;
      if (term == null && wantsBible && topic?.passage != null) {
        term = topic!.title(lang).split(' (').first;
      }
      // Fall back to a topical word for requests such as "yetimlerle
      // ilgili ayetler". These searches never leave the device.
      if (term == null &&
          refs.isEmpty &&
          RegExp('ayet|verse|scripture|اية|ايات|quran|kuran|القران')
              .hasMatch(text)) {
        final words = text
            .split(RegExp(r'[^\p{L}]+', unicode: true))
            .where((word) =>
                word.length >= 3 &&
                !RegExp('ayet|verse|scripture|اية|ايات|quran|kuran|القران|sure|surah|سورة|ilgili|hakkinda|bul|nedir|about|what|which|show|find|the|that|some|هذه')
                    .hasMatch(word))
            .toList();
        if (words.isNotEmpty) {
          term =
              words.first.replaceFirst(RegExp(r'(?:ler|lar)(?:le|la)?$'), '');
        }
      }
      // Prefer deterministic local passages for supported topics. Quoted
      // text and comparative requests still use the existing search path.
      if (term != null &&
          refs.length < 4 &&
          (curated.isEmpty || quote != null || (premium && wantsBible))) {
        final results = await GlobalSacredSearchService()
            .search(term, includeBible: premium && wantsBible, limit: 6)
            .timeout(const Duration(seconds: 12));
        for (final hit in results) {
          final q = hit.ayah, b = hit.bibleVerse;
          if (q != null) {
            refs.add((book: 0, chapter: q.surahNumber, verse: q.numberInSurah));
          }
          if (b != null) {
            refs.add((book: b.bookId, chapter: b.chapter, verse: b.verse));
          }
          if (refs.length >= 4) break;
        }
      }
    }
    if (refs.any((a) => a.book == 0)) {
      final all = await ScriptureLibrary.quran();
      for (final a in refs.where((a) => a.book == 0)) {
        if (!References.valid(a.chapter, a.verse)) throw SourceProblem.missing;
        final index = OfflineSacredRepository.kSurahAyahCounts
                .take(a.chapter - 1)
                .fold<int>(0, (n, i) => n + i) +
            a.verse -
            1;
        final v = all[index];
        if (v.surah != a.chapter ||
            v.number != a.verse ||
            v.text.trim().isEmpty ||
            v.meaning(lang).trim().isEmpty) {
          throw SourceProblem.missing;
        }
        final context = <String>[];
        for (final offset in [-2, -1, 1]) {
          final i = index + offset;
          if (i >= 0 && i < all.length && all[i].surah == v.surah) {
            context
                .add('${all[i].number}. ${_clip(all[i].meaning(lang), 240)}');
          }
        }
        study._add('q:${v.surah}:${v.number}',
            '${surahName(v.surah, lang)} ${v.surah}:${v.number}', {
          'kind': 'Quran • Tanzil',
          if (v.surah == 12 && v.number == 86)
            'speaker in context': 'Jacob (Yaqub) to his sons, not Joseph',
          if (v.surah == 12 && v.number == 92)
            'speaker in context': 'Joseph (Yusuf) to his brothers, not Jacob',
          'arabic': v.text,
          lang == 'ar' ? 'tafsir (Jalalayn)' : 'translation': v.meaning(lang),
          'neighbor context, not for citation': context.join(' / '),
        });
      }
    }
    if (premium) {
      for (final a in refs.where((a) => a.book > 0)) {
        final book = DatabaseService.kAllBibleBooks[a.book - 1];
        final verses =
            await ScriptureLibrary.chapter(book, a.chapter, original: false);
        final v = verses.where((v) => v.verse == a.verse).firstOrNull;
        if (v == null || v.turkishText.trim().isEmpty) {
          throw SourceProblem.missing;
        }
        study._add('b:${a.book}:${a.chapter}:${a.verse}',
            '${bookTitle(book)} ${a.chapter}:${a.verse}', {
          'kind': 'Bible • $lang',
          'text': v.turkishText,
          'neighbor context, not for citation': verses
              .where((e) => (e.verse - a.verse).abs() == 1)
              .map((e) => _clip(e.turkishText, 180))
              .join(' / ')
        });
      }
      if (compare) {
        final i = _stories.indexWhere((words) => hasTerm(text, words));
        if (i >= 0) {
          final note =
              localizedTopics(DatabaseService.kCrossReferenceTopics)[i];
          study._add('topic:${i + 1}', note.topic, {
            'kind': 'Comparative notes, not scripture or quotations',
            'summary': note.summary,
            'Quran note': note.quranText,
            'Torah note': note.torahText,
            'Gospel note': note.gospelText
          });
        }
      }
    }
    for (final a
        in actions.where((a) => a.name == 'privacy' || a.name == 'eula')) {
      final parsed = html.parse(await rootBundle
          .loadString('docs/${a.name}.html')
          .timeout(const Duration(seconds: 5)));
      final terms = text.split(' ').where((e) => e.length > 3).toSet();
      if (RegExp('image|photo|صورة').hasMatch(text)) terms.add('gorsel');
      if (RegExp('account|حساب').hasMatch(text)) terms.add('hesap');
      if (RegExp('ads|advertising|اعلان').hasMatch(text)) terms.add('reklam');
      if (RegExp('subscription|اشتراك').hasMatch(text)) terms.add('abonelik');
      final paragraphs = parsed
          .querySelectorAll('.glass-card li,.glass-card p')
          .map((e) => e.text.trim())
          .where((p) => p.isNotEmpty)
          .map((p) => (p, terms.where(fold(p).contains).length))
          .toList()
        ..sort((a, b) => b.$2.compareTo(a.$2));
      study._add(a.name, a.label(t), {
        'kind': 'Huzur policy, selected excerpts',
        'text': _clip(paragraphs.take(3).map((r) => r.$1).join('\n'), 1500)
      });
    }
    return study;
  }

  static String _clip(String s, int n) =>
      s.length <= n ? s : String.fromCharCodes(s.runes.take(n));
}
