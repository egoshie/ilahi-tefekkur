import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/services/quran_background_audio_service.dart';
import '../../core/theme/glass_container.dart';
import '../../l10n/language.dart';
import '../../l10n/readings.dart';

const _gold = Color(0xFFe7ca94);
const _ink = Color(0xFF141927);
const _edge = Color(0x40e7ca94);

Future<void> showQuranAudioPlayerSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const QuranAudioPlayerSheet(),
  );
}

// Progress ticks belong to the timeline, never the tab host, reader or artwork.
final _controls = quranAudioProvider.select((s) => (
      track: s.track,
      full: s.fullSurah,
      playing: s.isPlaying,
      loading: s.isLoading,
      repeat: s.repeatMode,
      speed: s.playbackSpeed,
      sleep: s.sleepTimerMinutes,
      failed: s.failed,
      hasNext: s.currentIndex + 1 < s.playlist.length,
    ));

class QuranMiniPlayer extends ConsumerWidget {
  const QuranMiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(_controls);
    final item = view.track;
    if (item == null) return const SizedBox.shrink();
    final title = surahTitle(item.surahNumber, item.surahName);
    final t = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 3, 12, 5),
      child: GlassContainer(
        borderRadius: 28,
        lens: true,
        enableBlur: true,
        blurSigma: 10,
        goldAccentBorder: true,
        gradientColors: const [Color(0xbe334058), Color(0xc6141822)],
        padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 6, 5),
        onTap: () => showQuranAudioPlayerSheet(context),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Expanded(
                child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                    view.full
                        ? title
                        : t.playerVerse(title, item.numberInSurah),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: _gold,
                        fontSize: 13,
                        fontWeight: FontWeight.w700)),
                Text(
                    view.failed
                        ? t.retry
                        : view.loading
                            ? t.recitationLoading
                            : view.full
                                ? t.fullSurahAudio
                                : t.misharyRashidAlAfasy,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(color: Colors.white70, fontSize: 11)),
              ],
            )),
            const _Transport(compact: true),
          ]),
          const Padding(
              padding: EdgeInsetsDirectional.only(end: 8, top: 3),
              child: _Timeline(compact: true))
        ]),
      ),
    );
  }
}

