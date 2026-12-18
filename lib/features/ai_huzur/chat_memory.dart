import '../../core/services/reward_access.dart';
import 'adaptive_memory.dart';
import 'history_sources.dart';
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
  static final _pending = <String, RewardLease>{};
  static Future<bool> earned(String uid) =>
      RewardLedger.earned(uid, RewardFeature.question);
  static Future<bool> reserve(String uid, Future<bool> Function() earn) async {
    final lease = await RewardLedger.reserve(uid, RewardFeature.question, earn);
    if (lease == null || !lease.active) return false;
    _pending[uid] = lease;
    return true;
  }

  static Future<void> complete(String uid) async {
    final lease = _pending.remove(uid);
    if (lease == null) throw StateError('Reward is not reserved');
    await lease.complete();
  }

  static void release(String uid) => _pending.remove(uid)?.release();

  static Future<void> clearForAccount(String uid) {
    release(uid);
    return RewardLedger.clearForAccount(uid);
  }
}

class ChatTurn {
  final String question, answer;
  final Map<String, String> sources;
  final String? feedback;
  const ChatTurn(this.question, this.answer,
      {this.sources = const {}, this.feedback});
  ChatTurn withFeedback(String value) =>
      ChatTurn(question, answer, sources: sources, feedback: value);
  Map<String, dynamic> toJson() => {
        'question': question,
        'answer': answer,
        if (sources.isNotEmpty) 'sources': sources,
        if (feedback != null) 'feedback': feedback
      };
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
        ChatTurn(row['question'] as String, row['answer'] as String,
            feedback: const {'helpful', 'unhelpful', 'wrong'}
                    .contains(row['feedback'])
                ? row['feedback'] as String
                : null,
            sources: {
              if (row['sources'] is Map)
                for (final e in (row['sources'] as Map).entries.take(10))
                  if (e.key is String && e.value is String)
                    e.key as String: e.value as String
            })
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
        if (uid != null) await AdaptiveMemory.clear(uid!);
      });

  static const _commonWords = {
    'bir',
    'icin',
    'olan',
    'bana',
    'beni',
    'benim',
    'sana',
    'nasil',
    'nedir',
    'ne',
    'ile',
    'veya',
    've',
    'hakkinda',
    'ilgili',
    'lutfen',
    'anlat',
    'acikla',
    'eder',
    'ederim',
    'merhaba',
    'selam',
    'the',
    'and',
    'for',
    'what',
    'how',
    'about',
    'with',
    'please',
    'tell',
    'explain',
    'this',
    'that',
    'hello',
    'you',
    'your',
    'can',
    'كيف',
    'ماذا',
    'هذا',
    'هذه',
    'عن',
    'من',
    'الى',
    'مرحبا',
  };

  static Set<String> _keywords(String value) => fold(value)
      .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
      .where((word) => word.length > 2 && !_commonWords.contains(word))
      .take(32)
      .toSet();

  static final _nameRequest = RegExp(
      r'\b(?:adim ne|ismim ne|benim adim ne|my name|what is my name)\b|ما اسمي|اسمي ايه');
  static final _nameStatement =
      RegExp(r'\b(?:benim adim|adim|ismim|my name is)\b|اسمي');

  // Keep current conversation continuity. Other conversations, when explicitly
  // enabled by the caller, contribute only a small number of relevant turns.
  // Previous answers remain untrusted dialogue, never verified source data.
  static String contextFor(
      List<ChatThread> threads, String? current, String query) {
    final keywords = _keywords(query);
    final wantsName = _nameRequest.hasMatch(fold(query));
    final ranked = <({int score, int order, bool active, ChatTurn turn})>[];
    var order = 0;
    final sorted = [...threads]..sort((a, b) => b.updated.compareTo(a.updated));
    for (final thread in sorted) {
      var recent = 0;
      for (final turn in thread.turns.reversed) {
        if (turn.feedback == 'wrong' || turn.feedback == 'unhelpful') continue;
        final active = current != null && thread.id == current;
        final relevant = _keywords(turn.question).intersection(keywords).length;
        final nameMatch =
            wantsName && _nameStatement.hasMatch(fold(turn.question));
        if (!active && relevant == 0 && !nameMatch) continue;
        final score = (active ? 100 : 0) +
            (active && recent < 6 ? 20 : 0) +
            relevant.clamp(0, 6) * 5 +
            (nameMatch ? 15 : 0);
        ranked.add((score: score, order: order++, active: active, turn: turn));
        recent++;
      }
    }
    ranked.sort((a, b) => a.score == b.score
        ? a.order.compareTo(b.order)
        : b.score.compareTo(a.score));
    final selected = <({int order, bool active, Map<String, String> row})>[];
    String clip(String s, int n) => String.fromCharCodes(s.runes.take(n));
    // Include the enclosing JSON brackets and commas in the exact budget.
    var remaining = 11998;
    var activeCount = 0;
    var otherCount = 0;
    for (final r in ranked) {
      if (r.active ? activeCount >= 12 : otherCount >= 4) continue;
      final row = {
        'question': clip(r.turn.question, 2000),
        'answer': clip(
            r.turn.answer
                .replaceAll(RegExp(r'\[\[HUZUR_ACTION:[^\]]+\]\]'), ''),
            1500)
      };
      final length = jsonEncode(row).length + (selected.isEmpty ? 0 : 1);
      if (remaining < length) continue;
      remaining -= length;
      selected.add((order: r.order, active: r.active, row: row));
      if (r.active) {
        activeCount++;
      } else {
        otherCount++;
      }
    }
    // Cross-chat context first, current thread last; newest turns last.
    selected.sort((a, b) => a.active == b.active
        ? b.order.compareTo(a.order)
        : (a.active ? 1 : -1));
    return jsonEncode(selected.map((e) => e.row).toList());
  }
}
