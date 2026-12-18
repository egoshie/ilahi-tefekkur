import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Explicit, bounded preferences only. Never infer a religious or sensitive
/// profile from a user's messages. No chat text is stored in this record.
class AdaptiveMemory {
  final bool enabled;
  final bool previousChats;
  final String detail;
  final String format;
  final String answerLanguage;
  final String learning;
  const AdaptiveMemory({
    this.enabled = false,
    this.previousChats = false,
    this.detail = 'balanced',
    this.format = 'paragraphs',
    this.answerLanguage = 'app',
    this.learning = 'balanced',
  });

  static String key(String uid) =>
      'huzur.adaptive.v1.${base64Url.encode(utf8.encode(uid))}';

  factory AdaptiveMemory.fromJson(Object? value) {
    if (value is! Map || value['enabled'] != true) {
      return const AdaptiveMemory();
    }
    return AdaptiveMemory(
      enabled: true,
      previousChats: value['previousChats'] == true,
      detail: const {'brief', 'balanced', 'detailed'}.contains(value['detail'])
          ? value['detail'] as String
          : 'balanced',
      format: const {'paragraphs', 'steps'}.contains(value['format'])
          ? value['format'] as String
          : 'paragraphs',
      answerLanguage:
          const {'app', 'tr', 'en', 'ar'}.contains(value['answerLanguage'])
              ? value['answerLanguage'] as String
              : 'app',
      learning:
          const {'balanced', 'examples', 'concepts'}.contains(value['learning'])
              ? value['learning'] as String
              : 'balanced',
    );
  }

  Map<String, Object> toJson() => {
        'enabled': enabled,
        'previousChats': enabled && previousChats,
        'detail': enabled ? detail : 'balanced',
        'format': enabled ? format : 'paragraphs',
        'answerLanguage': enabled ? answerLanguage : 'app',
        'learning': enabled ? learning : 'balanced',
      };

  String get context => enabled
      ? jsonEncode({
          'answerLength': detail,
          'presentation': format,
          if (answerLanguage != 'app') 'answerLanguage': answerLanguage,
          if (learning != 'balanced') 'learning': learning,
        })
      : '';

  static Future<AdaptiveMemory> read(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key(uid));
    if (raw == null) return const AdaptiveMemory();
    try {
      return AdaptiveMemory.fromJson(jsonDecode(raw));
    } on FormatException {
      return const AdaptiveMemory();
    }
  }

  Future<void> save(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(key(uid), jsonEncode(toJson()))) {
      throw StateError('Preferences not saved');
    }
  }

  static Future<void> clear(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.remove(key(uid))) {
      throw StateError('Preferences not removed');
    }
  }
}