class QuranAudioPlayerSheet extends ConsumerWidget {
  const QuranAudioPlayerSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.l10n;
    final view = ref.watch(_controls);
    final item = view.track;
    final audio = ref.read(quranAudioProvider.notifier);
    return ConstrainedBox(
        constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .91, maxWidth: 590),
        child: GlassContainer(
          borderRadius: 34,
          lens: true,
          enableBlur: true,
          blurSigma: 14,
          gradientColors: const [
            Color(0xc33e4d65),
            Color(0xce171d2a),
            Color(0xe00b0e16)
          ],
          child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                          color: Colors.white30,
                          borderRadius: BorderRadius.circular(4))),
                  Row(children: [
                    Expanded(
                        child: Text(t.huzurRecitationPlayer,
                            style: const TextStyle(
                                color: _gold,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1))),
                    IconButton(
                        onPressed: () => Navigator.maybePop(context),
                        tooltip: MaterialLocalizations.of(context)
                            .closeButtonTooltip,
                        icon: const Icon(Icons.keyboard_arrow_down_rounded,
                            color: Colors.white70)),
                  ]),
                  if (item != null) ...[
                    RepaintBoundary(
                        child: CustomPaint(
                            painter: const _Rosette(),
                            child: SizedBox.square(
                                dimension: 112,
                                child: Center(
                                    child: FittedBox(
                                        child: Text('${item.surahNumber}',
                                            textScaler: TextScaler.noScaling,
                                            style: const TextStyle(
                                                fontFamily: 'Lora',
                                                color: _gold,
                                                fontSize: 29))))))),
                    const SizedBox(height: 14),
                    Text(surahTitle(item.surahNumber, item.surahName),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 23,
                            fontWeight: FontWeight.w700)),
                    const SizedBox(height: 5),
                    Text(
                        view.full
                            ? t.misharyRashidAlAfasy
                            : t.verseMisharyRashidAlAfasy(
                                '${item.numberInSurah}'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 14, color: Colors.white70)),
                    const SizedBox(height: 10),
                    Text(view.full ? t.fullSurahAudio : t.singleVerseAudio,
                        style: const TextStyle(
                            color: _gold,
                            fontSize: 13,
                            fontWeight: FontWeight.w600)),
                    if (!view.full && item.arabicText.isNotEmpty)
                      Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(item.arabicText,
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              textDirection: TextDirection.rtl,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  color: Color(0xFFFFF1D4),
                                  fontFamily: 'Amiri',
                                  fontSize: 22,
                                  height: 1.65))),
                  ] else
                    Text(t.selectASurahToPlay,
                        style: const TextStyle(color: Colors.white70)),
                  if (view.failed || view.loading)
                    Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                            view.failed
                                ? t.recitationFailed
                                : t.recitationLoading,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: _gold))),
                  _Timeline(key: ObjectKey(item)),
                  const SizedBox(height: 14),
                  const _Transport(),
                  const SizedBox(height: 20),
                  Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                            onPressed:
                                item == null ? null : audio.cycleRepeatMode,
                            style: OutlinedButton.styleFrom(
                                foregroundColor: _gold,
                                side: const BorderSide(color: _edge),
                                backgroundColor:
                                    view.repeat == QuranRepeatMode.off
                                        ? null
                                        : const Color(0x22e7ca94)),
                            icon: const Icon(Icons.repeat_rounded, size: 18),
                            label: Text(switch (view.repeat) {
                              QuranRepeatMode.off => t.repeatOff,
                              QuranRepeatMode.surah => t.repeatSurah,
                              QuranRepeatMode.ayah => t.repeatVerse
                            })),
                        PopupMenuButton<double>(
                            tooltip: t.recitationRate,
                            initialValue: view.speed,
                            onSelected: audio.setPlaybackSpeed,
                            itemBuilder: (_) => [
                                  for (final speed in [0.75, 1.0, 1.25, 1.5])
                                    PopupMenuItem(
                                        value: speed, child: Text('$speed×'))
                                ],
                            child:
                                _Pill(Icons.speed_rounded, '${view.speed}×')),
                        PopupMenuButton<int>(
                            tooltip: t.sleepTimer,
                            onSelected: audio.setSleepTimer,
                            itemBuilder: (_) => [
                                  PopupMenuItem(
                                      value: 15, child: Text(t.minutes)),
                                  PopupMenuItem(
                                      value: 30, child: Text(t.minutesShort)),
                                  PopupMenuItem(
                                      value: 60, child: Text(t.minutesCaption)),
                                  if (view.sleep != null)
                                    PopupMenuItem(
                                        value: 0, child: Text(t.cancelTimer)),
                                ],
                            child: _Pill(
                                Icons.bedtime_outlined,
                                view.sleep == null
                                    ? t.sleepTimer
                                    : t.min('${view.sleep}'))),
                      ]),
                  if (item != null)
                    TextButton.icon(
                        onPressed: () {
                          audio.stop();
                          Navigator.maybePop(context);
                        },
                        icon: const Icon(Icons.stop_rounded),
                        label: Text(t.recitationStop),
                        style: TextButton.styleFrom(
                            foregroundColor: Colors.white70)),
                ]),
              )),
        ));
  }
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Pill(this.icon, this.text);
  @override
  Widget build(BuildContext context) => Container(
      constraints: const BoxConstraints(minHeight: 46),
      decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .05),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white12)),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          children: [
            Icon(icon, size: 18, color: Colors.white70),
            Text(text,
                style: const TextStyle(color: Colors.white, fontSize: 14)),
          ]));
}

class _Rosette extends CustomPainter {
  const _Rosette();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height / 2);
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .9
      ..color = _edge;
    for (final r in [36.0, 52.0, 55.0]) {
      canvas.drawCircle(Offset.zero, r, ink);
    }
    for (var i = 0; i < 16; i++) {
      canvas.drawPath(
          Path()
            ..moveTo(-14, -34)
            ..quadraticBezierTo(-2, -38, 0, -52)
            ..quadraticBezierTo(2, -38, 14, -34),
          ink);
      canvas.drawCircle(const Offset(0, -45), 1.3, Paint()..color = _gold);
      canvas.rotate(math.pi / 8);
    }
  }

  @override
  bool shouldRepaint(_Rosette oldDelegate) => false;
}

