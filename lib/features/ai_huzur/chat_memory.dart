import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One durable record for the number of answers and a single, unspent reward.
/// Closing the screen/process while waiting for Firebase cannot spend it.
class GuestQuestions {
  static const limit = 3;
  static const key = 'huzur.ai.guest.used.v1';
  static const _record = 'huzur.ai.guest.v2';
  static bool _busy = false;
  static int? _reserved;

  static Future<({int used, bool earned})> read() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_record);
    if (saved == null) {
      return (used: (prefs.getInt(key) ?? 0).clamp(0, limit), earned: false);
    }
    final data = jsonDecode(saved) as Map<String, dynamic>;
    final count = (data['used'] as int).clamp(0, limit);
    return (used: count, earned: count < limit && data['earned'] == true);
  }

  static Future<int> used() async => (await read()).used;

  static Future<void> _write(int count, bool earned) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(
        _record, jsonEncode({'used': count, 'earned': earned}))) {
      await prefs.reload();
      throw StateError('Guest quota could not be saved');
    }
  }

  static Future<bool> reserve(Future<bool> Function() earn) async {
    if (_busy) return false;
    _busy = true;
    try {
      final state = await read();
      if (state.used >= limit) return false;
      if (!state.earned) {
        if (!await earn()) return false;
        await _write(state.used, true);
      }
      _reserved = state.used;
      return true;
    } finally {
      if (_reserved == null) _busy = false;
    }
  }

  static Future<void> complete() async {
    final count = _reserved;
    if (count == null) return;
    _reserved = null;
    try {
      await _write(count + 1, false);
    } finally {
      _busy = false;
    }
  }

  static Future<void> release() async {
    if (_reserved == null) return;
    _reserved = null;
    _busy = false;
  }
}

/// One completed Unity reward belongs to one signed-in account on this device.
/// The reservation is process-local; the earned credit survives a restart.
/// This is a client UX gate, not server-side ad verification.
class AccountQuestionRewards {
  static final _reserved = <String, Object>{};
  static const _limit = Duration(seconds: 8);
  static Future<SharedPreferences> _storage() =>
      SharedPreferences.getInstance().timeout(_limit);
  static String _key(String uid) =>
      'huzur.ai.reward.v1.${base64Url.encode(utf8.encode(uid))}';

  static Future<bool> earned(String uid) async {
    if (uid.isEmpty) return false;
    final prefs = await _storage();
    return prefs.getBool(_key(uid)) ?? false;
  }

  static Future<bool> reserve(String uid, Future<bool> Function() earn) async {
    if (uid.isEmpty || _reserved.containsKey(uid)) return false;
    final ticket = Object();
    _reserved[uid] = ticket;
    bool current() => identical(_reserved[uid], ticket);
    var accepted = false;
    try {
      if (!await earned(uid)) {
        if (!current() || !await earn() || !current()) return false;
        final prefs = await _storage();
        if (!current()) return false;
        if (!await prefs.setBool(_key(uid), true).timeout(_limit)) {
          await prefs.reload().timeout(_limit);
          throw StateError('Reward could not be saved');
        }
      }
      if (!current()) return false;
      accepted = true;
      return true;
    } finally {
      if (!accepted && current()) _reserved.remove(uid);
    }
  }

  static Future<void> complete(String uid) async {
    if (!_reserved.containsKey(uid) || !_consuming.add(uid)) {
      throw StateError('Reward is not reserved');
    }
    final ticket = _reserved[uid];
    try {
      final prefs = await _storage();
      if (!identical(_reserved[uid], ticket)) {
        throw StateError('Reward invalidated');
      }
      if (!await prefs.setBool(_key(uid), false).timeout(_limit)) {
        await prefs.reload().timeout(_limit);
        throw StateError('Reward could not be consumed');
      }
    } finally {
      _consuming.remove(uid);
      if (identical(_reserved[uid], ticket)) _reserved.remove(uid);
    }
  }

  static final _consuming = <String>{};

  static void release(String uid) {
    _reserved.remove(uid);
  }

  static Future<void> clearForAccount(String uid) async {
    release(uid);
    final prefs = await _storage();
    await prefs.remove(_key(uid));
  }
}

class ChatTurn {
  final String question, answer;
  const ChatTurn(this.question, this.answer);
  Map<String, String> toJson() => {'question': question, 'answer': answer};
}

