import 'package:flutter/foundation.dart';

/// Notification taps carry an opaque event key, never a route, UID or message.
/// The server resolves it only for the intended signed-in recipient.
class CommunityLink {
  static const types = {'dua_amen', 'dua_comment', 'dua_reply'};
  static final _uuid = RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$');
  static final pending = ValueNotifier<String?>(null);
  static final language = ValueNotifier<String>('tr');

  static String? event(Map<String, dynamic> data) {
    final value = data['event_id'];
    return types.contains(data['type']) &&
            value is String &&
            _uuid.hasMatch(value)
        ? value
        : null;
  }

  static void remote(Map<String, dynamic> data) {
    final id = event(data);
    if (id != null) pending.value = id;
  }

  static void local(String? payload) {
    const prefix = 'community:';
    if (payload == null || !payload.startsWith(prefix)) return;
    final id = payload.substring(prefix.length);
    if (_uuid.hasMatch(id)) pending.value = id;
  }
}
