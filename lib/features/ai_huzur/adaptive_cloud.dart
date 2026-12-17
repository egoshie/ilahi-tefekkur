import '../../core/services/adaptive_release_scope.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'adaptive_memory.dart';

/// User-initiated synchronization of bounded presentation settings only.
/// No account ID, question, answer, or religious preference is sent.
class AdaptiveCloud {
  static Future<Map<String, dynamic>> _call(
      String uid, Map<String, Object> data) async {
    if (!AdaptiveReleaseScope.cloudPreferences) {
      throw StateError('Cloud preferences not available in this build');
    }
    if (FirebaseAuth.instance.currentUser?.uid != uid) {
      throw StateError('Account changed');
    }
    final result = await FirebaseFunctions.instanceFor(region: 'europe-west3')
        .httpsCallable('adaptivePreferences',
          options: HttpsCallableOptions(
            limitedUseAppCheckToken: true,
            timeout: const Duration(seconds: 12),
          ))
        .call(data).timeout(const Duration(seconds: 15));
    if (FirebaseAuth.instance.currentUser?.uid != uid || result.data is! Map) {
      throw StateError('Account changed or invalid response');
    }
    return Map<String, dynamic>.from(result.data as Map);
  }

  static Future<void> upload(String uid, AdaptiveMemory local) async {
    if (!local.enabled) throw StateError('Memory is disabled');
    final data = await _call(uid, {
      'action': 'save',
      'preferences': {
        'detail': local.detail, 'format': local.format,
        'answerLanguage': local.answerLanguage, 'learning': local.learning,
      },
    });
    if (data['preferences'] is! Map) throw StateError('Invalid response');
  }

  static Future<AdaptiveMemory?> download(String uid) async {
    final data = await _call(uid, {'action': 'read'});
    final value = data['preferences'];
    if (value == null) return null;
    if (value is! Map) throw StateError('Invalid preferences');
    return AdaptiveMemory.fromJson({...value, 'enabled': true});
  }

  static Future<void> erase(String uid) async {
    if ((await _call(uid, {'action': 'delete'}))['deleted'] != true) {
      throw StateError('Deletion unconfirmed');
    }
  }
}
