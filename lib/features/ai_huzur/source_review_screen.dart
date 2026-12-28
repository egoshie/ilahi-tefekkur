import 'dart:async';

import '../../core/services/app_startup_service.dart';
import 'package:flutter/material.dart';

import '../../core/services/scripture_library.dart';
import '../../l10n/language.dart';
import 'assistant_guide.dart';
import 'reviewed_sources.dart';

/// Reviewer-only UI. Server-side role and revision checks remain authoritative.
class SourceReviewScreen extends StatefulWidget {
  final String uid;
  const SourceReviewScreen({super.key, required this.uid});

  @override
  State<SourceReviewScreen> createState() => _SourceReviewScreenState();
}

class _SourceReviewScreenState extends State<SourceReviewScreen> {
  static const _topics = {
    'tr': [
      'Sabır',
      'Şükür',
      'Merhamet',
      'Affetmek',
      'Tevekkül',
      'Tövbe',
      'Adalet',
      'Umut',
      'Sadaka',
      'Oruç',
      'Zorluk',
      'Yetimler',
      'Anne ve baba',
      'Kardeşlik',
      'Emanet',
      'İsraf'
    ],
    'en': [
      'Patience',
      'Gratitude',
      'Mercy',
      'Forgiveness',
      'Reliance',
      'Repentance',
      'Justice',
      'Hope',
      'Charity',
      'Fasting',
      'Hardship',
      'Orphans',
      'Parents',
      'Brotherhood',
      'Trustworthiness',
      'Wastefulness'
    ],
    'ar': [
      'الصبر',
      'الشكر',
      'الرحمة',
      'العفو',
      'التوكل',
      'التوبة',
      'العدل',
      'الأمل',
      'الصدقة',
      'الصيام',
      'العسر',
      'اليتامى',
      'الوالدان',
      'الأخوة',
      'الأمانة',
      'الإسراف'
    ],
  };
  bool _busy = true, _failed = false;
  List<Map<String, dynamic>> _pending = [];
  Map<int, int> _heads = {};

  bool get _valid =>
      mounted && AppStartupService.auth.currentUser?.uid == widget.uid;

  String _topic(int id, String lang) => (_topics[lang] ?? _topics['en']!)[id];

  static List<Map<String, dynamic>> _rows(Object? value) => value is List
      ? value
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList()
      : [];

