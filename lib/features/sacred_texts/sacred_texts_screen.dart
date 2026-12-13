import '../../l10n/readings.dart';
import '../../l10n/language.dart';
import 'dart:async';
import 'dart:ui';
import 'package:google_mobile_ads/google_mobile_ads.dart'
    show PrivacyOptionsRequirementStatus;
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
import 'global_sacred_search_view.dart';

enum _AdChoice { enable, disable, privacy }

class SacredTextsScreen extends ConsumerStatefulWidget {
  const SacredTextsScreen({super.key});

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

  late BibleBookMeta _selectedTorahBook;
  int _selectedTorahChapter = 1;
  List<BibleVerseItem> _torahVerses = [];
  bool _loadingTorah = false;

  late BibleBookMeta _selectedGospelBook;
  int _selectedGospelChapter = 1;
  List<BibleVerseItem> _gospelVerses = [];
  bool _loadingGospel = false;

  @override
  void initState() {
    super.initState();
    final torahBooks = DatabaseService.kAllBibleBooks
        .where((b) => b.testament == 'torah')
        .toList();
    final gospelBooks = DatabaseService.kAllBibleBooks
        .where((b) => b.testament == 'gospel')
        .toList();
    _selectedTorahBook = torahBooks.first;
    _selectedGospelBook = gospelBooks.first;

    ref.listenManual(
      premiumServiceProvider.select((p) => !p.isLoading && !p.isPremium),
      (_, free) {
        if (free) unawaited(QuranRewardedAdService.preparePrivacyOptions());
      },
      fireImmediately: true,
    );
    ref.listenManual(languageProvider, (_, next) {
      if (!mounted) return;
      for (final key in ['torah', 'gospel']) {
        _chapterRequests[key] = (_chapterRequests[key] ?? 0) + 1;
      }
      _quranRequest++;
      _torahVerses = [];
      _gospelVerses = [];
      _loadingTorah = false;
      _loadingGospel = false;
      if ((_selectedTab == 'torah' || _selectedTab == 'gospel') &&
          ref.read(premiumServiceProvider).isPremium) {
        unawaited(_loadBibleChapter(_selectedTab));
      }
      unawaited(_loadInitialCatalogs());
    });
    _loadInitialCatalogs();
  }

  int _catalogRequest = 0;
  int _quranRequest = 0;
  final _chapterRequests = <String, int>{};
  bool _quranLoadFailed = false;

  Future<void> _loadInitialCatalogs() async {
    final generation = ++_catalogRequest;
    setState(() {
      _loadingQuran = true;
      _quranLoadFailed = false;
    });
    try {
      final surahs = await ref.read(databaseServiceProvider).fetchAllSurahs();
      if (!mounted || generation != _catalogRequest) return;
      if (surahs.isEmpty) throw StateError(appText.emptySurahCatalog);
      _surahs = surahs;
      _selectedSurah = surahs.firstWhere(
          (s) => s.number == _selectedSurah?.number,
          orElse: () => surahs.first);
      await _loadSurahAyahs(_selectedSurah!.number);
    } catch (_) {
      if (!mounted || generation != _catalogRequest) return;
      setState(() {
        _loadingQuran = false;
        _quranLoadFailed = true;
      });
    }
  }

