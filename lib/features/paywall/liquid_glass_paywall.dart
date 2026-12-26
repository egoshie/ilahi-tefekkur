import '../../core/theme/crystal_ink.dart';
import 'dart:io';
import '../../core/services/huzur_api_service.dart';
import '../../core/services/app_startup_service.dart';
import 'legal_document.dart';
import '../../l10n/language.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/services/pricing_and_premium_service.dart';
import '../../core/theme/glass_container.dart';
import '../../core/theme/liquid_glass_theme.dart';

// Prefetch a verified ownership link. The purchase service retries on demand.
// Cache a successful result in memory for this account only. Discard failures
// when the sheet closes so the next visit can retry.
final _purchaseLink =
    FutureProvider.autoDispose<({String uid, String token})?>((ref) async {
  final uid = ref.watch(premiumServiceProvider.select((s) => s.accountUid));
  if (!Platform.isIOS || uid == null || uid != AppStartupService.currentUid) {
    return null;
  }
  final api = HuzurApiService();
  var disposed = false;
  ref.onDispose(() {
    disposed = true;
    api.close();
  });
  try {
    await AppStartupService.ensureFirebaseReady()
        .timeout(const Duration(seconds: 8));
    if (disposed || uid != AppStartupService.currentUid) return null;
    final token = await api
        .getPremiumAccountToken(expectedUid: uid)
        .timeout(const Duration(seconds: 10));
    if (disposed || uid != AppStartupService.currentUid) return null;

    return (uid: uid, token: token);
  } catch (e) {
    debugPrint('Community ownership link: ${e.runtimeType}');
    return null;
  } finally {
    if (!disposed) api.close();
  }
});

class LiquidGlassPaywallSheet extends ConsumerStatefulWidget {
  const LiquidGlassPaywallSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (_) => const LiquidGlassPaywallSheet(),
    );
  }

  @override
  ConsumerState<LiquidGlassPaywallSheet> createState() =>
      _LiquidGlassPaywallSheetState();
}