class ChatThread {
  final String id;
  final DateTime updated;
  final List<ChatTurn> turns;
  ChatThread(this.id, this.updated, this.turns);
  String get title => turns.first.question;
  ChatThread append(ChatTurn turn) =>
      ChatThread(id, DateTime.now(), [...turns, turn]);
  factory ChatThread.start(ChatTurn turn) {
    final now = DateTime.now();
    return ChatThread(now.microsecondsSinceEpoch.toString(), now, [turn]);
  }
  factory ChatThread.fromJson(Map<String, dynamic> map) {
    final turns = [
      for (final row in map['turns'] as List)
        ChatTurn(row['question'] as String, row['answer'] as String)
    ];
    if (turns.isEmpty) throw const FormatException();
    return ChatThread(
        map['id'] as String, DateTime.parse(map['updated']), turns);
  }
  Map<String, dynamic> toJson() =>
      {'id': id, 'updated': updated.toIso8601String(), 'turns': turns};
}

/// Each conversation is a separate private file. Never persist image bytes,
/// temporary picker paths, incomplete streams or system instructions.
class ChatMemory {
  final String? uid;
  final Directory? root;
  ChatMemory(this.uid, {this.root});
  static Future<void> _writes = Future.value();
  static Future<void> _serial(Future<void> Function() action) {
    final next = _writes.then((_) => action());
    _writes = next.catchError((Object _) {});
    return next;
  }

  Future<Directory> get _folder async {
    final dir = root ?? await getApplicationSupportDirectory();
    final owner = uid == null
        ? 'guest'
        : 'account-${base64Url.encode(utf8.encode(uid!))}';
    return Directory('${dir.path}/huzur-chats/$owner');
  }

  Future<List<ChatThread>> read() async {
    await _writes;
    final dir = await _folder;
    final result = <ChatThread>[];
    if (!await dir.exists()) return result;
    await for (final file in dir.list(followLinks: false)) {
      if (file is! File || !file.path.endsWith('.json')) continue;
      try {
        final thread =
            ChatThread.fromJson(jsonDecode(await file.readAsString()));
        if (file.path.endsWith('/${thread.id}.json') &&
            RegExp(r'^\d+$').hasMatch(thread.id)) {
          result.add(thread);
        }
      } on FormatException {
        continue;
      } on FileSystemException {
        if (await file.exists()) rethrow;
        continue;
      } on TypeError {
        continue;
      }
    }
    result.sort((a, b) => b.updated.compareTo(a.updated));
    return result;
  }

  Future<void> save(ChatThread thread) => _serial(() async {
        if (!RegExp(r'^\d+$').hasMatch(thread.id)) {
          throw const FormatException();
        }
        final dir = await _folder;
        await dir.create(recursive: true);
        final dest = '${dir.path}/${thread.id}.json';
        final tmp = File('$dest.tmp');
        await tmp.writeAsString(jsonEncode(thread), flush: true);
        await tmp.rename(dest);
      });

  Future<void> clear() => _serial(() async {
        final dir = await _folder;
        if (await dir.exists()) await dir.delete(recursive: true);
      });

  static final _intro = RegExp(
      r"(\b(my name is|i am|i'm|call me|benim adım|ben|adım|bana|ismim|hatırla|remember)\b|اسمي|أنا |تذكر|نادني)",
      caseSensitive: false,
      unicode: true);

  // Never promote previous user messages to system instructions. Retrieve a
  // bounded selection of remembered introductions, related and recent turns.
  static String contextFor(
      List<ChatThread> threads, String? current, String query) {
    final keywords = query
        .toLowerCase()
        .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
        .where((k) => k.length > 2)
        .take(32)
        .toSet();
    final ranked = <({int score, int order, ChatTurn turn})>[];
    var order = 0;
    for (final thread in threads) {
      var i = 0;
      for (final turn in thread.turns.reversed) {
        final question = turn.question.toLowerCase();
        final score = (_intro.hasMatch(question) ? 80 : 0) +
            (thread.id == current ? (i < 6 ? 100 : 20) : 0) +
            keywords.where(question.contains).length * 5;
        ranked.add((score: score, order: order++, turn: turn));
        i++;
      }
    }
    ranked.sort((a, b) => a.score == b.score
        ? a.order.compareTo(b.order)
        : b.score.compareTo(a.score));
    final selected = <({int order, Map<String, String> row})>[];
    String clip(String s, int n) =>
        s.length <= n ? s : String.fromCharCodes(s.runes.take(n));
    var remaining = 32000;
    for (final r in ranked) {
      final row = {
        'question': clip(r.turn.question, 2000),
        'answer': clip(r.turn.answer, 1500)
      };
      final length = jsonEncode(row).length;
      if (remaining < length) continue;
      remaining -= length;
      selected.add((order: r.order, row: row));
      if (selected.length >= 60) break;
    }
    selected.sort((a, b) => b.order.compareTo(a.order));
    return jsonEncode(selected.map((e) => e.row).toList());
  }
}