  Future<void> _loadSurahAyahs(int surahNum) async {
    final request = ++_quranRequest;
    setState(() {
      _loadingQuran = true;
      _quranLoadFailed = false;
      _ayahs = [];
    });
    try {
      final ayahs =
          await ref.read(databaseServiceProvider).fetchSurahAyahs(surahNum);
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
    if (meta == null || meta.number != surahNum || _ayahs.isEmpty) return;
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

  Future<void> _loadBibleChapter(String testament) async {
    final request = (_chapterRequests[testament] ?? 0) + 1;
    _chapterRequests[testament] = request;
    final torah = testament == 'torah';
    setState(() {
      if (torah) {
        _loadingTorah = true;
        _torahVerses = [];
      } else {
        _loadingGospel = true;
        _gospelVerses = [];
      }
    });
    List<BibleVerseItem> verses;
    try {
      verses = await ref.read(databaseServiceProvider).fetchBibleChapter(
            torah ? _selectedTorahBook : _selectedGospelBook,
            torah ? _selectedTorahChapter : _selectedGospelChapter,
          );
    } catch (_) {
      verses = [];
    }
    if (!mounted || _chapterRequests[testament] != request) return;
    setState(() {
      if (torah) {
        _torahVerses = verses;
        _loadingTorah = false;
      } else {
        _gospelVerses = verses;
        _loadingGospel = false;
      }
    });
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

  List<BibleVerseItem> _filterBibleVerses(List<BibleVerseItem> source) {
    if (_searchQuery.trim().isEmpty) return source;
    return source.where((v) {
      final combined = '${v.bookName} ${v.chapter}:${v.verse} ${v.turkishText}';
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
          query: _searchQuery,
          includeBible: includeBible,
          onOpen: _openGlobalSearchResult,
        );
      case 'quran':
        return _buildQuranLiveReader();
      case 'saved':
        return _buildSavedVersesView();
      case 'torah':
        return _buildBibleLiveReader('torah');
      case 'gospel':
        return _buildBibleLiveReader('gospel');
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
      return;
    }

    final verse = result.bibleVerse;
    if (verse == null) return;

    final books = DatabaseService.kAllBibleBooks
        .where((book) => book.bookId == verse.bookId)
        .toList();
    if (books.isEmpty) return;

    final book = books.first;
    setState(() {
      _selectedTab = book.testament;
      _searchQuery = '';
      _searchController.clear();
      if (book.testament == 'torah') {
        _selectedTorahBook = book;
        _selectedTorahChapter = verse.chapter;
      } else {
        _selectedGospelBook = book;
        _selectedGospelChapter = verse.chapter;
      }
    });
    _loadBibleChapter(book.testament);
  }

  Widget _buildTraditionTab(String id, String title, bool showLock) {
    final selected = _selectedTab == id;
    return GestureDetector(
      onTap: () {
        setState(() => _selectedTab = id);
        if ((id == 'torah' && !_loadingTorah && _torahVerses.isEmpty) ||
            (id == 'gospel' && !_loadingGospel && _gospelVerses.isEmpty)) {
          _loadBibleChapter(id);
        }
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

  Future<void> _startSurahWithPremiumGate(
    QuranBackgroundAudioNotifier audioNotifier, {
    required int startIndex,
  }) async {
    await audioNotifier.startSurahPlaylist(
      _ayahs,
      startIndex: startIndex,
      requestReward: _requestSurahReward,
    );
  }

  Future<bool> _requestSurahReward() async {
    if (!mounted || _rewardAdLoading || _preferencesOpen) return false;
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF211B14),
        scrollable: true,
        title: Text(appText.keepListeningForFree,
            style: const TextStyle(color: Color(0xFFFFE082))),
        content: Text(
          appText.watchOneRewardedAdToThe,
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(appText.cancel),
          ),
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
    if (action == 'premium') {
      await LiquidGlassPaywallSheet.show(context);
      return false;
    }
    if (action != 'ad') return false;
    setState(() => _rewardAdLoading = true);
    QuranTestAdResult result;
    try {
      result = await QuranRewardedAdService.showTestReward();
    } catch (_) {
      result = QuranTestAdResult.unavailable;
    } finally {
      if (mounted) setState(() => _rewardAdLoading = false);
    }
    if (!mounted) return false;
    if (result == QuranTestAdResult.earned) return true;
    final message = switch (result) {
      QuranTestAdResult.dismissed =>
        appText.adIncompleteListeningWasNotUnlocked,
      QuranTestAdResult.disabled => appText.rewardedAdsAreDisabledOnThis,
      QuranTestAdResult.unavailable => appText.adUnavailableTapListenToTry,
      QuranTestAdResult.earned => '',
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      action: result == QuranTestAdResult.disabled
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
      final allowed = await QuranRewardedAdService.testAdsAllowed();
      if (!mounted) return;
      final status = QuranRewardedAdService.privacyOptionsStatus();
      final choice = await showDialog<_AdChoice>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: const Color(0xFF211B14),
          title: Text(appText.rewardedAdPreferences),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                appText.adPreferencesBody(
                    allowed ? appText.enabledLabel : appText.disabledLabel),
              ),
              FutureBuilder<PrivacyOptionsRequirementStatus>(
                future: status,
                builder: (context, snapshot) {
                  switch (snapshot.data) {
                    case PrivacyOptionsRequirementStatus.required:
                      return TextButton(
                        onPressed: () =>
                            Navigator.pop(dialogContext, _AdChoice.privacy),
                        child: Text(appText.googlePrivacyOptions),
                      );
                    case PrivacyOptionsRequirementStatus.unknown:
                      return Text(appText.couldNotCheckPrivacyOptionsTry);
                    case PrivacyOptionsRequirementStatus.notRequired:
                      return const SizedBox.shrink();
                    case null:
                      return const LinearProgressIndicator();
                  }
                },
              ),
            ],
          ),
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
      if (choice == _AdChoice.privacy) {
        final shown = await QuranRewardedAdService.showPrivacyOptionsForm();
        if (!shown && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(appText.couldNotOpenGooglePrivacyOptions),
          ));
        }
        return;
      }

      final enabled = choice == _AdChoice.enable;
      await QuranRewardedAdService.setTestAdsAllowed(enabled);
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
          isPlaying: audio.isPlaying,
          completedSurahCount: audio.completedSurahCount,
          errorMessage: audio.errorMessage,
        )));
    final audioNotifier = ref.read(quranAudioProvider.notifier);
    final premium = ref.watch(premiumServiceProvider);
    final remaining = (QuranBackgroundAudioNotifier.freeSurahPlaybackLimit -
            audioState.completedSurahCount)
        .clamp(0, QuranBackgroundAudioNotifier.freeSurahPlaybackLimit);

    final matchedSurahs = _matchingSurahs;
    final ayahsToDisplay = _filteredAyahs;
    final isCurrentSurahPlaying = audioState.activeAyah != null &&
        _selectedSurah != null &&
        audioState.activeAyah!.surahNumber == _selectedSurah!.number;

    return CustomScrollView(
      key: ValueKey(_selectedSurah?.number),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverList.list(children: [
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
                                : remaining > 0
                                    ? context.l10n.adFreeListensLeft(remaining)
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
                                    _selectedSurah!.nameTurkish,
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
                              await _startSurahWithPremiumGate(
                                audioNotifier,
                                startIndex: 0,
                              );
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
                                  isCurrentSurahPlaying && audioState.isPlaying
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
                                await NotificationAndWidgetService.instance
                                    .pinCustomVerseToWidget(
                                  arabic: a.arabicText,
                                  turkish: a.turkishText,
                                  reference:
                                      "${a.surahName}, ${a.numberInSurah}",
                                );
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
                                category: context.l10n.holyQuranShort,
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

  Widget _buildBibleLiveReader(String testament) {
    final books = DatabaseService.kAllBibleBooks
        .where((b) => b.testament == testament)
        .toList();
    final activeBook =
        testament == 'torah' ? _selectedTorahBook : _selectedGospelBook;
    final activeChapter =
        testament == 'torah' ? _selectedTorahChapter : _selectedGospelChapter;
    final rawVerses = testament == 'torah' ? _torahVerses : _gospelVerses;
    final verses = _filterBibleVerses(rawVerses);
    final loading = testament == 'torah' ? _loadingTorah : _loadingGospel;

    return Column(
      children: [
        GlassContainer(
          borderRadius: 18,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => _showBibleBookPicker(context, testament, books),
                  child: Row(
                    children: [
                      const BespokeVectorIcon(
                        type: BespokeIconType.sacredScroll,
                        color: Color(0xFFFFE082),
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          context.l10n
                              .chapter(bookTitle(activeBook), activeChapter),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFFFE082),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  GestureDetector(
                    onTap: () {
                      if (activeChapter > 1) {
                        setState(() {
                          if (testament == 'torah') {
                            _selectedTorahChapter--;
                          } else {
                            _selectedGospelChapter--;
                          }
                        });
                        _loadBibleChapter(testament);
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        context.l10n.previousChapter,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: () {
                      if (activeChapter < activeBook.totalChapters) {
                        setState(() {
                          if (testament == 'torah') {
                            _selectedTorahChapter++;
                          } else {
                            _selectedGospelChapter++;
                          }
                        });
                        _loadBibleChapter(testament);
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFA21A).withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        context.l10n.nextChapter,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFFFA21A),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: loading
              ? const Center(
                  child: CircularProgressIndicator(color: Color(0xFFFFE082)),
                )
              : rawVerses.isEmpty
                  ? Center(
                      child: TextButton.icon(
                          onPressed: () => _loadBibleChapter(testament),
                          icon: const Icon(Icons.refresh),
                          label: Text('${context.l10n.contentUnavailable} ${context.l10n.tryAgain}')))
                  : ListView.separated(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.only(bottom: 24),
                      itemCount: verses.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final v = verses[index];
                        return GlassContainer(
                          borderRadius: 20,
                          padding: const EdgeInsets.all(15),
                          onTap: () => StoryShareSheet.show(
                            context,
                            arabic: v.originalScript,
                            turkishText: v.turkishText,
                            reference: "${v.bookName} ${v.chapter}:${v.verse}",
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    "${v.bookName} ${v.chapter}:${v.verse}",
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFFFFE082),
                                    ),
                                  ),
                                  Row(
                                    children: [
                                      _buildActionButton(
                                        icon: BespokeIconType.widgetSpark,
                                        color: const Color(0xFFFFA21A),
                                        onTap: () {
                                          HapticFeedback.mediumImpact();
                                          NotificationAndWidgetService.instance
                                              .pinCustomVerseToWidget(
                                            arabic: v.originalScript,
                                            turkish: v.turkishText,
                                            reference:
                                                "${v.bookName} ${v.chapter}:${v.verse}",
                                          );
                                        },
                                      ),
                                      const SizedBox(width: 6),
                                      _buildActionButton(
                                        icon: BespokeIconType.instagramStory,
                                        color: const Color(0xFFFFE082),
                                        onTap: () => StoryShareSheet.show(
                                          context,
                                          arabic: v.originalScript,
                                          turkishText: v.turkishText,
                                          reference:
                                              "${v.bookName} ${v.chapter}:${v.verse}",
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              if (v.originalScript.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Align(
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: Text(
                                    v.originalScript,
                                    textAlign: TextAlign.right,
                                    style: const TextStyle(
                                      fontSize: 18,
                                      color: Color(0xFFFFF8E1),
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 8),
                              Text(
                                v.turkishText,
                                style:
                                    const TextStyle(fontSize: 14, height: 1.45),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
        ),
      ],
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

  void _showBibleBookPicker(
    BuildContext context,
    String testament,
    List<BibleBookMeta> books,
  ) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) {
        return DraggableScrollableSheet(
          initialChildSize: 0.75,
          maxChildSize: 0.90,
          minChildSize: 0.5,
          builder: (context, ctrl) {
            return GlassContainer(
              borderRadius: 30,
              enableBlur: true,
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    testament == 'torah'
                        ? context.l10n.torahBooksShort
                        : context.l10n.gospelBooksShort,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: ListView.builder(
                      controller: ctrl,
                      itemCount: books.length,
                      itemBuilder: (context, i) {
                        final b = books[i];
                        return ListTile(
                          title: Text(
                            "${b.bookId}. ${bookTitle(b)}",
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle:
                              Text(context.l10n.chapters(b.totalChapters)),
                          onTap: () {
                            Navigator.pop(context);
                            setState(() {
                              if (testament == 'torah') {
                                _selectedTorahBook = b;
                                _selectedTorahChapter = 1;
                              } else {
                                _selectedGospelBook = b;
                                _selectedGospelChapter = 1;
                              }
                            });
                            _loadBibleChapter(testament);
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
