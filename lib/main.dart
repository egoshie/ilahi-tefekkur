import 'l10n/readings.dart';
import 'l10n/language.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/services/app_startup_service.dart';
import 'core/services/pricing_and_premium_service.dart';
import 'core/services/quran_rewarded_ad_service.dart';
import 'core/services/app_theme_service.dart';
import 'core/services/prayer_service.dart';
import 'core/services/quran_background_audio_service.dart';
import 'core/theme/glass_container.dart';
import 'core/theme/liquid_glass_theme.dart';
import 'features/dashboard/main_dashboard_screen.dart';
import 'features/hifz/hifz_academy_screen.dart';
import 'features/planner/daily_planner_screen.dart';
import 'features/qibla_and_extras/qibla_and_tools_screen.dart';
import 'features/sacred_texts/sacred_texts_screen.dart';
import 'features/sacred_texts/quran_audio_player_sheet.dart';
import 'features/tasbih/fluid_tasbih_screen.dart';

// HUZUR_17_3_STARTUP: draw the first frame before network/plugin setup.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
    ),
  );

  runApp(const ProviderScope(child: HuzurApp()));

  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(AppStartupService.initializeBackgroundServices());
  });
}

class HuzurApp extends ConsumerWidget {
  const HuzurApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(languageProvider);
    final period =
        ref.watch(prayerEngineProvider.select((p) => p.activePeriod));
    final mode = ref.watch(huzurThemeModeProvider);
    final darkPalette = LiquidGlassPalette.forPeriod(period);
    final coalPalette = LiquidGlassPalette.coalForPeriod(period);
    return MaterialApp(
      onGenerateTitle: (context) => context.l10n.appName,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      debugShowCheckedModeBanner: false,
      theme: LiquidGlassPalette.buildTheme(coalPalette),
      darkTheme: LiquidGlassPalette.buildTheme(darkPalette),
      themeMode: mode,
      home: Builder(
        builder: (context) {
          final platformDark =
              MediaQuery.platformBrightnessOf(context) == Brightness.dark;
          final useAmber = mode == ThemeMode.dark ||
              (mode == ThemeMode.system && platformDark);
          final palette = useAmber ? darkPalette : coalPalette;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: const SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness: Brightness.light,
              statusBarBrightness: Brightness.dark,
            ),
            child: LiquidRootShell(palette: palette),
          );
        },
      ),
    );
  }
}

class LiquidRootShell extends ConsumerStatefulWidget {
  final LiquidGlassPalette palette;
  const LiquidRootShell({super.key, required this.palette});

  @override
  ConsumerState<LiquidRootShell> createState() => _LiquidRootShellState();
}