class _LiquidGlassPaywallSheetState
    extends ConsumerState<LiquidGlassPaywallSheet> {
  static const MethodChannel _nativeChannel =
      MethodChannel('com.ilahi.tefekkur/native_bridge');

  static const String _privacyUrl =
      'https://egoshie.github.io/ilahi-tefekkur/privacy.html';

  static const String _eulaUrl =
      'https://egoshie.github.io/ilahi-tefekkur/eula.html';

  String _selectedTier = 'annual';
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refreshPrices);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshPrices());
  }

  void _refreshPrices() {
    if (mounted && (Platform.isIOS || Platform.isAndroid)) {
      ref.read(premiumServiceProvider.notifier).reloadCatalog();
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  bool _checkingDocument = false;

  Future<void> _openOfficialUrl(BuildContext sheet, String url) async {
    if (_checkingDocument) return;
    _checkingDocument = true;
    HapticFeedback.selectionClick();
    try {
      // Pages is deployed separately. Do not present superseded policies
      // to someone running a newer TestFlight build.
      final page =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 6));
      if (!sheet.mounted) return;
      if (page.statusCode != 200 || !page.body.contains('1.0.0+203')) {
        throw StateError('Use release document');
      }
      final opened = await _nativeChannel.invokeMethod<bool>(
        'openExternalUrl',
        {'url': url},
      ).timeout(const Duration(seconds: 10));
      if (opened != true) throw StateError('Document could not be opened');
    } catch (error) {
      debugPrint('Open official page: ${error.runtimeType}');
      if (sheet.mounted) {
        await Navigator.of(sheet).push(MaterialPageRoute<void>(
            builder: (_) => LegalDocument(privacy: url == _privacyUrl)));
      }
    } finally {
      _checkingDocument = false;
    }
  }

  // HUZUR_17_3_PAYWALL
  @override
  Widget build(BuildContext context) {
    final premium = ref.watch(premiumServiceProvider);
    ref.watch(_purchaseLink);
    final notifier = ref.read(premiumServiceProvider.notifier);
    final offer = premium.regionalOffer;
    final missingPrice = premium.catalogLoading
        ? context.l10n.loadingPrice
        : (Platform.isAndroid
            ? context.l10n.playUnavailable
            : context.l10n.storePriceUnavailable);

    final selectedStoreId = _selectedTier == 'monthly'
        ? PremiumServiceNotifier.kMonthlyId
        : _selectedTier == 'annual'
            ? PremiumServiceNotifier.kAnnualId
            : PremiumServiceNotifier.kLifetimeId;

    final canBuy = !premium.catalogLoading &&
        premium.storeAvailable &&
        premium.storeProducts.containsKey(selectedStoreId);
    final selectedPlanAlreadyActive = premium.isPremium &&
        (premium.activePlanId == selectedStoreId ||
            premium.activePlanId == PremiumServiceNotifier.kLifetimeId);

    final activePlanName =
        premium.activePlanId == PremiumServiceNotifier.kMonthlyId
            ? context.l10n.monthlyHuzurPlan
            : premium.activePlanId == PremiumServiceNotifier.kAnnualId
                ? context.l10n.annualHuzurPlan
                : premium.activePlanId == PremiumServiceNotifier.kLifetimeId
                    ? context.l10n.lifetimeAccess
                    : context.l10n.premiumName;

    return DraggableScrollableSheet(
      initialChildSize: 0.92,
      minChildSize: 0.68,
      maxChildSize: 0.97,
      builder: (context, scrollController) {
        return GlassContainer(
          borderRadius: 32,
          enableBlur: true,
          blurSigma: 24,
          goldAccentBorder: true,
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
          child: SafeArea(
            top: false,
            child: ListView(
              controller: scrollController,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 22),
              children: [
                Center(
                  child: Container(
                    width: 46,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.34),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(26),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        CrystalInk.graphite,
                        Color(0xFF101D32),
                        CrystalInk.night,
                      ],
                    ),
                    border: Border.all(
                      color: CrystalInk.highlight.withValues(alpha: 0.38),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: CrystalInk.blue.withValues(alpha: 0.12),
                        blurRadius: 28,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color:
                                  CrystalInk.highlight.withValues(alpha: 0.13),
                              borderRadius: BorderRadius.circular(15),
                              border: Border.all(
                                color: CrystalInk.highlight
                                    .withValues(alpha: 0.36),
                              ),
                            ),
                            child: const Icon(
                              Icons.auto_awesome_rounded,
                              color: CrystalInk.highlight,
                              size: 25,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  context.l10n.huzurPremium,
                                  style: const TextStyle(
                                    color: CrystalInk.highlight,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 2.0,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  context.l10n.everythingInHuzur,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: context.l10n.closeLabel,
                            onPressed: () => Navigator.of(context).maybePop(),
                            icon: const Icon(Icons.close_rounded,
                                color: Colors.white70),
                          ),
                        ],
                      ),
                      const SizedBox(height: 17),
                      Text(
                        context.l10n.exploreAndListenWithoutLimitsGet,
                        style: const TextStyle(
                          color: Color(0xDDEEEEEE),
                          fontSize: 13,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 15),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _buildHeroPill(
                              Icons.block_rounded, context.l10n.adFree),
                          _buildHeroPill(Icons.all_inclusive_rounded,
                              context.l10n.unlimitedAccess),
                          _buildHeroPill(
                              Icons.lock_rounded,
                              Platform.isAndroid
                                  ? "Google Play"
                                  : context.l10n.securePaymentViaApple),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(
                    color: const Color(0xFF14283A).withValues(alpha: 0.82),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: CrystalInk.highlight.withValues(alpha: 0.22),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.auto_awesome,
                          color: CrystalInk.champagne, size: 25),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.l10n.huzurFaithAssistantCaption,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              context.l10n
                                  .threeFreeQuestionsPremiumIncludesUnlimited,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 11.5,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.check_circle_rounded,
                          color: CrystalInk.blue, size: 20),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  context.l10n.chooseYourPlan,
                  style: const TextStyle(
                    color: CrystalInk.champagne,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.45,
                  ),
                ),
                const SizedBox(height: 10),
                if (!premium.catalogLoading &&
                    (!premium.storeAvailable ||
                        premium.storeProducts.length < 3)) ...[
                  Text(
                    premium.storeProducts.length == 3
                        ? context.l10n.purchasesRestricted
                        : offer.regionLabel.isEmpty
                            ? (Platform.isAndroid
                                ? context.l10n.playUnavailable
                                : context.l10n.couldNotLoadAppStoreProducts)
                            : context.l10n
                                .catalogRegionUnavailable(offer.regionLabel),
                    style: const TextStyle(
                        color: CrystalInk.champagne, fontSize: 12, height: 1.4),
                  ),
                  TextButton.icon(
                    key: const ValueKey('retry-store-prices'),
                    onPressed: notifier.reloadCatalog,
                    icon: const Icon(Icons.refresh),
                    label: Text(context.l10n.retry),
                  ),
                ],
                _buildPlanCard(
                  id: 'monthly',
                  product:
                      premium.storeProducts[PremiumServiceNotifier.kMonthlyId],
                  title: context.l10n.monthlyHuzurPremium,
                  price: offer.monthlyPrice ?? missingPrice,
                  subtitle: context.l10n.renewsMonthlyManageAnytime,
                  badge: null,
                  active: premium.isPremium &&
                      premium.activePlanId == PremiumServiceNotifier.kMonthlyId,
                ),
                const SizedBox(height: 9),
                _buildPlanCard(
                  id: 'annual',
                  product:
                      premium.storeProducts[PremiumServiceNotifier.kAnnualId],
                  title: context.l10n.annualHuzurPremium,
                  price: offer.annualPrice ?? missingPrice,
                  subtitle: context.l10n.annualSubscriptionManagedInTheApp,
                  badge: context.l10n.recommended,
                  active: premium.isPremium &&
                      premium.activePlanId == PremiumServiceNotifier.kAnnualId,
                ),
                const SizedBox(height: 9),
                _buildPlanCard(
                  id: 'lifetime',
                  product:
                      premium.storeProducts[PremiumServiceNotifier.kLifetimeId],
                  title: context.l10n.lifetimeAccess,
                  price: offer.lifetimePrice ?? missingPrice,
                  subtitle: context.l10n.onePaymentLifetimeAccess,
                  badge: context.l10n.oneTime,
                  active: premium.isPremium &&
                      premium.activePlanId ==
                          PremiumServiceNotifier.kLifetimeId,
                ),
                const SizedBox(height: 14),
                Text(
                    (Platform.isAndroid
                        ? context.l10n.playNotice
                        : context.l10n.renewalNotice),
                    style: const TextStyle(
                        color: Colors.white70, fontSize: 12.5, height: 1.5)),
                const SizedBox(height: 14),
                if (premium.statusMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      premium.statusMessage!(context.l10n),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: CrystalInk.champagne,
                        fontSize: 11.5,
                        height: 1.4,
                      ),
                    ),
                  ),
                if (premium.isPremium)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      Platform.isAndroid
                          ? '${context.l10n.verifiedDevice} · $activePlanName'
                          : context.l10n
                              .verifiedPlanOnThisAccount(activePlanName),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: CrystalInk.blue,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                GlassContainer(
                  goldAccentBorder: true,
                  emeraldGlow: true,
                  borderRadius: 20,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  onTap: premium.isLoading ||
                          selectedPlanAlreadyActive ||
                          !canBuy
                      ? null
                      : () async {
                          final tier = _selectedTier;
                          if (tier == 'lifetime') {
                            final accepted = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                      scrollable: true,
                                      title: Text(ctx.l10n.lifetimeAccess),
                                      content:
                                          Text(ctx.l10n.lifetimeRenewalWarning),
                                      actions: [
                                        TextButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, false),
                                            child: Text(ctx.l10n.cancel)),
                                        FilledButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, true),
                                            child:
                                                Text(ctx.l10n.getHuzurPremium)),
                                      ],
                                    ));
                            if (accepted != true || !mounted) return;
                          }
                          if (premium.accountUid !=
                              ref.read(premiumServiceProvider).accountUid) {
                            return;
                          }
                          final link = ref.read(_purchaseLink).asData?.value;
                          await notifier.activatePlan(tier,
                              accountToken: link?.token, tokenOwner: link?.uid);
                        },
                  child: Center(
                    child: premium.isLoading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: CrystalInk.highlight,
                            ),
                          )
                        : Text(
                            !canBuy && !selectedPlanAlreadyActive
                                ? !premium.catalogLoading &&
                                        premium.storeProducts
                                            .containsKey(selectedStoreId)
                                    ? (Platform.isAndroid
                                        ? context.l10n.playUnavailable
                                        : context.l10n.appStoreUnavailable)
                                    : missingPrice
                                : premium.isPremium
                                    ? (selectedPlanAlreadyActive
                                        ? context.l10n.activeOnYourAccount
                                        : context.l10n.changePlan)
                                    : context.l10n.getHuzurPremium,
                            style: const TextStyle(
                              color: CrystalInk.highlight,
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 9),
                if (premium.isPremium) ...[
                  OutlinedButton.icon(
                    onPressed: premium.isLoading
                        ? null
                        : notifier.manageAppleSubscriptions,
                    icon: const Icon(Icons.settings_outlined),
                    label: Text(Platform.isAndroid
                        ? "Google Play"
                        : context.l10n.manageApplePlans),
                  ),
                  const SizedBox(height: 8),
                ],
                GlassContainer(
                  borderRadius: 16,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  onTap: premium.isLoading
                      ? null
                      : () => notifier.restorePurchases(),
                  child: Center(
                    child: Text(
                      context.l10n.restorePurchases,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: GlassContainer(
                        borderRadius: 14,
                        emeraldGlow: true,
                        padding: const EdgeInsets.symmetric(
                            vertical: 11, horizontal: 8),
                        onTap: () => _showLegalModal(context, isPrivacy: true),
                        child: Center(
                          child: Text(
                            context.l10n.privacyPolicy,
                            style: const TextStyle(
                                color: CrystalInk.champagne,
                                fontSize: 11,
                                fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: GlassContainer(
                        borderRadius: 14,
                        goldAccentBorder: true,
                        padding: const EdgeInsets.symmetric(
                            vertical: 11, horizontal: 8),
                        onTap: () => _showLegalModal(context, isPrivacy: false),
                        child: Center(
                          child: Text(
                            context.l10n.termsOfUse,
                            style: const TextStyle(
                                color: CrystalInk.highlight,
                                fontSize: 11,
                                fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                Text(
                  context.l10n.includedWithHuzurPremium,
                  style: const TextStyle(
                    color: CrystalInk.champagne,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.45,
                  ),
                ),
                const SizedBox(height: 10),
                _buildBenefitCard(
                  Icons.menu_book_rounded,
                  context.l10n.scripturesAndComparativeStudy,
                  context.l10n.exploreOldTestamentBooksNewTestament,
                ),
                _buildBenefitCard(
                  Icons.headphones_rounded,
                  context.l10n.unlimitedRecitation,
                  context.l10n.theFirstThreeListensAreFree,
                ),
                _buildBenefitCard(
                  Icons.public_rounded,
                  context.l10n.shareAPrayerShort,
                  context.l10n.premiumPrayerBenefit,
                ),
                _buildBenefitCard(
                  Icons.repeat_rounded,
                  context.l10n.personalDhikrCounters,
                  context.l10n.createThreeCustomCountersForFree,
                ),
                _buildBenefitCard(
                  Icons.school_rounded,
                  context.l10n.hifzProSmartCalendar,
                  context.l10n.scheduledReviewsBasedOnYourProgress,
                ),
                _buildBenefitCard(
                  Icons.insights_rounded,
                  context.l10n.dhikrProAdvancedStatistics,
                  context.l10n.reportsForAndDaysAndHistory,
                ),
                _buildBenefitCard(Icons.filter_vintage_outlined,
                    context.l10n.rewardTitle, context.l10n.rewardBenefit),
                const SizedBox(height: 18),
                Text(
                  context.l10n.freeForEveryone,
                  style: const TextStyle(
                    color: CrystalInk.blue,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.35,
                  ),
                ),
                const SizedBox(height: 10),
                _buildBenefitCard(
                  Icons.auto_stories_rounded,
                  context.l10n.huzurStoryStudio,
                  context.l10n.createSaveAndShareVersesAnd,
                ),
                _buildBenefitCard(
                  Icons.widgets_rounded,
                  context.l10n.lockScreenVerseWidget,
                  context.l10n.seeTheHourlyVerseOrA,
                ),
                _buildBenefitCard(
                  Icons.spa_rounded,
                  context.l10n.guideToTheNamesOfAllah,
                  context.l10n.exploreTheNamesOfAllahIn,
                ),
                const SizedBox(height: 14),
                Text(
                  context.l10n.readingAllSurahsPrayerTimesAnd,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: Colors.white54, fontSize: 10.5, height: 1.5),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeroPill(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: CrystalInk.highlight, size: 13),
          const SizedBox(width: 5),
          Flexible(
              child: Text(label,
                  style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700))),
        ],
      ),
    );
  }

  Widget _buildBenefitCard(IconData icon, String title, String description) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF0B1A29).withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 37,
            height: 37,
            decoration: BoxDecoration(
              color: CrystalInk.champagne.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: CrystalInk.champagne, size: 19),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 3),
                Text(description,
                    style: const TextStyle(
                        color: Colors.white60, fontSize: 10.8, height: 1.4)),
              ],
            ),
          ),
          const SizedBox(width: 7),
          const Icon(Icons.check_circle_rounded,
              color: Color(0xFF64D6B3), size: 17),
        ],
      ),
    );
  }

  Widget _buildPlanCard({
    required String id,
    required StoreKitPrice? product,
    required String title,
    required String price,
    required String subtitle,
    required String? badge,
    required bool active,
  }) {
    final isSelected = _selectedTier == id;
    final appleName = product?.displayName.trim() ?? '';
    final detail = product?.description.trim() ?? '';

    return GlassContainer(
      goldAccentBorder: isSelected,
      emeraldGlow: isSelected,
      borderRadius: 20,
      padding: const EdgeInsets.all(14),
      onTap: ref.read(premiumServiceProvider).isLoading
          ? null
          : () {
              HapticFeedback.selectionClick();
              setState(() => _selectedTier = id);
            },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(
                isSelected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: isSelected ? CrystalInk.highlight : Colors.white54,
                size: 20),
            const Spacer(),
            if (active)
              Flexible(
                  child: Text(context.l10n.activeOnYourAccount,
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                          color: CrystalInk.blue,
                          fontSize: 11,
                          fontWeight: FontWeight.w700))),
          ]),
          const SizedBox(height: 8),
          if (badge != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 3,
              ),
              decoration: BoxDecoration(
                color: CrystalInk.highlight.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: CrystalInk.highlight,
                  width: 0.8,
                ),
              ),
              child: Text(
                badge,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: CrystalInk.highlight,
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                appleName.isEmpty ? title : appleName,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                price,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: CrystalInk.champagne,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (detail.isNotEmpty && detail != subtitle && detail != appleName)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(detail,
                  style: const TextStyle(fontSize: 12, color: Colors.white70)),
            ),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 12,
              color: Colors.white70,
            ),
          ),
        ],
      ),
    );
  }

  void _showLegalModal(
    BuildContext context, {
    required bool isPrivacy,
  }) {
    final url = isPrivacy ? _privacyUrl : _eulaUrl;

    final title = isPrivacy
        ? context.l10n.privacyPolicyShort
        : context.l10n.termsOfUseAndLicenseEula;

    final body =
        isPrivacy ? context.l10n.privacySummary : context.l10n.termsSummary;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => GlassContainer(
        borderRadius: 30,
        enableBlur: true,
        goldAccentBorder: !isPrivacy,
        emeraldGlow: isPrivacy,
        padding: const EdgeInsets.all(22),
        child: SafeArea(
            top: false,
            child: SingleChildScrollView(
                child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    BespokeVectorIcon(
                      type: isPrivacy
                          ? BespokeIconType.lockShield
                          : BespokeIconType.sacredScroll,
                      color: isPrivacy
                          ? CrystalInk.champagne
                          : CrystalInk.highlight,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.bold,
                          color: CrystalInk.highlight,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  body,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 16),
                Center(
                  child: FilledButton.tonalIcon(
                    icon: const Icon(Icons.article_outlined),
                    label: Text(ctx.l10n.fullLegalText),
                    onPressed: () => Navigator.of(ctx).push(
                        MaterialPageRoute<void>(
                            builder: (_) => LegalDocument(privacy: isPrivacy))),
                  ),
                ),
                const SizedBox(height: 8),
                GlassContainer(
                  borderRadius: 14,
                  emeraldGlow: true,
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  onTap: () => _openOfficialUrl(ctx, url),
                  child: Center(
                    child: Text(
                      context.l10n.openOfficialDocumentInSafari,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                        color: CrystalInk.champagne,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                GlassContainer(
                  borderRadius: 14,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  onTap: () => Navigator.pop(ctx),
                  child: Center(
                    child: Text(
                      context.l10n.closeLabel,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ),
              ],
            ))),
      ),
    );
  }
}