class _Transport extends ConsumerWidget {
  final bool compact;
  const _Transport({this.compact = false});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(_controls);
    final audio = ref.read(quranAudioProvider.notifier);
    final t = context.l10n;
    final active = view.track != null;
    final size = compact ? 38.0 : 54.0;
    Widget skip(bool forward) {
      final label = view.full
          ? forward
              ? t.seekAhead15
              : t.seekBack15
          : forward
              ? t.nextAyahAudio
              : t.previousAyahAudio;
      return IconButton(
          tooltip: label,
          color: Colors.white,
          disabledColor: Colors.white24,
          constraints: BoxConstraints.tightFor(width: size, height: size),
          padding: EdgeInsets.zero,
          onPressed: !active ||
                  view.failed ||
                  view.loading ||
                  (!view.full && forward && !view.hasNext)
              ? null
              : forward
                  ? audio.skipToNext
                  : audio.skipToPrevious,
          icon: view.full
              ? Stack(alignment: Alignment.center, children: [
                  Transform.flip(
                      flipX: forward,
                      child:
                          Icon(Icons.replay_rounded, size: compact ? 28 : 38)),
                  Positioned(
                      bottom: compact ? 5 : 6,
                      child: Text('15',
                          textScaler: TextScaler.noScaling,
                          style: TextStyle(
                              fontSize: compact ? 9 : 12,
                              fontWeight: FontWeight.bold))),
                ])
              : Icon(
                  forward
                      ? Icons.skip_next_rounded
                      : Icons.skip_previous_rounded,
                  size: compact ? 23 : 33));
    }

    return Directionality(
        textDirection: TextDirection.ltr,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          skip(false),
          Padding(
              padding: EdgeInsets.symmetric(horizontal: compact ? 1 : 10),
              child: IconButton.filled(
                  style: IconButton.styleFrom(
                      backgroundColor: _gold,
                      foregroundColor: _ink,
                      minimumSize: Size.square(compact ? 38 : 66),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                  tooltip: view.failed
                      ? t.retry
                      : view.playing
                          ? t.pause
                          : t.recitationPlay,
                  onPressed: active ? audio.togglePlayPause : null,
                  icon: Icon(
                      view.failed
                          ? Icons.refresh_rounded
                          : view.playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                      size: compact ? 22 : 36))),
          skip(true),
          if (compact)
            IconButton(
                tooltip: t.recitationStop,
                constraints: BoxConstraints.tightFor(width: size, height: size),
                padding: EdgeInsets.zero,
                onPressed: audio.stop,
                icon: const Icon(Icons.close_rounded,
                    color: Colors.white70, size: 18)),
        ]));
  }
}

class _Timeline extends ConsumerStatefulWidget {
  final bool compact;
  const _Timeline({super.key, this.compact = false});
  @override
  ConsumerState<_Timeline> createState() => _TimelineState();
}

class _TimelineState extends ConsumerState<_Timeline> {
  double? drag;
  String time(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final (position, duration, failed) = ref.watch(
        quranAudioProvider.select((s) => (s.position, s.duration, s.failed)));
    final t = context.l10n;
    final total = duration.inMilliseconds;
    final value = (drag ?? position.inMilliseconds.toDouble())
        .clamp(0.0, math.max(0, total).toDouble());
    final current = Duration(milliseconds: value.round());
    if (widget.compact) {
      return Directionality(
          textDirection: TextDirection.ltr,
          child: LinearProgressIndicator(
              value: total > 0 ? value / total : 0,
              minHeight: 2,
              color: _gold,
              backgroundColor: Colors.white12));
    }
    Widget stamp(String label, Duration d) =>
        Column(mainAxisSize: MainAxisSize.min, children: [
          Text(label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, color: Colors.white60)),
          Text(total == 0 ? '—' : time(d),
              textDirection: TextDirection.ltr,
              style: const TextStyle(
                  fontSize: 14,
                  color: Colors.white,
                  fontFeatures: [FontFeature.tabularFigures()])),
        ]);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Directionality(
          textDirection: TextDirection.ltr,
          child: Slider(
              min: 0,
              max: total > 0 ? total.toDouble() : 1,
              value: value,
              activeColor: _gold,
              inactiveColor: Colors.white24,
              onChanged:
                  total > 0 && !failed ? (v) => setState(() => drag = v) : null,
              onChangeEnd: (v) {
                setState(() => drag = null);
                ref
                    .read(quranAudioProvider.notifier)
                    .seekTo(Duration(milliseconds: v.round()));
              })),
      Wrap(
          spacing: 20,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            stamp(t.recitationElapsed, current),
            stamp(t.recitationTotal, duration),
            stamp(t.recitationRemaining, duration - current),
          ]),
    ]);
  }
}
