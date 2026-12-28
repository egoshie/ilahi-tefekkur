import 'dart:convert';
import 'package:cloud_functions/cloud_functions.dart';
import '../../core/services/app_startup_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/services/adaptive_release_scope.dart';
import 'adaptive_memory.dart';

typedef SettingsCall = Future<Map<String, dynamic>> Function(
    String uid, Map<String, Object> data);

/// A per-device opt-in. Only four enumerated settings can cross the network.
/// A queued change keeps its original base revision even across restarts.
class AdaptiveCloud {
  static String key(String uid) => '${AdaptiveMemory.key(uid)}.sync';
  static final _generation = <String, int>{};
  static void cancel(String uid) {
    _generation[uid] = (_generation[uid] ?? 0) + 1;
  }

  static Future<Map<String, dynamic>> _call(
      String uid, Map<String, Object> data) async {
    if (!AdaptiveReleaseScope.cloudPreferences ||
        AppStartupService.auth.currentUser?.uid != uid) {
      throw StateError('Unavailable');
    }
    final result = await FirebaseFunctions.instanceFor(app: AppStartupService.app, region: 'europe-west3')
        .httpsCallable('adaptivePreferences',
            options: HttpsCallableOptions(
                limitedUseAppCheckToken: true,
                timeout: const Duration(seconds: 6)))
        .call({...data, 'owner': uid}).timeout(const Duration(seconds: 7));
    if (AppStartupService.auth.currentUser?.uid != uid) {
      throw StateError('Account changed');
    }
    return Map<String, dynamic>.from(result.data as Map);
  }

  static Future<void> unlink(String uid) async {
    cancel(uid);
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.remove(key(uid))) {
      throw StateError('Could not remove sync settings');
    }
  }

  static Future<AdaptiveMemory?> download(String uid) =>
      reconcile(uid, join: true);
  static Future<void> upload(String uid, AdaptiveMemory value) async {
    if (!value.enabled) throw StateError('Memory disabled');
    await reconcile(uid, join: true, edit: value);
  }

  static Future<void> erase(String uid, {bool explicit = false}) async {
    await reconcile(uid, join: explicit, eraseAll: true);
  }

  static Future<AdaptiveMemory> forRequest(String uid,
      {SettingsCall? transport}) async {
    try {
      return await reconcile(uid, transport: transport)
              .timeout(const Duration(seconds: 3)) ??
          const AdaptiveMemory();
    } catch (_) {
      return const AdaptiveMemory();
    }
  }

  static Future<AdaptiveMemory?> reconcile(String uid,
      {bool join = false,
      AdaptiveMemory? edit,
      bool eraseAll = false,
      SettingsCall? transport}) async {
    if (join && transport == null && !AdaptiveReleaseScope.cloudPreferences) {
      throw StateError('Not configured');
    }
    if (uid.isEmpty) throw StateError('Account required');
    cancel(uid);
    final generation = _generation[uid];
    void guard() {
      if (generation != _generation[uid]) throw StateError('Superseded');
    }

    final prefs = await SharedPreferences.getInstance();
    final record = prefs.getString(key(uid));
    final link = record == null ? null : jsonDecode(record) as Map;
    final call = transport ?? _call;
    guard();
    if (eraseAll || edit?.enabled == false) {
      eraseAll = true;
      await AdaptiveMemory.clear(uid);
    } else if (edit != null) {
      await edit.save(uid);
    }
    guard();
    if (!join && link == null) return AdaptiveMemory.read(uid);
    final local = await AdaptiveMemory.read(uid);
    guard();
    if (!local.enabled && !eraseAll && link?['pending'] != 'delete') {
      // Explicitly turning on sync can never opt a device into memory.
      if (join) throw StateError('Local memory consent required');
      return null;
    }
    if (link?['pending'] == 'delete' && edit != null && !eraseAll) {
      await AdaptiveMemory.clear(uid);
      throw StateError('Deletion is pending');
    }
    final pending = eraseAll
        ? 'delete'
        : edit != null
            ? 'save'
            : link?['pending'];
    final base = link?['revision'] as int?;
    Future<void> store(int? version, String? task) async {
      guard();
      if (!await prefs.setString(
          key(uid), jsonEncode({'revision': version, 'pending': task}))) {
        throw StateError('Sync not saved');
      }
    }

    if (pending != null) await store(base, pending as String);
    guard();
    var data = await call(uid, {'action': 'read'});
    guard();
    final head = data['revision'] as int;
    // Deletion wins over queued edits. On a newer head, discard stale
    // writes and present a conflict rather than silently overwriting it.
    final newConsent = join &&
        edit?.enabled == true &&
        link == null &&
        data['preferences'] == null;
    final conflict = pending == 'save' && (base ?? 0) != head && !newConsent;
    // A lost acknowledgement must not wipe a newer choice made elsewhere.
    if (pending == 'delete' &&
        !eraseAll &&
        head != base &&
        data['preferences'] != null) {
      throw StateError('Confirm deletion of the newer revision');
    }
    if (pending == 'delete' ||
        pending == 'save' && !conflict && local.enabled) {
      data = await call(uid, {
        'action': pending as String,
        'expectedRevision': head,
        if (pending == 'save')
          'preferences': {
            'detail': local.detail,
            'format': local.format,
            'answerLanguage': local.answerLanguage,
            'learning': local.learning
          }
      });
      guard();
      if (data['revision'] != head + 1) throw StateError('No acknowledgement');
    }
    final raw = data['preferences'];
    if (raw == null) {
      if (pending == null && link == null && head == 0) return null;
      await AdaptiveMemory.clear(uid);
      guard();
      await unlink(uid);
      if (conflict) throw StateError('Settings deleted elsewhere');
      return null;
    }
    if (pending == 'delete' || raw is! Map) {
      throw StateError('Unconfirmed change');
    }
    final next = AdaptiveMemory.fromJson(
        {...raw, 'enabled': true, 'previousChats': local.previousChats});
    await next.save(uid);
    await store(data['revision'] as int, null);
    if (conflict) throw StateError('Settings changed elsewhere');
    return next;
  }
}
