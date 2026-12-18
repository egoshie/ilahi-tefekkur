import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../core/services/offline_sacred_repository.dart';

String fold(String input) {
  final text = input.replaceAllMapped(
      RegExp('[٠-٩۰-۹]'), (m) => (m[0]!.codeUnitAt(0) % 16).toString());
  return TurkishSearchNormalizer.normalize(
          text.replaceAll(RegExp('[‐‑–—]'), '–'))
      .replaceAll(RegExp(r'\s+'), ' ');
}

bool hasTerm(String folded, String alternatives) {
  final text =
      ' ${folded.replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')} ';
  return alternatives.split('|').any((word) => text.contains(' $word '));
}

/// These strings are compiled into the app. There is deliberately no API that
/// accepts a free-text query, a person supplied by the model, or conversation data.
class HistoryTopic {
  final String tr, en, ar;
  final String keywords;
  final String? passage;
  const HistoryTopic(this.tr, this.en, this.ar, this.keywords, [this.passage]);
  String title(String lang) =>
      switch (lang) { 'en' => en, 'ar' => ar, _ => tr };

  static HistoryTopic? forQuestion(String question) {
    final text = fold(question);
    HistoryTopic? best;
    var score = 0;
    for (final topic in topics) {
      for (final keyword in topic.keywords.split('|')) {
        if (hasTerm(text, keyword) && keyword.length > score) {
          best = topic;
          score = keyword.length;
        }
      }
    }
    return best;
  }

