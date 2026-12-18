import '../../core/services/reward_access.dart';
import '../rewards/ad_information.dart';
import 'mushaf_reader.dart';
import 'quran_audio_player_sheet.dart';
import 'bible_reader.dart';
import '../../l10n/readings.dart';
import '../../l10n/language.dart';
import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/v42_models.dart';
import '../../core/services/database_seeder.dart';
import '../../core/services/global_sacred_search_service.dart';
import '../../core/services/notification_service.dart';
import '../../core/services/offline_sacred_repository.dart';
import '../../core/services/pricing_and_premium_service.dart';
import '../../core/services/quran_background_audio_service.dart';
import '../../core/services/quran_rewarded_ad_service.dart';
import '../../core/services/user_progress_service.dart';
import '../../core/theme/glass_container.dart';
import '../../core/theme/liquid_glass_theme.dart';
import '../../core/theme/story_share_sheet.dart';
import '../paywall/liquid_glass_paywall.dart';
import '../profile/profile_screen.dart';
import 'global_sacred_search_view.dart';

enum _AdChoice { enable, disable }

class SacredTextsScreen extends ConsumerStatefulWidget {
  const SacredTextsScreen(
      {super.key,
      this.initialTab = 'quran',
      this.listenSurah,
      this.listenFirstVerse,
      this.listenLastVerse,
      this.listenerUid,
      this.passage});
  final String initialTab;
  final int? listenSurah;
  final int? listenFirstVerse, listenLastVerse;
  final String? listenerUid;
  final BibleVerseItem? passage;

  @override
  ConsumerState<SacredTextsScreen> createState() => _SacredTextsScreenState();
}

class _SacredTextsScreenState extends ConsumerState<SacredTextsScreen> {
  String _selectedTab = 'quran';
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  List<SurahMeta> _surahs = [];
  SurahMeta? _selectedSurah;
  List<LiveAyahItem> _ayahs = [];
  bool _loadingQuran = false;
  bool _rewardAdLoading = false;

