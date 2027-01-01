import 'features/campaigns/ios_campaign.dart';
import 'features/world/dua_community_screen.dart';
import 'core/services/community_link.dart';
import 'l10n/language.dart';
import 'dart:io' show Platform;
import 'core/services/scripture_library.dart';
import 'features/sacred_texts/mushaf_reader.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/services/app_startup_service.dart';
import 'core/services/pricing_and_premium_service.dart';
import 'core/services/quran_rewarded_ad_service.dart';
import 'core/services/app_theme_service.dart';
import 'core/services/prayer_service.dart';
import 'core/theme/glass_container.dart';
import 'core/theme/glass_accessibility.dart';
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
      builder: (_, child) => GlassAccessibility(child: child!),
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
            child: Platform.isIOS
                ? CampaignHost(child: LiquidRootShell(palette: palette))
                : LiquidRootShell(palette: palette),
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
  static const _verse=MethodChannel('com.ilahi.tefekkur/verse');
  int _tap=0;
  String? _openEvent;
  void _communityTap() {
    final id=CommunityLink.pending.value;
    if(id==null || !mounted) return;
    CommunityLink.pending.value=null;
    if(_openEvent==id) return;
    _openEvent=id;
    unawaited(_openNotification(id));
  }
  Future<void> _openNotification(String id) async {
    try {
      await AppStartupService.ensureFirebaseReady();
      if(!mounted || _openEvent!=id) return;
      final owner=AppStartupService.currentUid;
      if(owner==null){
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(context.l10n.iosNoSession)));
        return;
      }
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder:(_)=>DuaCommunityScreen(notificationId:id,recipient:owner)));
    } catch(_) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(context.l10n.connectionFailedTryAgain)));
    } finally {
      if(_openEvent==id) _openEvent=null;
    }
  }
  Future<void> _takeVerse() async {
    if(!mounted)return;
    try{
      final address=await _verse.invokeMethod<String>('take').timeout(const Duration(seconds:3));
      if(!mounted||address==null)return;
      final tap=++_tap;
      final all=await ScriptureLibrary.quran().timeout(const Duration(seconds:12));
      final verse=all.where((v)=>'${v.surah}:${v.number}'==address).firstOrNull;
      if(!mounted||tap!=_tap||verse==null)return;
      await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>MushafReader(surah:verse.surah,verse:verse.number)));
    }on MissingPluginException {return;}catch(_){
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(context.l10n.connectionFailedTryAgain)));
    }
  }
  @override
  void dispose(){
    if(Platform.isIOS) CommunityLink.pending.removeListener(_communityTap);
    if(Platform.isAndroid) _verse.setMethodCallHandler(null);
    super.dispose();
  }


  @override
  void initState() {
    super.initState();
    if(Platform.isIOS){
      ref.listenManual(languageProvider,(_,v)=>CommunityLink.language.value=v.languageCode,fireImmediately:true);
      CommunityLink.pending.addListener(_communityTap);
      WidgetsBinding.instance.addPostFrameCallback((_)=>_communityTap());
    }
    if(Platform.isAndroid){
      _verse.setMethodCallHandler((c)async{if(c.method=='verseChanged')unawaited(_takeVerse());});
      WidgetsBinding.instance.addPostFrameCallback((_)=>unawaited(_takeVerse()));
    }
    // Do not initialize Unity on launch. Invalidate even an A → B → A
    // transition that happens entirely while the native overlay is up.
    ref.listenManual(premiumServiceProvider.select((p) => p.accountUid),
        (_, __) => QuranRewardedAdService.invalidateSession());
  }

  void _selectTab(int index) {
    if (!mounted || index == _currentIndex) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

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

    return LiquidMeshBackground(
      palette: widget.palette,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBody: !keyboardOpen && _currentIndex == 0,
        body: SafeArea(
            bottom: false,
            child: LiquidTabStack(
              index: _currentIndex,
              children: [
                for (var i = 0; i < pages.length; i++)
                  TickerMode(enabled: i == _currentIndex, child: pages[i]),
              ],
            )),
        bottomNavigationBar: keyboardOpen
            ? null
            : Column(mainAxisSize: MainAxisSize.min, children: [
                const QuranMiniPlayer(),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    child: GlassContainer(
                      borderRadius: 54,
                      enableBlur: true,
                      nativeDock: true,
                      blurSigma: 8,
                      gradientColors: const [
                        Color(0x8d415270),
                        Color(0x99131823),
                        Color(0x9c121824)
                      ],
                      padding: const EdgeInsets.all(7),
                      child: Stack(children: [
                        Positioned.fill(
                            child: IgnorePointer(
                                child: AnimatedAlign(
                                    alignment: AlignmentDirectional(
                                        -1 +
                                            2 *
                                                const [0, 1, 4, 5, 2, 3]
                                                    .indexOf(_currentIndex) /
                                                5,
                                        0),
                                    duration:
                                        MediaQuery.disableAnimationsOf(context)
                                            ? Duration.zero
                                            : const Duration(milliseconds: 370),
                                    curve: const Cubic(.19, .84, .22, 1),
                                    child: const FractionallySizedBox(
                                        widthFactor: 1 / 6,
                                        heightFactor: 1,
                                        child: GlassContainer(
                                            key: ValueKey('tab-lens'),
                                            borderRadius: 40,
                                            lens: true,
                                            goldAccentBorder: true,
                                            gradientColors: [
                                              Color(0x9dba9866),
                                              Color(0x585a4a39),
                                              Color(0x938b7653)
                                            ],
                                            child: SizedBox.expand()))))),
                        Row(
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
                        )
                      ]),
                    ),
                  ),
                ),
              ]),
      ),
    );
  }

  Widget _buildNavItem(int index, String label, BespokeIconType iconType,
      {IconData? materialIcon}) {
    final selected = _currentIndex == index;
    final color = selected ? const Color(0xffffe8b9) : const Color(0xffd5ddeb);

    return Semantics(
        selected: selected,
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (selected) return;
            HapticFeedback.selectionClick();
            _selectTab(index);
          },
          child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 7),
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
                          fontWeight:
                              selected ? FontWeight.bold : FontWeight.w500,
                          color: color,
                        ),
                      ),
                    ),
                  ],
                ),
              )),
        ));
  }
}