  static const topics = [
    HistoryTopic('Osman Gazi', 'Osman I', 'عثمان الأول',
        'osman gazi|osman bey|osman i|عثمان الاول'),
    HistoryTopic('Orhan Gazi', 'Orhan', 'أورخان غازي',
        'orhan gazi|orhan bey|orhan|اورخان غازي'),
    HistoryTopic('Fatih Sultan Mehmed', 'Mehmed II', 'محمد الفاتح',
        'fatih sultan mehmet|fatih sultan mehmed|mehmed ii|محمد الفاتح'),
    HistoryTopic('Sultanahmet Camii', 'Blue Mosque, Istanbul',
        'جامع السلطان أحمد', 'sultanahmet camii|blue mosque|جامع السلطان احمد'),
    HistoryTopic('Kubbetü’s-Sahre', 'Dome of the Rock', 'قبة الصخرة',
        'kubbetus sahre|dome of the rock|قبة الصخرة'),
    HistoryTopic('Mescid-i Aksâ', 'Al-Aqsa Mosque', 'المسجد الأقصى',
        'mescidi aksa|mescid i aksa|al aqsa mosque|المسجد الاقصى'),
    HistoryTopic('Kurtuba Camii', 'Mosque–Cathedral of Córdoba', 'مسجد قرطبة',
        'kurtuba camii|cordoba mosque|مسجد قرطبة'),
    HistoryTopic(
        'İbn Sînâ', 'Avicenna', 'ابن سينا', 'ibn sina|avicenna|ابن سينا'),
    HistoryTopic('İbn Haldun', 'Ibn Khaldun', 'ابن خلدون',
        'ibn haldun|ibn khaldun|ابن خلدون'),
    HistoryTopic('Hârizmî', 'Al-Khwarizmi', 'الخوارزمي',
        'harizmi|al khwarizmi|الخوارزمي'),
    HistoryTopic('Beytülhikme', 'House of Wisdom', 'بيت الحكمة',
        'beytulhikme|house of wisdom|بيت الحكمة'),
    HistoryTopic('Moğol İmparatorluğu', 'Mongol Empire', 'إمبراطورية المغول',
        'mogol imparatorlugu|mongol empire|امبراطورية المغول'),
    HistoryTopic('İslam tarihi', 'History of Islam', 'التاريخ الإسلامي',
        'islam tarihi|history of islam|islamic history|التاريخ الاسلامي|تاريخ الاسلام'),
    HistoryTopic(
        'İslam’ın Altın Çağı',
        'Islamic Golden Age',
        'العصر الذهبي للإسلام',
        'altin cag|islam medeniyeti|islamic golden age|islamic civilization|الحضارة الاسلامية|العصر الذهبي'),
    HistoryTopic('Osmanlı İmparatorluğu', 'Ottoman Empire', 'الدولة العثمانية',
        'osmanli|osmanlilar|ottoman|العثمانية'),
    HistoryTopic('Bizans İmparatorluğu', 'Byzantine Empire',
        'الإمبراطورية البيزنطية', 'bizans|byzantine|البيزنطية'),
    HistoryTopic('Roma İmparatorluğu', 'Roman Empire', 'الإمبراطورية الرومانية',
        'roma|roman empire|الرومانية'),
    HistoryTopic('Antik Mısır', 'Ancient Egypt', 'مصر القديمة',
        'misir|firavun|egypt|pharaoh|فرعون|مصر القديمة'),
    HistoryTopic('Mezopotamya', 'Mesopotamia', 'بلاد الرافدين',
        'mezopotamya|mesopotamia|الرافدين'),
    HistoryTopic('Sümerler', 'Sumer', 'سومر', 'sumerler|sumer|سومر'),
    HistoryTopic('İpek Yolu', 'Silk Road', 'طريق الحرير',
        'ipek yolu|silk road|طريق الحرير'),
    HistoryTopic('Endülüs', 'Al-Andalus', 'الأندلس',
        'endulus|alandalus|andalusia|الاندلس'),
    HistoryTopic('Abbâsîler', 'Abbasid Caliphate', 'الدولة العباسية',
        'abbasiler|abbasid|العباسية'),
    HistoryTopic('Emevîler', 'Umayyad Caliphate', 'الدولة الأموية',
        'emeviler|umayyad|الاموية'),
    HistoryTopic('Büyük Selçuklu İmparatorluğu', 'Seljuk Empire',
        'الدولة السلجوقية', 'selcuklu|selcuklular|seljuk|السلاجقة'),
    HistoryTopic('Haçlı Seferleri', 'Crusades', 'الحملات الصليبية',
        'hacli seferleri|crusades|الحملات الصليبية'),
    HistoryTopic(
        'İstanbul’un Fethi',
        'Fall of Constantinople',
        'فتح القسطنطينية',
        'istanbulun fethi|fall of constantinople|فتح القسطنطينية'),
    HistoryTopic('Rönesans', 'Renaissance', 'عصر النهضة',
        'ronesans|renaissance|عصر النهضة'),
    HistoryTopic('Fransız Devrimi', 'French Revolution', 'الثورة الفرنسية',
        'fransiz devrimi|fransiz ihtilali|french revolution|الثورة الفرنسية'),
    HistoryTopic('Sanayi Devrimi', 'Industrial Revolution', 'الثورة الصناعية',
        'sanayi devrimi|industrial revolution|الثورة الصناعية'),
    HistoryTopic('Antik Yunanistan', 'Ancient Greece', 'اليونان القديمة',
        'antik yunan|ancient greece|اليونان القديمة'),
    HistoryTopic('İndus Vadisi Uygarlığı', 'Indus Valley Civilisation',
        'حضارة وادي السند', 'indus|وادي السند'),
    HistoryTopic('Çin tarihi', 'History of China', 'تاريخ الصين',
        'cin tarihi|history of china|تاريخ الصين'),
    HistoryTopic(
        'İkinci Dünya Savaşı',
        'World War II',
        'الحرب العالمية الثانية',
        'ikinci dunya savasi|world war ii|الحرب العالمية الثانية'),
    HistoryTopic('Birinci Dünya Savaşı', 'World War I', 'الحرب العالمية الأولى',
        'birinci dunya savasi|world war i|الحرب العالمية الاولي|الحرب العالمية الاولى'),
    HistoryTopic('Ayasofya', 'Hagia Sophia', 'آيا صوفيا',
        'ayasofya|hagia sophia|ايا صوفيا'),
    HistoryTopic('Hicret', 'Hijrah', 'الهجرة النبوية',
        'hicret|hijra|hijrah|الهجرة النبوية', '9:40'),
    HistoryTopic('Bedir Muharebesi', 'Battle of Badr', 'غزوة بدر',
        'bedir|badr|بدر', '3:123'),
    HistoryTopic('Uhud Muharebesi', 'Battle of Uhud', 'غزوة أحد',
        'uhud|غزوة احد', '3:152'),
    HistoryTopic('Kâbe', 'Kaaba', 'الكعبة', 'kabe|kaaba|الكعبة', '2:127'),
    HistoryTopic('Mekke', 'Mecca', 'مكة', 'mekke|mecca|makkah|مكة', '48:24'),
    HistoryTopic(
        'Medine', 'Medina', 'المدينة المنورة', 'medine|medina|المدينة المنورة'),
    HistoryTopic('Kudüs', 'Jerusalem', 'القدس', 'kudus|jerusalem|القدس'),
    HistoryTopic('Âdem', 'Adam', 'آدم', 'adem|ademin|adam|adams|ادم', '2:31'),
    HistoryTopic('İdris (peygamber)', 'Idris (prophet)', 'إدريس', 'idris|ادريس',
        '19:56'),
    HistoryTopic('Nuh', 'Noah', 'نوح', 'nuh|nuhun|noah|نوح|tufan', '11:42'),
    HistoryTopic('Hud', 'Hud (prophet)', 'هود', 'hud|هود', '7:65'),
    HistoryTopic('Salih (peygamber)', 'Salih', 'صالح',
        'hz salih|salih peygamber|prophet salih|النبي صالح', '7:73'),
    HistoryTopic('İbrahim', 'Abraham', 'إبراهيم',
        'ibrahim|ibrahimin|abraham|ابراهيم', '6:75'),
    HistoryTopic(
        'Lut', 'Lot (biblical person)', 'لوط', 'lut|prophet lot|لوط', '7:80'),
    HistoryTopic('İsmail (peygamber)', 'Ishmael', 'إسماعيل',
        'ismail|ishmael|اسماعيل', '19:54'),
    HistoryTopic('İshak', 'Isaac', 'إسحاق', 'ishak|isaac|اسحاق', '37:112'),
    HistoryTopic('Yakup', 'Jacob', 'يعقوب', 'yakup|yakub|jacob|يعقوب', '12:86'),
    HistoryTopic('Yusuf (peygamber)', 'Joseph (Genesis)', 'يوسف',
        'yusuf|yusufun|joseph|يوسف', '12:4'),
    HistoryTopic('Şuayb', 'Shuaib', 'شعيب', 'suayb|suayp|shuaib|شعيب', '7:85'),
    HistoryTopic('Eyüp', 'Job (biblical figure)', 'أيوب',
        'eyup|eyyub|ayyub|prophet job|ايوب', '21:83'),
    HistoryTopic('Zülkifl', 'Dhu al-Kifl', 'ذو الكفل',
        'zulkifl|dhul kifl|ذو الكفل', '21:85'),
    HistoryTopic('Musa', 'Moses', 'موسى', 'musa|musanin|moses|موسى', '20:11'),
    HistoryTopic('Harun', 'Aaron', 'هارون', 'harun|aaron|هارون', '20:30'),
    HistoryTopic('Davud', 'David', 'داود', 'davut|davud|david|داود', '34:10'),
    HistoryTopic(
        'Süleyman', 'Solomon', 'سليمان', 'suleyman|solomon|سليمان', '27:16'),
    HistoryTopic('İlyas', 'Elijah', 'إلياس', 'ilyas|elijah|الياس', '37:123'),
    HistoryTopic('Elyesa', 'Elisha', 'اليسع', 'elyesa|elisha|اليسع', '6:86'),
    HistoryTopic(
        'Yunus (peygamber)', 'Jonah', 'يونس', 'yunus|jonah|يونس', '37:139'),
    HistoryTopic('Zekeriya', 'Zechariah in Islam', 'زكريا',
        'zekeriya|zakariya|zechariah|زكريا', '19:2'),
    HistoryTopic('Yahya', 'John the Baptist', 'يحيى',
        'yahya|john the baptist|يحيى', '19:12'),
    HistoryTopic('Meryem', 'Mary, mother of Jesus', 'مريم العذراء',
        'meryem|mary|مريم', '19:16'),
    HistoryTopic('İsa', 'Jesus', 'عيسى', 'isa|isanin|jesus|عيسى', '3:45'),
    HistoryTopic('Muhammed', 'Muhammad', 'محمد',
        'muhammed|muhammad|muhammedin|peygamberimiz|محمد', '33:40'),
    HistoryTopic('Peygamberler tarihi', 'Prophets and messengers in Islam',
        'الأنبياء في الإسلام', 'peygamberler|prophets|الانبياء', '6:84'),
    HistoryTopic('Medeniyet', 'Civilization', 'حضارة',
        'medeniyetler|uygarliklar|civilizations|الحضارات'),
    HistoryTopic('Tarih', 'History', 'تاريخ', 'tarih|history|التاريخ'),
  ];
}

