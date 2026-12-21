import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/v42_models.dart';
import '../../core/services/hifz_progress_service.dart';
import '../../core/services/pricing_and_premium_service.dart';
import '../../core/services/scripture_library.dart';
import '../../core/services/zikir_pro_analytics_service.dart';
import '../../core/theme/glass_container.dart';
import '../../l10n/language.dart';

/// Protect the open sheet as well as the button which launched it.
class RewardSession extends ConsumerStatefulWidget {
  final String owner;
  final bool requiresPremium;
  final VoidCallback onDisplayed;
  final Widget child;
  const RewardSession(
      {super.key,
      required this.owner,
      required this.requiresPremium,
      required this.onDisplayed,
      required this.child});
  @override
  ConsumerState<RewardSession> createState() => _RewardSessionState();
}

class _RewardSessionState extends ConsumerState<RewardSession> {
  bool _closed = false;

  bool _valid(PremiumState p) =>
      p.accountUid == widget.owner && (!widget.requiresPremium || p.isPremium);

  @override
  void initState() {
    super.initState();
    ref.listenManual(premiumServiceProvider, (_, p) {
      if (!_valid(p) && !_closed) {
        _closed = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final route = ModalRoute.of(context);
          if (route != null && route.isActive) {
            Navigator.of(context).removeRoute(route);
          }
        });
      }
    }, fireImmediately: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_closed && ModalRoute.of(context)?.isCurrent == true) {
        widget.onDisplayed();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(premiumServiceProvider);
    return _closed || !_valid(access) ? const SizedBox.shrink() : widget.child;
  }
}

const _gold = Color(0xffe7ca94);

class _Reading extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _Reading(this.title, this.children);
  @override
  Widget build(BuildContext context) => Material(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        color: const Color(0xff1a202e),
        child: SafeArea(
            child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 28),
          child: DefaultTextStyle(
              style: const TextStyle(
                  color: Colors.white, fontSize: 15, height: 1.5),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Expanded(
                          child: Text(title,
                              style: const TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                  color: _gold))),
                      const CloseButton(color: Colors.white),
                    ]),
                    const SizedBox(height: 12),
                    ...children,
                  ])),
        )),
      );
}

List<MushafVerse> reviewSelection(
    List<MushafVerse> all, HifzProgressState progress) {
  final byKey = {for (final v in all) '${v.surah}:${v.number}': v};
  final keys = <String>{
    ...progress.dueReviewKeys,
    ...progress.verseStatuses.keys
  };
  final selection = <MushafVerse>{
    for (final key in keys)
      if (byKey[key] != null) byKey[key]!
  };
  // Include a short practice set even for a new user with no tracked verses.
  selection.addAll(all.take(3));
  if (selection.length < 3) throw const FormatException();
  return selection.take(3).toList();
}

class RecallSession extends StatefulWidget {
  final List<MushafVerse> verses;
  const RecallSession({super.key, required this.verses});
  @override
  State<RecallSession> createState() => _RecallSessionState();
}

class _RecallSessionState extends State<RecallSession> {
  int index = 0;
  bool hint = false, revealed = false;
  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final verse = widget.verses[index];
    final count = widget.verses.length;
    return _Reading(t.rewardHifz, [
      LinearProgressIndicator(value: (index + 1) / count, color: _gold),
      const SizedBox(height: 14),
      Text(
          '${index + 1} / $count  ·  ${t.playerVerse(verse.title, verse.number)}'),
      const SizedBox(height: 12),
      Text(t.recallPrompt),
      if (revealed || hint)
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Text(
                revealed
                    ? verse.text
                    : verse.text.trim().split(RegExp(r'\s+')).first,
                textAlign: TextAlign.center,
                textDirection: TextDirection.rtl,
                style:
                    const TextStyle(fontSize: 26, color: _gold, height: 1.9))),
      if (revealed) Text(verse.meaning(t.localeName)),
      const SizedBox(height: 18),
      if (!revealed) ...[
        if (!hint)
          TextButton(
              onPressed: () => setState(() => hint = true),
              child: Text(t.recallHint)),
        FilledButton(
            onPressed: () => setState(() => revealed = true),
            child: Text(t.recallReveal)),
      ] else
        FilledButton(
            onPressed: () {
              if (index + 1 == count) {
                Navigator.pop(context, true);
                return;
              }
              setState(() {
                index++;
                hint = false;
                revealed = false;
              });
            },
            child: Text(index + 1 == count ? t.recallDone : t.recallNext))
    ]);
  }
}

class DhikrPreview extends StatelessWidget {
  final ZikirProAnalyticsState data;
  const DhikrPreview({super.key, required this.data});
  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final week = data.lastSevenDays;
    final max = week.fold<int>(1, (m, n) => n > m ? n : m);
    final today = DateTime.now().toUtc().add(const Duration(hours: 3));
    final dates = MaterialLocalizations.of(context);
    return _Reading(t.rewardDhikr, [
      Text('${t.lastDays}   ·   ${data.totalForDays(7)}',
          style: const TextStyle(color: _gold)),
      for (int i = 0; i < week.length; i++)
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(children: [
              Expanded(
                  flex: 3,
                  child: Text(
                      dates.formatShortDate(
                          today.subtract(Duration(days: 6 - i))),
                      style: const TextStyle(fontSize: 12))),
              Expanded(
                  flex: 4,
                  child: LinearProgressIndicator(
                      value: week[i] / max,
                      color: const Color(0xffb4c8e5),
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(8))),
              const SizedBox(width: 10),
              Flexible(
                  flex: 2,
                  child: FittedBox(
                      fit: BoxFit.scaleDown, child: Text('${week[i]}'))),
            ])),
      const Divider(height: 28),
      Text('${t.lastDaysShort}   ·   ${data.totalForDays(30)}',
          style: const TextStyle(color: _gold)),
      Text(t.historyIsSavedOnThisDevice,
          style: const TextStyle(fontSize: 12, color: Colors.white70)),
    ]);
  }
}

class ReflectionPreview extends StatelessWidget {
  final CrossReferenceTopic topic;
  const ReflectionPreview({super.key, required this.topic});
  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    return _Reading(topic.topic, [
      Text(topic.summary),
      for (final (label, excerpt) in [
        (t.quranShort(topic.quranKey), topic.quranText),
        (t.torah(topic.torahRef), topic.torahText),
        (t.gospel(topic.gospelRef), topic.gospelText),
      ]) ...[
        const SizedBox(height: 16),
        GlassContainer(
            padding: const EdgeInsets.all(15),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(label,
                      style: const TextStyle(
                          color: _gold, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text(excerpt),
                ])),
      ],
    ]);
  }
}
