import 'dart:convert';

import 'package:http/http.dart' as http;

/// The caller must obtain explicit confirmation of a PUBLIC search topic.
/// Never pass the user's full question, account data, image or chat history.
class WikipediaEvidence {
  final String title;
  final String extract;
  final String url;

  const WikipediaEvidence(this.title, this.extract, this.url);

  Map<String, String> toJson() => {
        'title': title,
        'extract': extract,
        'url': url,
        'license': 'CC BY-SA 4.0; see article for attribution and other terms',
      };
}

class AiWikipediaContext {
  static bool validTopic(String topic) {
    final value = topic.trim();
    return value.length >= 2 &&
        value.length <= 80 &&
        RegExp(r"^[\p{L}\p{M}\p{N} .’'-]+$", unicode: true)
            .hasMatch(value) &&
        !RegExp(r'\d{7,}').hasMatch(value);
  }

  static String host(String locale) =>
      '${const {'tr', 'en', 'ar'}.contains(locale) ? locale : 'en'}.wikipedia.org';

  static Uri requestUri(String topic, String locale) {
    if (!validTopic(topic)) throw ArgumentError('Invalid public search topic');
    return Uri.https(host(locale), '/w/api.php', {
      'action': 'query',
      'generator': 'search',
      'gsrsearch': topic.trim(),
      'gsrnamespace': '0',
      'gsrlimit': '3',
      'prop': 'extracts',
      'exintro': '1',
      'explaintext': '1',
      'exchars': '1200',
      'format': 'json',
      'formatversion': '2',
    });
  }

  static List<WikipediaEvidence> parse(String data, String locale) {
    final root = jsonDecode(data);
    if (root is! Map || root['query'] is! Map) return [];
    final pages = root['query']['pages'];
    if (pages is! List) return [];
    final result = <WikipediaEvidence>[];
    for (final page in pages.take(3)) {
      if (page is! Map) continue;
      final id = page['pageid'];
      final title = page['title'];
      final extract = page['extract'];
      if (id is! int || id <= 0 || title is! String ||
          extract is! String || extract.trim().isEmpty) {
        continue;
      }
      final bounded = String.fromCharCodes(extract.runes.take(1200));
      result.add(WikipediaEvidence(
        String.fromCharCodes(title.runes.take(160)),
        bounded,
        Uri.https(host(locale), '/w/index.php', {'curid': '$id'}).toString(),
      ));
    }
    return result;
  }

  static Future<List<WikipediaEvidence>> retrieve(
      String topic, String locale) async {
    final client = http.Client();
    try {
      final response = await client.get(requestUri(topic, locale), headers: {
        'Accept': 'application/json',
        'User-Agent': 'Huzur/100.0.1 (https://egoshie.github.io/ilahi-tefekkur/)',
      }).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200 || response.bodyBytes.length > 200000) {
        throw const FormatException('Wikipedia source unavailable');
      }
      return parse(utf8.decode(response.bodyBytes), locale);
    } finally {
      client.close();
    }
  }
}