  static String _address(Map<String, dynamic> row) =>
      [row['chapter'], row['verse']].join(':');

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final pending =
          await ReviewedSources.review(widget.uid, {'action': 'pending'});
      final catalog =
          await ReviewedSources.review(widget.uid, {'action': 'read'});
      if (!_valid) return;
      final heads = <int, int>{};
      for (final row in _rows(catalog['topics'])) {
        final id = row['topic'];
        final revision = row['revision'];
        if (id is int &&
            id >= 0 &&
            id < 16 &&
            revision is int &&
            revision > 0) {
          heads[id] = revision;
        }
      }
      final proposals = _rows(pending['proposals']).where((row) {
        final id = row['id'], topic = row['topic'];
        final chapter = row['chapter'], verse = row['verse'];
        return id is String &&
            id.length == 20 &&
            topic is int &&
            topic >= 0 &&
            topic < 16 &&
            chapter is int &&
            verse is int &&
            References.valid(chapter, verse);
      }).toList();
      setState(() {
        _heads = heads;
        _pending = proposals;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _failed = true;
          _pending = [];
          _heads = {};
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _inspect(Map<String, dynamic> row) async {
    if (!_valid || _busy) return;
    final t = context.l10n;
    final topic = row['topic'] as int;
    final chapter = row['chapter'] as int;
    final verse = row['verse'] as int;
    final revision = _heads[topic] ?? 0;
    setState(() => _busy = true);
    try {
      final all = await ScriptureLibrary.quran();
      if (!mounted || !_valid) return;
      final related = all
          .where((v) => v.surah == chapter && (v.number - verse).abs() <= 2)
          .toList();
      if (!related.any((v) => v.number == verse)) {
        throw StateError('Missing verse');
      }
      final choice = await showDialog<String>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: Text(
              [_topic(topic, t.localeName), '$chapter:$verse'].join(' · ')),
          content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(t.adaptiveReviewEvidence),
                const SizedBox(height: 12),
                for (final v in related) ...[
                  Text([v.surah, v.number].join(':'),
                      style: TextStyle(
                          fontWeight: v.number == verse
                              ? FontWeight.bold
                              : FontWeight.normal)),
                  Text(v.text, textDirection: TextDirection.rtl),
                  Text(v.meaning(t.localeName)),
                  const Divider(),
                ],
                Text(t.adaptiveReviewConfirm),
              ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialog), child: Text(t.cancel)),
            TextButton(
                onPressed: () => Navigator.pop(dialog, 'reject'),
                child: Text(t.adaptiveReviewReject)),
            FilledButton(
                onPressed: () => Navigator.pop(dialog, 'approve'),
                child: Text(t.adaptiveReviewApprove)),
          ],
        ),
      );
      if (!_valid || choice == null) return;
      await ReviewedSources.review(widget.uid, {
        'action': choice,
        'id': row['id'] as String,
        if (choice == 'approve') 'verified': true,
        if (choice == 'approve') 'expectedRevision': revision,
      });
      if (_valid) await _refresh();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _history(int topic) async {
    if (!_valid || _busy) return;
    final t = context.l10n;
    final current = _heads[topic] ?? 0;
    if (current == 0) return;
    setState(() => _busy = true);
    try {
      final data = await ReviewedSources.review(
          widget.uid, {'action': 'history', 'topic': topic});
      if (!mounted || !_valid) return;
      final rows = _rows(data['revisions']);
      final target = await showDialog<int>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: Text(t.adaptiveReviewHistory),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(t.adaptiveReviewRollback),
            for (final row in rows)
              if (row['revision'] is int && (row['revision'] as int) < current)
                ListTile(
                    title: Text(['#', row['revision']].join()),
                    subtitle: Text(_rows(row['refs']).map(_address).join(', ')),
                    onTap: () => Navigator.pop(dialog, row['revision'] as int)),
            ListTile(
                title: Text(t.adaptiveReviewOriginal),
                onTap: () => Navigator.pop(dialog, 0)),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialog), child: Text(t.cancel)),
          ],
        ),
      );
      if (!mounted || !_valid || target == null) return;
      final confirm = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(t.adaptiveReviewRollback),
          content: Text([_topic(topic, t.localeName), '#$target'].join(' · ')),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialog), child: Text(t.cancel)),
            FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: Text(t.adaptiveReviewRollback)),
          ],
        ),
      );
      if (!_valid || confirm != true) return;
      await ReviewedSources.review(widget.uid, {
        'action': 'rollback',
        'topic': topic,
        'expectedRevision': current,
        'target': target
      });
      if (_valid) await _refresh();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    return Scaffold(
      backgroundColor: const Color(0xff11131a),
      appBar: AppBar(title: Text(t.adaptiveReviewTitle), actions: [
        IconButton(
            onPressed: _busy ? null : _refresh,
            tooltip: t.retry,
            icon: const Icon(Icons.refresh)),
      ]),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [
        if (_busy) const LinearProgressIndicator(),
        if (_failed) Text(t.adaptiveReviewUnavailable),
        if (!_failed && !_busy && _pending.isEmpty) Text(t.adaptiveReviewEmpty),
        for (final row in _pending)
          ListTile(
            title: Text(_topic(row['topic'] as int, t.localeName)),
            subtitle: Text(_address(row)),
            trailing: const Icon(Icons.chevron_right),
            onTap: _busy || _failed ? null : () => _inspect(row),
          ),
        if (_heads.isNotEmpty) ...[
          const Divider(),
          Text(t.adaptiveReviewHistory,
              style: Theme.of(context).textTheme.titleMedium),
          for (final e in _heads.entries)
            ListTile(
                title: Text(_topic(e.key, t.localeName)),
                subtitle: Text(['#', e.value].join()),
                onTap: _busy || _failed ? null : () => _history(e.key)),
        ],
      ])),
    );
  }
}