class _LiquidRootShellState extends ConsumerState<LiquidRootShell> {
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    final free =
        premiumServiceProvider.select((p) => !p.isLoading && !p.isPremium &&
             !p.isEntitlementPending && !p.hasLastVerifiedPremium);
    ref.listenManual(free, (_, eligible) {
      if (eligible) {
        unawaited(QuranRewardedAdService.prepare(
            stillEligible: () => mounted && ref.read(free)));
      }
    }, fireImmediately: true);
  }

  void _selectTab(int index) {
    if (!mounted || index == _currentIndex) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final (ayah, playing) = ref.watch(quranAudioProvider.select(
      (state) => (state.activeAyah, state.isPlaying),
    ));
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final audioNotifier = ref.read(quranAudioProvider.notifier);

    final pages = <Widget>[
      MainDashboardScreen(
        onSwitchTab: _selectTab,
      ),
      const SacredTextsScreen(),
      const FluidTasbihScreen(),
      QiblaAndToolsScreen(onDhikr: () => _selectTab(2)),
      const HifzAcademyScreen(),
      const DailyPlannerScreen(),
    ];

    return Scaffold(
      extendBody: false,
      body: LiquidMeshBackground(
        palette: widget.palette,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              // Sayfa içerikleri alt barın üstünde biter; asla alt barın altına girip ezilmez!
              Expanded(
                child: LiquidTabStack(
                  index: _currentIndex,
                  children: [
                    for (var i = 0; i < pages.length; i++)
                      TickerMode(enabled: i == _currentIndex, child: pages[i]),
                  ],
                ),
              ),

              // Arka plan Kur'ân tilaveti aktifken görünen Dinamik Mini Oynatıcı
              if (ayah != null && !keyboardOpen)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
                  child: GlassContainer(
                    borderRadius: 22,
                    emeraldGlow: true,
                    goldAccentBorder: true,
                    enableBlur: true,
                    blurSigma: 18,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    onTap: () {
                      showQuranAudioPlayerSheet(context);
                    },
                    child: Row(
                      children: [
                        LiveSvgAudioVisualizer(
                          isPlaying: playing,
                          color: const Color(0xFFFFA21A),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                context.l10n.playerVerse(
                                    surahTitle(
                                        ayah.surahNumber, ayah.surahName),
                                    ayah.numberInSurah),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFFFE082),
                                ),
                              ),
                              Text(
                                context.l10n
                                    .misharyRashidAlAfasyBackgroundRecitation,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: Colors.white70,
                                ),
                              ),
                            ],
                          ),
                        ),
                        GestureDetector(
                          onTap: () => audioNotifier.skipToPrevious(),
                          child: const Padding(
                            padding: EdgeInsets.all(6),
                            child: BespokeVectorIcon(
                              type: BespokeIconType.skipPrev,
                              color: Colors.white70,
                              size: 16,
                            ),
                          ),
                        ),
                        GestureDetector(
                          onTap: () => audioNotifier.togglePlayPause(),
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFA21A)
                                  .withValues(alpha: 0.22),
                              shape: BoxShape.circle,
                            ),
                            child: BespokeVectorIcon(
                              type: playing
                                  ? BespokeIconType.pauseBars
                                  : BespokeIconType.playTriangle,
                              color: const Color(0xFFFFA21A),
                              size: 15,
                            ),
                          ),
                        ),
                        GestureDetector(
                          onTap: () => audioNotifier.skipToNext(),
                          child: const Padding(
                            padding: EdgeInsets.all(6),
                            child: BespokeVectorIcon(
                              type: BespokeIconType.skipNext,
                              color: Colors.white70,
                              size: 16,
                            ),
                          ),
                        ),
                        GestureDetector(
                          onTap: () => audioNotifier.stop(),
                          child: const Padding(
                            padding: EdgeInsets.all(6),
                            child: BespokeVectorIcon(
                              type: BespokeIconType.closeCross,
                              color: Color(0xFFFFE082),
                              size: 15,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              // Floating glass dock; content stays above it.
              if (!keyboardOpen)
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    child: GlassContainer(
                      borderRadius: 28,
                      enableBlur: true,
                      blurSigma: 20,
                      padding: const EdgeInsets.all(6),
                      child: Row(
                        children: [
                          Expanded(
                            child: _buildNavItem(0, context.l10n.appName,
                                BespokeIconType.crescentOrb),
                          ),
                          Expanded(
                            child: _buildNavItem(1, context.l10n.quranTab,
                                BespokeIconType.sacredScroll),
                          ),
                          Expanded(
                            child: _buildNavItem(4, context.l10n.hifz,
                                BespokeIconType.checkBadge),
                          ),
                          Expanded(
                            child: _buildNavItem(
                              5,
                              context.l10n.plan,
                              BespokeIconType.checkBadge,
                              materialIcon: Icons.event_note_outlined,
                            ),
                          ),
                          Expanded(
                            child: _buildNavItem(2, context.l10n.dhikr,
                                BespokeIconType.tasbihRipple),
                          ),
                          Expanded(
                            child: _buildNavItem(3, context.l10n.tools,
                                BespokeIconType.qiblaStar),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(int index, String label, BespokeIconType iconType,
      {IconData? materialIcon}) {
    final selected = _currentIndex == index;
    final color = selected ? widget.palette.crystalAccent : Colors.white70;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (selected) return;
        HapticFeedback.selectionClick();
        _selectTab(index);
      },
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        decoration: BoxDecoration(
          color: widget.palette.crystalAccent
              .withValues(alpha: selected ? 0.18 : 0),
          border: Border.all(
            color: widget.palette.specularHighlight
                .withValues(alpha: selected ? 0.24 : 0),
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (materialIcon != null)
              Icon(materialIcon, color: color, size: 20)
            else
              BespokeVectorIcon(type: iconType, color: color, size: 20),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
