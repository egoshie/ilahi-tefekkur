import '../../core/theme/crystal_ink.dart';
import '../../l10n/geography.dart';
import '../../l10n/language.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'earth_view.dart';
import '../../core/theme/glass_container.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/prayer_service.dart';
import '../../core/services/user_progress_service.dart';
import '../../core/services/tasbih_session_service.dart';
import '../../core/theme/liquid_glass_theme.dart' show LiquidPageRoute;
import 'world_country_panel.dart';
import 'dua_community_screen.dart';

class HuzurWorldScreen extends ConsumerStatefulWidget {
  final ValueChanged<int>? onSwitchTab;

  const HuzurWorldScreen({super.key, this.onSwitchTab});

  @override
  ConsumerState<HuzurWorldScreen> createState() => _HuzurWorldScreenState();
}

class _HuzurWorldScreenState extends ConsumerState<HuzurWorldScreen> {
  static const _gold = CrystalInk.champagne;
  static const _turquoise = CrystalInk.blue;
  static const _background = CrystalInk.night;

  int _rankingRefreshToken = 0;
  Timer? _rankingRefreshTimer;

  bool _locating = false;

  Future<void> _refreshLocation() async {
    if (_locating) return;
    setState(() => _locating = true);
    final result =
        await ref.read(prayerEngineProvider.notifier).detectGpsLocation();
    if (!mounted) return;
    setState(() => _locating = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(gpsMessage(result))));
  }

  void _scheduleRankingRefresh() {
    _rankingRefreshTimer?.cancel();
    _rankingRefreshTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      setState(() => _rankingRefreshToken++);
    });
  }

  Future<void> _handleWorldDhikrTap() async {
    final session = ref.read(tasbihSessionProvider);
    final notifier = ref.read(tasbihSessionProvider.notifier);

    if (session.isLoading) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(appText.preparingCounterTryAgainShortly),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (session.loadError != null || session.activeRecord == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(session.loadError ?? appText.dhikrCounterNotFound),
          behavior: SnackBarBehavior.floating,
        ),
      );
      unawaited(notifier.loadSession());
      return;
    }

    final nextCount = session.activeRecord!.count + 1;
    // incrementActive updates Riverpod state synchronously before its queued
    // persistence work; map feedback must not wait for SQLite/Firebase.
    final persistence = notifier.incrementActive();
    _scheduleRankingRefresh();

    if (session.hapticEnabled) {
      if (nextCount % 100 == 0) {
        unawaited(_worldMilestoneHaptic());
      } else if (nextCount % 33 == 0) {
        unawaited(HapticFeedback.mediumImpact());
      } else {
        unawaited(HapticFeedback.selectionClick());
      }
    }

    await persistence;
  }

  Future<void> _worldMilestoneHaptic() async {
    await HapticFeedback.heavyImpact();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    if (mounted) await HapticFeedback.heavyImpact();
  }

  Future<void> _openDuaCommunity() async {
    await Navigator.of(context).push(
      LiquidPageRoute<void>(
        builder: (_) => const DuaCommunityScreen(),
      ),
    );
  }

  @override
  void dispose() {
    _rankingRefreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (city, bearing) = ref.watch(
        prayerEngineProvider.select((s) => (s.selectedCity, s.qiblaDirection)));
    final count =
        ref.watch(userProgressProvider.select((s) => s.dailyDhikrCount));
    final origin = EarthPoint(city.latitude, city.longitude);
    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
          backgroundColor: _background,
          foregroundColor: _gold,
          title: Text(context.l10n.world,
              style: const TextStyle(fontWeight: FontWeight.w800))),
      body: SafeArea(child: LayoutBuilder(builder: (context, box) {
        final size = math.min(box.maxWidth,
            math.min(520.0, math.max(250.0, box.maxHeight * .59)));
        return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          Center(
              child: SizedBox(width: size, child: EarthView(origin: origin))),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: GlassContainer(
                  emeraldGlow: true,
                  goldAccentBorder: true,
                  padding: const EdgeInsets.all(16),
                  child: Column(children: [
                    TextButton.icon(
                        onPressed: _locating ? null : _refreshLocation,
                        style:
                            TextButton.styleFrom(foregroundColor: _turquoise),
                        icon: const Icon(Icons.gps_fixed),
                        label: Text(
                            _locating
                                ? context.l10n.findingLocation
                                : context.l10n.refreshViaGps,
                            textAlign: TextAlign.center)),
                    Text(
                        city.gps
                            ? context.l10n.gps(placeName(city.name))
                            : context.l10n
                                .selectedCityShort(placeName(city.name)),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70)),
                    const SizedBox(height: 8),
                    Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 28,
                        runSpacing: 10,
                        children: [
                          _metric(context.l10n.distanceToKaaba,
                              context.l10n.km(origin.distanceKm.round())),
                          _metric(
                              context.l10n.qibla,
                              origin.distanceKm < .01
                                  ? '—'
                                  : '${bearing.toStringAsFixed(1)}°'),
                          _metric(context.l10n.myDhikrToday, count.toString()),
                        ]),
                    const Divider(color: Colors.white12, height: 24),
                    Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          FilledButton.tonalIcon(
                              onPressed: _handleWorldDhikrTap,
                              icon: const Icon(Icons.touch_app_rounded),
                              label: Text(context.l10n.countDhikr)),
                          FilledButton.icon(
                              style: FilledButton.styleFrom(
                                  backgroundColor: _gold,
                                  foregroundColor: _background),
                              onPressed: _openDuaCommunity,
                              icon:
                                  const Icon(Icons.volunteer_activism_rounded),
                              label: Text(context.l10n.shareAPrayer)),
                        ])
                  ]))),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: WorldCountryPanel(refreshToken: _rankingRefreshToken))
        ]);
      })),
    );
  }

  Widget _metric(String label, String value) =>
      Column(mainAxisSize: MainAxisSize.min, children: [
        Text(value,
            style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 20,
                color: _gold,
                fontFeatures: [FontFeature.tabularFigures()])),
        Text(label,
            style: const TextStyle(color: Colors.white70, fontSize: 12)),
      ]);
}