  BibleVerseItem? _passage;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab;
    _passage = widget.passage;
    final number = widget.listenSurah;
    if (number != null && number >= 1 && number <= 114) {
      _selectedSurah =
          OfflineSacredRepository.getAllSurahMetadata()[number - 1];
    }
    ref.listenManual(languageProvider, (_, next) {
      if (!mounted) return;
      _quranRequest++;
      unawaited(_loadInitialCatalogs());
    });
    _loadInitialCatalogs(playOnce: number);
  }

  int _catalogRequest = 0;
  int _quranRequest = 0;
  bool _quranLoadFailed = false;

  Future<void> _loadInitialCatalogs({int? playOnce}) async {
    final generation = ++_catalogRequest;
    setState(() {
      _loadingQuran = true;
      _quranLoadFailed = false;
    });
    try {
      final surahs = await ref
          .read(databaseServiceProvider)
          .fetchAllSurahs()
          .timeout(const Duration(seconds: 20));
      if (!mounted || generation != _catalogRequest) return;
      if (surahs.isEmpty) throw StateError(appText.emptySurahCatalog);
      _surahs = surahs;
      _selectedSurah = surahs.firstWhere(
          (s) => s.number == _selectedSurah?.number,
          orElse: () => surahs.first);
      await _loadSurahAyahs(_selectedSurah!.number,
          remember: widget.initialTab == 'quran' && playOnce == null);
      // One user tap in chat, never on restore, tab changes or locale reloads.
      if (!mounted ||
          playOnce == null ||
          generation != _catalogRequest ||
          _selectedTab != 'quran' ||
          _selectedSurah?.number != playOnce ||
          _ayahs.isEmpty ||
          _ayahs.first.surahNumber != playOnce ||
          widget.listenerUid == null ||
          ref.read(premiumServiceProvider).accountUid != widget.listenerUid ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final audio = ref.read(quranAudioProvider.notifier);
      final first = widget.listenFirstVerse;
      final last = widget.listenLastVerse;
      bool started;
      if (first != null || last != null) {
        if (first == null ||
            last == null ||
            first < 1 ||
            last < first ||
            last > _ayahs.length) {
          return;
        }
        final selected = _ayahs
            .where((a) => a.numberInSurah >= first && a.numberInSurah <= last)
            .toList();
        if (selected.length != last - first + 1 ||
            selected.indexed
                .any((entry) => entry.$2.numberInSurah != first + entry.$1)) {
          return;
        }
        started = selected.length == _ayahs.length
            ? await _startSurahWithPremiumGate(audio)
            : await audio.startSurahPlaylist(selected,
                startIndex: 0,
                advanceVerseRange: true,
                requestReward: _requestSurahReward);
      } else {
        started = await _startSurahWithPremiumGate(audio);
      }
      if (mounted && started && ModalRoute.of(context)?.isCurrent == true) {
        await showQuranAudioPlayerSheet(context);
      }
    } catch (_) {
      if (!mounted || generation != _catalogRequest) return;
      setState(() {
        _loadingQuran = false;
        _quranLoadFailed = true;
      });
    }
  }

  Future<void> _loadSurahAyahs(int surahNum, {bool remember = true}) async {
    final request = ++_quranRequest;
    setState(() {
      _loadingQuran = true;
      _quranLoadFailed = false;
      _ayahs = [];
    });
    try {
      final ayahs = await ref
          .read(databaseServiceProvider)
          .fetchSurahAyahs(surahNum)
          .timeout(const Duration(seconds: 20));
      if (!mounted || request != _quranRequest) return;
      setState(() {
        _ayahs = ayahs;
        _loadingQuran = false;
        _quranLoadFailed = ayahs.isEmpty;
      });
    } catch (_) {
      if (!mounted || request != _quranRequest) return;
      setState(() {
        _loadingQuran = false;
        _quranLoadFailed = true;
      });
      return;
    }
    final meta = _selectedSurah;
    if (meta == null ||
        meta.number != surahNum ||
        _ayahs.isEmpty ||
        !remember) {
      return;
    }
    try {
      await ref.read(userProgressProvider.notifier).saveLastRead(
            LastReadPosition(
              tradition: 'quran',
              bookOrSurahId: surahNum,
              title: meta.nameTurkish,
              chapterOrAyah: 1,
            ),
          );
    } catch (_) {
      // Reading stays available if local bookmark storage fails.
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<SurahMeta> get _matchingSurahs {
    if (_searchQuery.trim().isEmpty) return const [];
    return _surahs.where((s) {
      final combined = '${s.number} ${s.nameTurkish}';
      return TurkishSearchNormalizer.matches(combined, _searchQuery);
    }).toList();
  }

  List<LiveAyahItem> get _filteredAyahs {
    if (_searchQuery.trim().isEmpty) return _ayahs;
    return _ayahs.where((a) {
      final combined =
          '${a.surahName} ${a.numberInSurah} ${a.turkishText} ${a.arabicText}';
      return TurkishSearchNormalizer.matches(combined, _searchQuery);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final premium = ref.watch(premiumServiceProvider);
    final isLockedTab = (_selectedTab == 'torah' ||
            _selectedTab == 'gospel' ||
            _selectedTab == 'cross_ref') &&
        !premium.isPremium;

    final textHeight = MediaQuery.textScalerOf(context).scale(14);
    final compact = MediaQuery.viewInsetsOf(context).bottom > 0 ||
        MediaQuery.sizeOf(context).height < 500 ||
        textHeight > 19;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!compact) ...[
            Text(
              context.l10n.scriptureLibrary,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              context.l10n.quranTorahGospelComparativeStories,
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
            const SizedBox(height: 10),
          ],
          GlassContainer(
            borderRadius: 16,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            child: Row(
              children: [
                const BespokeVectorIcon(
                  type: BespokeIconType.searchLens,
                  color: Color(0xFFFFA21A),
                  size: 18,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    style: const TextStyle(fontSize: 13.5),
                    textInputAction: TextInputAction.search,
                    onTapOutside: (_) =>
                        FocusManager.instance.primaryFocus?.unfocus(),
                    decoration: InputDecoration(
                      hintText: context.l10n.searchBySurahNameNumberOr,
                      hintStyle: const TextStyle(
                          color: Colors.white54, fontSize: 12.5),
                      border: InputBorder.none,
                    ),
                    onChanged: (val) => setState(() => _searchQuery = val),
                    onSubmitted: (_) {
                      setState(() => _selectedTab = 'global_search');
                      FocusManager.instance.primaryFocus?.unfocus();
                    },
                  ),
                ),
                if (_searchQuery.isNotEmpty)
                  GestureDetector(
                    onTap: () {
                      _searchController.clear();
                      setState(() => _searchQuery = '');
                    },
                    child: Text(
                      context.l10n.clearLabel,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFFFE082),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Kesilmeyen Yatay Sekme Barı
          SizedBox(
            height: 22 + textHeight * 1.4,
            child: ListView(
              scrollDirection: Axis.horizontal,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.only(right: 16),
              children: [
                _buildTraditionTab("quran", context.l10n.holyQuranShort, false),
                const SizedBox(width: 8),
                _buildTraditionTab(
                    "torah", context.l10n.torahBooks, !premium.isPremium),
                const SizedBox(width: 8),
                _buildTraditionTab(
                    "gospel", context.l10n.gospelBooks, !premium.isPremium),
                const SizedBox(width: 8),
                _buildTraditionTab(
                    "cross_ref", context.l10n.compare, !premium.isPremium),
                const SizedBox(width: 8),
                _buildTraditionTab("saved", context.l10n.myFavorites, false),
              ],
            ),
          ),
          const SizedBox(height: 10),

          Expanded(
            child: Stack(
              children: [
                if (!isLockedTab)
                  _buildActiveTabView(includeBible: premium.isPremium),
                if (isLockedTab) _buildBlurredPremiumLockOverlay(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveTabView({required bool includeBible}) {
    switch (_selectedTab) {
      case 'global_search':
        return GlobalSacredSearchView(
          key: ValueKey((includeBible, context.l10n.localeName)),
          query: _searchQuery,
          includeBible: includeBible,
          onOpen: _openGlobalSearchResult,
        );
      case 'quran':
        return _buildQuranLiveReader();
      case 'saved':
        return _buildSavedVersesView();
      case 'torah':
      case 'gospel':
        return BibleReader(
            key: ValueKey((_selectedTab, context.l10n.localeName)),
            testament: _selectedTab,
            query: _searchQuery,
            target: _passage);
      case 'cross_ref':
        return _buildCrossReferenceView();
      default:
        return _buildQuranLiveReader();
    }
  }

  void _openGlobalSearchResult(GlobalSacredSearchResult result) {
    FocusManager.instance.primaryFocus?.unfocus();

    if (result.surahNumber != null) {
      final matches =
          _surahs.where((item) => item.number == result.surahNumber).toList();
      if (matches.isEmpty) return;

      setState(() {
        _selectedTab = 'quran';
        _selectedSurah = matches.first;
        _searchQuery = '';
        _searchController.clear();
      });
      _loadSurahAyahs(matches.first.number);
      if (result.ayah != null) {
        _mushaf(matches.first.number, result.ayah!.numberInSurah);
      }
      return;
    }

    final verse = result.bibleVerse;
    if (verse == null || !ref.read(premiumServiceProvider).isPremium) return;
    setState(() {
      _passage = verse;
      _selectedTab = DatabaseService.kAllBibleBooks[verse.bookId - 1].testament;
      _searchQuery = '';
      _searchController.clear();
    });
  }

  void _mushaf(int surah, [int verse = 1]) {
    Navigator.push(
        context,
        LiquidPageRoute<void>(
            builder: (_) => MushafReader(surah: surah, verse: verse)));
  }

  Widget _buildTraditionTab(String id, String title, bool showLock) {
    final selected = _selectedTab == id;
    return GestureDetector(
      onTap: () {
        if (id == _selectedTab) return;
        setState(() {
          _passage = null;
          _selectedTab = id;
          _searchController.clear();
          _searchQuery = '';
        });
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFFFFA21A).withValues(alpha: 0.22)
              : Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? const Color(0xFFFFA21A) : Colors.white24,
            width: 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: selected ? const Color(0xFFFFA21A) : Colors.white,
              ),
            ),
            if (showLock) ...[
              const SizedBox(width: 6),
              const BespokeVectorIcon(
                type: BespokeIconType.lockShield,
                color: Color(0xFFFFE082),
                size: 13,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<bool> _startSurahWithPremiumGate(
    QuranBackgroundAudioNotifier audioNotifier, {
    int? startIndex,
  }) async {
    return audioNotifier.startSurahPlaylist(
      _ayahs,
      startIndex: startIndex,
      requestReward: _requestSurahReward,
    );
  }

  Future<bool> _requestSurahReward() async {
    if (!mounted || _rewardAdLoading || _preferencesOpen) return false;
    final owner = ref.read(premiumServiceProvider).accountUid;
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF211B14),
        scrollable: true,
        title: Text(appText.keepListeningForFree,
            style: const TextStyle(color: Color(0xFFFFE082))),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const AdInformationButton(),
          Text(appText.watchOneRewardedAdToThe,
              style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 14),
          GlassContainer(
              emeraldGlow: true,
              borderRadius: 18,
              padding: const EdgeInsets.all(14),
              child: Text(
                  owner == null
                      ? appText.guestListeningNote
                      : appText.memberListeningNote,
                  style:
                      const TextStyle(height: 1.5, color: Color(0xffffebc1))))
        ]),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(appText.cancel),
          ),
          if (owner == null)
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, 'account'),
                child: Text(appText.continueWithApple)),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'premium'),
            child: Text(appText.premiumName),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, 'ad'),
            child: Text(appText.watchAd),
          ),
        ],
      ),
    );
    if (!mounted) return false;
    if (action == 'account') {
      await Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const ProfileScreen()));
      return false;
    }
    if (action == 'premium') {
      await LiquidGlassPaywallSheet.show(context);
      return false;
    }
    final access = ref.read(premiumServiceProvider);
    if (action != 'ad' || owner != access.accountUid || access.isPremium) {
      return false;
    }
    setState(() => _rewardAdLoading = true);
    RewardedAdOutcome outcome;
    try {
      outcome = await ref.read(requestVideoProvider)(stillEligible: () {
        if (!mounted) return false;
        final current = ref.read(premiumServiceProvider);
        return ModalRoute.of(context)?.isCurrent == true &&
            current.accountUid == owner &&
            !current.isPremium;
      });
    } catch (_) {
      outcome = const RewardedAdOutcome(RewardedAdResult.unavailable);
    } finally {
      if (mounted) setState(() => _rewardAdLoading = false);
    }
    if (!mounted) return false;
    final result = outcome.result;
    if (result == RewardedAdResult.earned) return true;
    final message = switch (result) {
      RewardedAdResult.dismissed => appText.adIncompleteListeningWasNotUnlocked,
      RewardedAdResult.disabled => appText.rewardedAdsAreDisabledOnThis,
      RewardedAdResult.unavailable => appText.adUnavailableTapListenToTry,
      RewardedAdResult.earned => '',
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(outcome.withCode(message)),
      action: result == RewardedAdResult.disabled
          ? SnackBarAction(
              label: appText.preferences, onPressed: _showAdPreferences)
          : null,
    ));
    return false;
  }

  bool _preferencesOpen = false;

  Future<void> _showAdPreferences() async {
    if (_rewardAdLoading || _preferencesOpen) return;
    _preferencesOpen = true;
    try {
      final allowed = await QuranRewardedAdService.adsAllowed();
      if (!mounted) return;
      final choice = await showDialog<_AdChoice>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: const Color(0xFF211B14),
          title: Text(appText.rewardedAdPreferences),
          scrollable: true,
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(appText.adPreferencesBody(
                allowed ? appText.enabledLabel : appText.disabledLabel)),
            const AdInformationButton()
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(appText.cancel)),
            TextButton(
                onPressed: () =>
                    Navigator.pop(dialogContext, _AdChoice.disable),
                child: Text(appText.disableAds)),
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, _AdChoice.enable),
                child: Text(appText.enableAds)),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      final enabled = choice == _AdChoice.enable;
      await QuranRewardedAdService.setAdsAllowed(enabled);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            enabled ? appText.rewardedAdsEnabled : appText.rewardedAdsDisabled),
      ));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(appText.couldNotSaveYourAdPreference),
      ));
    } finally {
      _preferencesOpen = false;
    }
  }

  Widget _buildQuranLiveReader() {
    final progress = ref.watch(userProgressProvider);
    final progressNotifier = ref.read(userProgressProvider.notifier);
    final audioState = ref.watch(quranAudioProvider.select((audio) => (
          activeAyah: audio.activeAyah,
          fullNumber: audio.fullSurah ? audio.track?.surahNumber : null,
          loading: audio.isLoading,
          isPlaying: audio.isPlaying,
          completedSurahCount: audio.completedSurahCount,
          errorMessage: audio.errorMessage,
        )));
    final audioNotifier = ref.read(quranAudioProvider.notifier);
    final premium = ref.watch(premiumServiceProvider);
    final remaining = premium.accountUid == null
        ? 0
        : (QuranBackgroundAudioNotifier.freeSurahPlaybackLimit -
                audioState.completedSurahCount)
            .clamp(0, QuranBackgroundAudioNotifier.freeSurahPlaybackLimit);

    final matchedSurahs = _matchingSurahs;
    final ayahsToDisplay = _filteredAyahs;
    final isCurrentSurahPlaying = _selectedSurah != null &&
        audioState.fullNumber == _selectedSurah!.number;

    return CustomScrollView(
      key: ValueKey(_selectedSurah?.number),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverList.list(children: [
          Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Expanded(
                    child: FilledButton.tonalIcon(
                        onPressed: _selectedSurah == null
                            ? null
                            : () => _mushaf(_selectedSurah!.number),
                        icon: const Icon(Icons.auto_stories),
                        label: Text(context.l10n.mushaf))),
              ])),
          GlassContainer(
            borderRadius: 14,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Icon(
                  premium.isPremium
                      ? Icons.verified_outlined
                      : Icons.headphones,
                  size: 17,
                  color: const Color(0xFFFFE082),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _rewardAdLoading
                        ? context.l10n.preparingAd
                        : premium.isPremium
                            ? context.l10n.huzurPremiumAdFreeListening
                            : premium.isLoading
                                ? context.l10n.checkingPremiumStatus
                                : premium.accountUid == null
                                    ? context.l10n.guestListenLabel
                                    : remaining > 0
                                        ? context.l10n
                                            .adFreeListensLeft(remaining)
                                        : context.l10n.freePlanWatchAnAdTo,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFFFFE082),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_rewardAdLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: LinearProgressIndicator(
                color: Color(0xFFFFA21A),
                backgroundColor: Color(0x332B1C0C),
              ),
            ),
          if (!premium.isPremium)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: _rewardAdLoading ? null : _showAdPreferences,
                child: Text(context.l10n.rewardedAdPreferences,
                    style: const TextStyle(
                        fontSize: 11.5, color: Color(0xFFFFE082))),
              ),
            ),
          const SizedBox(height: 8),
          if (matchedSurahs.isNotEmpty) ...[
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                physics: const BouncingScrollPhysics(),
                itemCount: matchedSurahs.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, idx) {
                  final s = matchedSurahs[idx];
                  return GestureDetector(
                    onTap: () {
                      setState(() {
                        _selectedSurah = s;
                        _searchQuery = '';
                        _searchController.clear();
                      });
                      _loadSurahAyahs(s.number);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFE082).withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: const Color(0xFFFFE082), width: 0.9),
                      ),
                      child: Center(
                        child: Text(
                          context.l10n.goToSurah(s.number, s.nameTurkish),
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFFFE082),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
          ],
          GlassContainer(
            borderRadius: 18,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () => _showSurahPickerModal(context),
                    child: Row(
                      children: [
                        const BespokeVectorIcon(
                          type: BespokeIconType.sacredScroll,
                          color: Color(0xFFFFA21A),
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _selectedSurah != null
                                ? context.l10n.versesCaption(
                                    _selectedSurah!.number,
                                    surahTitle(_selectedSurah!.number,
                                        _selectedSurah!.nameTurkish),
                                    _selectedSurah!.ayahCount)
                                : context.l10n.selectASurah,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFFFFA21A),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Flexible(
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: GestureDetector(
                          onTap: () async {
                            if (isCurrentSurahPlaying) {
                              await audioNotifier.togglePlayPause();
                            } else if (_ayahs.isNotEmpty) {
                              await _startSurahWithPremiumGate(audioNotifier);
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color:
                                  isCurrentSurahPlaying && audioState.isPlaying
                                      ? const Color(0xFFFFE082)
                                          .withValues(alpha: 0.24)
                                      : const Color(0xFFFFA21A)
                                          .withValues(alpha: 0.20),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isCurrentSurahPlaying &&
                                        audioState.isPlaying
                                    ? const Color(0xFFFFE082)
                                    : const Color(0xFFFFA21A),
                                width: 0.9,
                              ),
                            ),
                            child: Row(
                              children: [
                                BespokeVectorIcon(
                                  type: isCurrentSurahPlaying &&
                                          audioState.isPlaying
                                      ? BespokeIconType.pauseBars
                                      : BespokeIconType.playTriangle,
                                  color: isCurrentSurahPlaying &&
                                          audioState.isPlaying
                                      ? const Color(0xFFFFE082)
                                      : const Color(0xFFFFA21A),
                                  size: 13,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  isCurrentSurahPlaying &&
                                          audioState.errorMessage != null
                                      ? context.l10n.retry
                                      : isCurrentSurahPlaying &&
                                              audioState.loading
                                          ? context.l10n.recitationLoading
                                          : isCurrentSurahPlaying &&
                                                  audioState.isPlaying
                                              ? context.l10n.pause
                                              : context.l10n.listenToSurah,
                                  style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          ),
                        ))),
              ],
            ),
          ),
          if (audioState.errorMessage != null) ...[
            const SizedBox(height: 6),
            Text(
              audioState.errorMessage!,
              style: const TextStyle(fontSize: 11.5, color: Color(0xFFFFE082)),
            ),
          ],
          const SizedBox(height: 10),
        ]),
        if (_loadingQuran)
          const SliverToBoxAdapter(
              child: Center(
            child: CircularProgressIndicator(color: Color(0xFFFFA21A)),
          ))
        else if (_quranLoadFailed)
          SliverToBoxAdapter(
              child: Center(
            child: TextButton(
              onPressed: () {
                final surah = _selectedSurah;
                if (surah == null) {
                  _loadInitialCatalogs();
                } else {
                  _loadSurahAyahs(surah.number);
                }
              },
              child: Text(context.l10n.couldNotLoadSurahRetry),
            ),
          ))
        else
          SliverList.separated(
            itemCount: ayahsToDisplay.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final a = ayahsToDisplay[index];
              final origIdx =
                  identical(ayahsToDisplay, _ayahs) ? index : _ayahs.indexOf(a);
              final isPlaying = audioState.activeAyah?.uniqueKey == a.uniqueKey;
              final isFav = progress.isFavorite(a.uniqueKey);
              final isBm = progress.isBookmarked(a.uniqueKey);

              return GlassContainer(
                borderRadius: 24,
                emeraldGlow: isPlaying,
                goldAccentBorder: isPlaying || isBm,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Text(
                          context.l10n.verse(a.surahName, a.numberInSurah),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: isPlaying
                                ? const Color(0xFFFFA21A)
                                : const Color(0xFFFFE082),
                          ),
                        ),
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          runSpacing: 4,
                          children: [
                            if (isPlaying)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: LiveSvgAudioVisualizer(
                                  isPlaying: audioState.isPlaying,
                                ),
                              ),
                            _buildActionButton(
                              icon: isPlaying && audioState.isPlaying
                                  ? BespokeIconType.pauseBars
                                  : BespokeIconType.playTriangle,
                              color: isPlaying
                                  ? const Color(0xFFFFA21A)
                                  : Colors.white70,
                              onTap: () {
                                if (isPlaying) {
                                  audioNotifier.togglePlayPause();
                                } else {
                                  _startSurahWithPremiumGate(
                                    audioNotifier,
                                    startIndex: origIdx >= 0 ? origIdx : 0,
                                  );
                                }
                              },
                            ),
                            const SizedBox(width: 6),
                            _buildActionButton(
                              icon: BespokeIconType.heartFavorite,
                              color: isFav
                                  ? const Color(0xFFFF8A80)
                                  : Colors.white54,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                progressNotifier.toggleFavorite(
                                  SavedVerseRef(
                                    key: a.uniqueKey,
                                    tradition: 'quran',
                                    reference:
                                        "${a.surahName}, ${a.numberInSurah}",
                                    arabic: a.arabicText,
                                    turkish: a.turkishText,
                                    savedAtEpochMs:
                                        DateTime.now().millisecondsSinceEpoch,
                                  ),
                                );
                              },
                            ),
                            const SizedBox(width: 6),
                            _buildActionButton(
                              icon: BespokeIconType.bookmarkStar,
                              color: isBm
                                  ? const Color(0xFFFFE082)
                                  : Colors.white54,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                progressNotifier.toggleBookmark(
                                  SavedVerseRef(
                                    key: a.uniqueKey,
                                    tradition: 'quran',
                                    reference:
                                        "${a.surahName}, ${a.numberInSurah}",
                                    arabic: a.arabicText,
                                    turkish: a.turkishText,
                                    savedAtEpochMs:
                                        DateTime.now().millisecondsSinceEpoch,
                                  ),
                                );
                                progressNotifier.saveLastRead(
                                  LastReadPosition(
                                    tradition: 'quran',
                                    bookOrSurahId: a.surahNumber,
                                    title: a.surahName,
                                    chapterOrAyah: a.numberInSurah,
                                  ),
                                );
                              },
                            ),
                            const SizedBox(width: 6),
                            _buildActionButton(
                              icon: BespokeIconType.widgetSpark,
                              color: const Color(0xFFFFA21A),
                              onTap: () async {
                                HapticFeedback.mediumImpact();
                                final ok = await NotificationAndWidgetService
                                    .instance
                                    .pinCustomVerseToWidget(
                                        '${a.surahNumber}:${a.numberInSurah}');
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                        content: Text(ok
                                            ? context.l10n.onWidget
                                            : context.l10n
                                                .couldNotCompleteThisActionTry)));
                              },
                            ),
                            const SizedBox(width: 6),
                            _buildActionButton(
                              icon: BespokeIconType.instagramStory,
                              color: const Color(0xFFFFE082),
                              onTap: () => StoryShareSheet.show(
                                context,
                                arabic: a.arabicText,
                                turkish: a.turkishText,
                                reference: "${a.surahName}, ${a.numberInSurah}",
                                category: 'quran',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: Text(
                        a.arabicText,
                        textDirection: TextDirection.rtl,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 22,
                          height: 1.55,
                          fontWeight: FontWeight.w600,
                          color: isPlaying
                              ? const Color(0xFFFFA21A)
                              : const Color(0xFFFFF8E1),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      a.turkishText,
                      style: const TextStyle(fontSize: 14, height: 1.45),
                    ),
                  ],
                ),
              );
            },
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }

  Widget _buildSavedVersesView() {
    final progress = ref.watch(userProgressProvider);
    final combined = <SavedVerseRef>[
      ...progress.bookmarks,
      ...progress.favorites.where(
        (f) => !progress.bookmarks.any((b) => b.key == f.key),
      ),
    ];

    if (combined.isEmpty) {
      return Center(
        child: GlassContainer(
          borderRadius: 24,
          padding: const EdgeInsets.all(24),
          child: Text(
            context.l10n.noFavoritesOrBookmarksYetTap,
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 13, color: Colors.white70, height: 1.5),
          ),
        ),
      );
    }

    return ListView.separated(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: combined.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, idx) {
        final item = combined[idx];
        return GlassContainer(
          borderRadius: 22,
          goldAccentBorder: true,
          padding: const EdgeInsets.all(16),
          onTap: () => StoryShareSheet.show(
            context,
            category: item.tradition,
            arabic: item.arabic,
            turkishText: item.turkish,
            reference: item.reference,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    item.reference,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFFFFE082),
                    ),
                  ),
                  const BespokeVectorIcon(
                    type: BespokeIconType.instagramStory,
                    color: Color(0xFFFFA21A),
                    size: 16,
                  ),
                ],
              ),
              if (item.arabic.isNotEmpty) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(
                    item.arabic,
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontSize: 20,
                      color: Color(0xFFFFF8E1),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                item.turkish,
                style: const TextStyle(fontSize: 14, height: 1.45),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildActionButton({
    required BespokeIconType icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: BespokeVectorIcon(
          type: icon,
          color: color,
          size: 14,
        ),
      ),
    );
  }

  Widget _buildCrossReferenceView() {
    final allTopics = localizedTopics(DatabaseService.kCrossReferenceTopics);
    final topics = _searchQuery.trim().isEmpty
        ? allTopics
        : allTopics
            .where((t) => TurkishSearchNormalizer.matches(
                '${t.topic} ${t.summary} ${t.quranText} ${t.torahText} ${t.gospelText}',
                _searchQuery))
            .toList();

    return ListView.separated(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: topics.length,
      separatorBuilder: (_, __) => const SizedBox(height: 14),
      itemBuilder: (context, index) {
        final cr = topics[index];
        return GlassContainer(
          borderRadius: 24,
          goldAccentBorder: true,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                cr.topic,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFFFE082),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                cr.summary,
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
              const SizedBox(height: 12),
              _buildComparisonCard(context.l10n.quranShort(cr.quranKey),
                  cr.quranText, const Color(0xFFFFA21A)),
              const SizedBox(height: 8),
              _buildComparisonCard(context.l10n.torah(cr.torahRef),
                  cr.torahText, const Color(0xFFFFE082)),
              const SizedBox(height: 8),
              _buildComparisonCard(context.l10n.gospel(cr.gospelRef),
                  cr.gospelText, const Color(0xFF80D8FF)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildComparisonCard(String header, String body, Color accent) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.45), width: 0.9),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            header,
            style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.bold, color: accent),
          ),
          const SizedBox(height: 4),
          Text(body, style: const TextStyle(fontSize: 13, height: 1.4)),
        ],
      ),
    );
  }

  void _showSurahPickerModal(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) {
        String modalSearch = '';
        return StatefulBuilder(
          builder: (context, setModalState) {
            final filtered = modalSearch.trim().isEmpty
                ? _surahs
                : _surahs
                    .where((s) => TurkishSearchNormalizer.matches(
                        '${s.number} ${s.nameTurkish}', modalSearch))
                    .toList();

            return DraggableScrollableSheet(
              initialChildSize: 0.80,
              maxChildSize: 0.92,
              minChildSize: 0.50,
              builder: (context, ctrl) {
                return GlassContainer(
                  borderRadius: 30,
                  enableBlur: true,
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.l10n.indexOfSurahs,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 10),
                      GlassContainer(
                        borderRadius: 14,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 2),
                        child: TextField(
                          style: const TextStyle(fontSize: 13),
                          textInputAction: TextInputAction.search,
                          onTapOutside: (_) =>
                              FocusManager.instance.primaryFocus?.unfocus(),
                          decoration: InputDecoration(
                            hintText: context.l10n.enterSurahNameOrNumber,
                            hintStyle: const TextStyle(
                                color: Colors.white54, fontSize: 12),
                            border: InputBorder.none,
                          ),
                          onChanged: (v) =>
                              setModalState(() => modalSearch = v),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: ListView.builder(
                          controller: ctrl,
                          itemCount: filtered.length,
                          itemBuilder: (context, i) {
                            final s = filtered[i];
                            return ListTile(
                              dense: true,
                              title: Text(
                                "${s.number}. ${s.nameTurkish}",
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold),
                              ),
                              subtitle: Text(context.l10n
                                  .versesCaptionDetail(s.ayahCount)),
                              trailing: Text(
                                s.nameArabic,
                                style: const TextStyle(
                                  fontSize: 18,
                                  color: Color(0xFFFFE082),
                                ),
                              ),
                              onTap: () {
                                Navigator.pop(context);
                                setState(() => _selectedSurah = s);
                                _loadSurahAyahs(s.number);
                              },
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildBlurredPremiumLockOverlay(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          color: Colors.black.withValues(alpha: 0.45),
          alignment: Alignment.center,
          padding: const EdgeInsets.all(24),
          child: SingleChildScrollView(
              child: GlassContainer(
            borderRadius: 28,
            goldAccentBorder: true,
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const BespokeVectorIcon(
                  type: BespokeIconType.lockShield,
                  color: Color(0xFFFFE082),
                  size: 34,
                ),
                const SizedBox(height: 12),
                Text(
                  context.l10n.torahGospelAndComparisons,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFFFE082),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  context.l10n.readAllSurahsAndListenThree,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 13, color: Colors.white70, height: 1.4),
                ),
                const SizedBox(height: 18),
                GlassContainer(
                  emeraldGlow: true,
                  borderRadius: 18,
                  padding:
                      const EdgeInsets.symmetric(vertical: 12, horizontal: 20),
                  onTap: () => LiquidGlassPaywallSheet.show(context),
                  child: Text(
                    context.l10n.activateHuzurPremium,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFFFFA21A),
                    ),
                  ),
                ),
              ],
            ),
          )),
        ),
      ),
    );
  }
}