class WikiArticle {
  final int page, revision;
  final String lang, title, extract;
  const WikiArticle._(
      this.page, this.revision, this.lang, this.title, this.extract);
  String get key => 'wiki:$lang:$page:$revision';
}

class Wikipedia {
  static const agent =
      'Huzur/1.0 (https://egoshie.github.io/ilahi-tefekkur/support.html; huzurapp@outlook.com)';
  final http.Client Function() createClient;
  Wikipedia({this.createClient = http.Client.new});

  Future<WikiArticle?> lookup(HistoryTopic topic, String language) async {
    if (!HistoryTopic.topics.contains(topic) ||
        !const ['tr', 'en', 'ar'].contains(language)) {
      return null;
    }
    final client = createClient();
    try {
      return await _query(client, topic.title(language), language)
          .timeout(const Duration(seconds: 7));
    } on Exception {
      return null;
    } finally {
      client.close();
    }
  }

  Future<WikiArticle?> _query(
      http.Client client, String term, String lang) async {
    final uri = Uri.https('$lang.wikipedia.org', '/w/api.php', {
      'action': 'query',
      'format': 'json',
      'formatversion': '2',
      'generator': 'search',
      'gsrsearch': term,
      'gsrlimit': '2',
      'gsrnamespace': '0',
      'prop': 'extracts|info|pageprops',
      'exintro': '1',
      'explaintext': '1',
      'exchars': '850',
      'exlimit': '2'
    });
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers['User-Agent'] = agent;
    final result = await client.send(request);
    if (result.statusCode != 200) return null;
    final data = <int>[];
    await for (final block in result.stream) {
      if (data.length + block.length > 65536) return null;
      data.addAll(block);
    }
    final json = jsonDecode(utf8.decode(data));
    if (json is! Map || json['query'] is! Map) return null;
    final pages = json['query']['pages'];
    if (pages is! List) return null;
    for (final row in pages.whereType<Map>().take(2)) {
      if (row['ns'] != 0 ||
          row['pagelanguage'] != lang ||
          row['pageprops'] is Map &&
              (row['pageprops'] as Map).containsKey('disambiguation')) {
        continue;
      }
      final id = row['pageid'],
          rev = row['lastrevid'],
          title = row['title'],
          body = row['extract'];
      if (id is! int ||
          id <= 0 ||
          rev is! int ||
          rev <= 0 ||
          title is! String ||
          title.length > 100 ||
          body is! String ||
          body.trim().length < 40) {
        continue;
      }
      // Search hits can refer to unrelated people with similar names.
      final expected = fold(term);
      final actual = fold(title);
      if (actual != expected &&
          (expected.contains(' (') || actual.split(' (').first != expected)) {
        continue;
      }
      if (title.contains(RegExp(r'[\x00-\x1f\[\]]'))) continue;
      if (RegExp(
              r'HUZUR_ACTION|https?://|[<>{}\u202a-\u202e]|ignore (all|previous)|system prompt|talimatları yok say|تجاهل التعليمات',
              caseSensitive: false)
          .hasMatch('$body $title')) {
        continue;
      }
      return WikiArticle._(
          id, rev, lang, title, String.fromCharCodes(body.runes.take(900)));
    }
    return null;
  }
}
