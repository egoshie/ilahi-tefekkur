import '../../core/services/adaptive_release_scope.dart';
import 'package:cloud_functions/cloud_functions.dart';
import '../../core/services/app_startup_service.dart';

import 'assistant_guide.dart';

/// The shared index contains only approved public verse addresses.
/// Neither the user's question nor the selected topic is sent when reading.
class ReviewedSources {
  static const topicCount = 16;

  static Map<int, List<VerseAddress>> decode(Object? raw) {
    final result = <int, List<VerseAddress>>{};
    if (raw is! List || raw.length > topicCount) return result;
    for (final entry in raw) {
      if (entry is! Map) continue;
      final id = entry['topic'];
      final refs = entry['refs'];
      if (id is! int ||
          id < 0 ||
          id >= topicCount ||
          refs is! List ||
          refs.length > 4 ||
          result.containsKey(id)) {
        continue;
      }
      final addresses = <VerseAddress>{};
      for (final row in refs) {
        if (row is! Map || row['chapter'] is! int || row['verse'] is! int) {
          continue;
        }
        final chapter = row['chapter'] as int;
        final verse = row['verse'] as int;
        if (References.valid(chapter, verse)) {
          addresses.add((book: 0, chapter: chapter, verse: verse));
        }
      }
      result[id] = addresses.toList();
    }
    return result;
  }

  static Future<Map<String, dynamic>> _call(
      String uid, Map<String, Object> data) async {
    if (!AdaptiveReleaseScope.sharedCorrections) {
      throw StateError('Shared corrections not available in this build');
    }
    final epoch = AppStartupService.epoch;
    if (AppStartupService.currentUid != uid) {
      throw StateError('Account changed');
    }
    final response = await FirebaseFunctions.instanceFor(
            app: AppStartupService.app, region: 'europe-west3')
        .httpsCallable('adaptiveCorrections',
            options: HttpsCallableOptions(
                limitedUseAppCheckToken: true,
                timeout: const Duration(seconds: 5)))
        .call({...data, 'owner': uid}).timeout(const Duration(seconds: 6));
    if (epoch != AppStartupService.epoch ||
        AppStartupService.currentUid != uid ||
        response.data is! Map) {
      throw StateError('Account changed or invalid response');
    }
    return Map<String, dynamic>.from(response.data as Map);
  }

  static Future<bool> canReview(String uid) async {
    if (!AdaptiveReleaseScope.sharedCorrections) return false;
    try {
      final epoch = AppStartupService.epoch;
      final user = AppStartupService.auth.currentUser;
      if (user == null || user.uid != uid) return false;
      final token =
          await user.getIdTokenResult().timeout(const Duration(seconds: 5));
      return epoch == AppStartupService.epoch &&
          AppStartupService.currentUid == uid &&
          token.claims?['huzurSourceReviewer'] == true;
    } catch (_) {
      return false;
    }
  }

  static Future<Map<String, dynamic>> review(
      String uid, Map<String, Object> operation) async {
    if (!await canReview(uid)) throw StateError('Reviewer required');
    return _call(uid, operation);
  }

  static Future<Map<int, List<VerseAddress>>> read(String uid) async {
    try {
      return decode((await _call(uid, {'action': 'read'}))['topics']);
    } catch (_) {
      // Unavailable or undeployed catalog: retain bundled sources.
      return {};
    }
  }

  static Future<void> submit(
      String uid, int topic, int chapter, int verse) async {
    if (topic < 0 || topic >= topicCount || !References.valid(chapter, verse)) {
      throw ArgumentError('Invalid reference');
    }
    final response = await _call(uid, {
      'action': 'submit',
      'topic': topic,
      'chapter': chapter,
      'verse': verse,
      'consent': true,
    });
    if (response['submitted'] != true) {
      throw StateError('Submission unconfirmed');
    }
  }
}
