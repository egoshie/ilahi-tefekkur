import '../world/dua_community_screen.dart';
import '../profile/profile_screen.dart';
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
      final notifier=ref.read(premiumServiceProvider.notifier);
      notifier.reloadCatalog();
      if(Platform.isIOS) notifier.retryInterruptedPurchase();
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
      if (page.statusCode != 200 || !page.body.contains('1.0.0+208')) {
        throw StateError('Use release document');
      }
      final opened = await _nativeChannel.invokeMethod<bool>(
        'openExternalUrl',
        {'url': '$url#${sheet.l10n.localeName}'},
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

    final activePlanName = premium.isDeveloper
        ? context.l10n.developerBadge
        : premium.activePlanId == PremiumServiceNotifier.kMonthlyId
            ? context.l10n.monthlyHuzurPlan
            : premium.activePlanId == PremiumServiceNotifier.kAnnualId
                ? context.l10n.annualHuzurPlan
                : premium.activePlanId == PremiumServiceNotifier.kLifetimeId
                    ? context.l10n.lifetimeAccess
                    : context.l10n.premiumName;

    final t = context.l10n;
    final lifetime = premium.isPremium &&
        premium.activePlanId == PremiumServiceNotifier.kLifetimeId;
    final message = premium.statusMessage?.call(t);
    final plans = <Widget>[
      if (!premium.catalogLoading &&
          (!premium.storeAvailable || premium.storeProducts.length < 3)) ...[
        Text(
          premium.storeProducts.length == 3
              ? context.l10n.purchasesRestricted
              : offer.regionLabel.isEmpty
                  ? (Platform.isAndroid
                      ? context.l10n.playUnavailable
                      : context.l10n.couldNotLoadAppStoreProducts)
                  : context.l10n.catalogRegionUnavailable(offer.regionLabel),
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
        product: premium.storeProducts[PremiumServiceNotifier.kMonthlyId],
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
        product: premium.storeProducts[PremiumServiceNotifier.kAnnualId],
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
        product: premium.storeProducts[PremiumServiceNotifier.kLifetimeId],
        title: context.l10n.lifetimeAccess,
        price: offer.lifetimePrice ?? missingPrice,
        subtitle: context.l10n.onePaymentLifetimeAccess,
        badge: context.l10n.oneTime,
        active: premium.isPremium &&
            premium.activePlanId == PremiumServiceNotifier.kLifetimeId,
      ),
      const SizedBox(height: 14),
      Text(
          (Platform.isAndroid
              ? context.l10n.playNotice
              : context.l10n.renewalNotice),
          style: const TextStyle(
              color: Colors.white70, fontSize: 12.5, height: 1.5)),
      const SizedBox(height: 14),
    ];
    Widget heading(String label) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 10),
        child: Text(label,
            style: const TextStyle(
                color: CrystalInk.champagne,
                fontWeight: FontWeight.w700,
                fontSize: 16)));
    return DraggableScrollableSheet(
        initialChildSize: .94,
        minChildSize: .66,
        maxChildSize: .99,
        builder: (context, scrollController) => DecoratedBox(
            decoration: const BoxDecoration(
                color: Color(0xea0b101b),
                borderRadius: BorderRadius.vertical(top: Radius.circular(34))),
            child: GlassContainer(
                borderRadius: 32,
                enableBlur: true,
                blurSigma: 16,
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
                child: SafeArea(
                    top: false,
                    child: Column(children: [
                      Container(
                          width: 34,
                          height: 4,
                          decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(9),
                              color: Colors.white30)),
                      Row(children: [
                        const Icon(Icons.auto_awesome_outlined,
                            color: CrystalInk.champagne, size: 21),
                        const SizedBox(width: 10),
                        Expanded(
                            child: Text(t.premiumName,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 22,
                                    color: Color(0xfffaf3e9)))),
                        CloseButton(
                            onPressed: () => Navigator.of(context).maybePop())
                      ]),
                      Expanded(
                          child: ListView(
                              controller: scrollController,
                              padding: const EdgeInsets.only(bottom: 28),
                              children: [
                            if (premium.isPremium) ...[
                              const SizedBox(height: 12),
                              Semantics(
                                  header: true,
                                  child: Text(activePlanName,
                                      style: const TextStyle(
                                          fontSize: 24,
                                          fontWeight: FontWeight.w600,
                                          height: 1.2,
                                          color: CrystalInk.champagne))),
                              const SizedBox(height: 5),
                              Text(
                                  premium.isDeveloper
                                      ? t.developerBenefits
                                      : Platform.isAndroid
                                      ? t.verifiedPlanOnThisAccount(
                                          activePlanName)
                                      : t.verifiedDevice,
                                  style: const TextStyle(
                                      color: Colors.white70, height: 1.45)),
                            ] else
                              Text(t.paywallIntro,
                                  style: const TextStyle(
                                      color: Colors.white70, height: 1.5)),
                            if (message != null)
                              Padding(
                                  padding: const EdgeInsets.only(top: 14),
                                  child: Semantics(
                                      liveRegion: true,
                                      child: Text(message,
                                          style: const TextStyle(
                                              height: 1.5,
                                              color: CrystalInk.champagne)))),
                            if (!lifetime && !premium.isDeveloper) ...[
                              heading(t.chooseYourPlan),
                              ...plans,
                              FilledButton(
                                  style: FilledButton.styleFrom(
                                      minimumSize: const Size(44, 52),
                                      backgroundColor: CrystalInk.champagne,
                                      foregroundColor: CrystalInk.night),
                                  onPressed: premium.isLoading ||
                                          selectedPlanAlreadyActive ||
                                          !canBuy
                                      ? null
                                      : () async {
                                          final tier = _selectedTier;
                                          if (tier == 'lifetime') {
                                            final accepted = await showDialog<
                                                    bool>(
                                                context: context,
                                                builder: (ctx) => AlertDialog(
                                                      scrollable: true,
                                                      title: Text(ctx
                                                          .l10n.lifetimeAccess),
                                                      content: Text(ctx.l10n
                                                          .lifetimeRenewalWarning),
                                                      actions: [
                                                        TextButton(
                                                            onPressed: () =>
                                                                Navigator.pop(
                                                                    ctx, false),
                                                            child: Text(ctx
                                                                .l10n.cancel)),
                                                        FilledButton(
                                                            onPressed: () =>
                                                                Navigator.pop(
                                                                    ctx, true),
                                                            child: Text(ctx.l10n
                                                                .getHuzurPremium)),
                                                      ],
                                                    ));
                                            if (accepted != true || !mounted) {
                                              return;
                                            }
                                          }
                                          if (premium.accountUid !=
                                              ref
                                                  .read(premiumServiceProvider)
                                                  .accountUid) {
                                            return;
                                          }
                                          final link = ref
                                              .read(_purchaseLink)
                                              .asData
                                              ?.value;
                                          await notifier.activatePlan(tier,
                                              accountToken: link?.token,
                                              tokenOwner: link?.uid);
                                        },
                                  child: Text(
                                      premium.isLoading
                                          ? t.checkingShort
                                          : selectedPlanAlreadyActive
                                              ? activePlanName
                                              : !canBuy
                                                  ? missingPrice
                                                  : premium.isPremium
                                                      ? t.changePlan
                                                      : t.getHuzurPremium,
                                      textAlign: TextAlign.center))
                            ],
                            const SizedBox(height: 12),
                            Wrap(
                                alignment: WrapAlignment.center,
                                spacing: 10,
                                children: [
                                  TextButton(
                                      onPressed: premium.isLoading
                                          ? null
                                          : () => notifier.restorePurchases(),
                                      child: Text(t.restorePurchases)),
                                  if (premium.accountUid != null)
                                    TextButton(
                                        onPressed: premium.isLoading
                                            ? null
                                            : () => Navigator.of(context).push(
                                                MaterialPageRoute<void>(
                                                    builder: (_) => Scaffold(
                                                        backgroundColor:
                                                            CrystalInk.night,
                                                        appBar: AppBar(
                                                            title: Text(t
                                                                .purchaseSupport)),
                                                        body: ProfileScreen(
                                                            supportFor: premium
                                                                .accountUid)))),
                                        child: Text(t.purchaseSupport)),
                                  if (premium.isPremium)
                                    TextButton(
                                        onPressed: premium.isLoading
                                            ? null
                                            : notifier.manageAppleSubscriptions,
                                        child: Text(Platform.isAndroid
                                            ? 'Google Play'
                                            : t.manageApplePlans))
                                ]),
                            heading(t.freeForEveryone),
                            GlassContainer(
                                borderRadius: 23,
                                goldAccentBorder: true,
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Row(children: [
                                        const Icon(
                                            Icons.volunteer_activism_outlined,
                                            color: CrystalInk.champagne),
                                        const SizedBox(width: 10),
                                        Expanded(
                                            child: Text(t.shareAPrayerShort,
                                                style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 18,
                                                    fontWeight:
                                                        FontWeight.bold)))
                                      ]),
                                      const SizedBox(height: 10),
                                      Text(t.ameenIsFreePostingRequiresHuzur,
                                          style: const TextStyle(
                                              color: Colors.white,
                                              height: 1.45)),
                                      const SizedBox(height: 6),
                                      Text(t.shareSeparate,
                                          style: const TextStyle(
                                              color: Colors.white70,
                                              height: 1.4)),
                                      const SizedBox(height: 12),
                                      OutlinedButton.icon(
                                          onPressed: () => Navigator.of(context)
                                              .push(MaterialPageRoute<void>(
                                                  builder: (_) =>
                                                      const DuaCommunityScreen())),
                                          icon: const Icon(Icons.arrow_forward),
                                          label: Text(t.shareAPrayerShort))
                                    ])),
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
                            heading(t.includedWithHuzurPremium),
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
                            _buildBenefitCard(
                                Icons.filter_vintage_outlined,
                                context.l10n.rewardTitle,
                                context.l10n.rewardBenefit),
                            if (lifetime) ...[heading(t.catalogOnly), ...plans],
                            const Divider(),
                            Wrap(alignment: WrapAlignment.center, children: [
                              TextButton(
                                  onPressed: () =>
                                      _showLegalModal(context, isPrivacy: true),
                                  child: Text(t.privacyPolicy)),
                              TextButton(
                                  onPressed: () => _showLegalModal(context,
                                      isPrivacy: false),
                                  child: Text(t.termsOfUse)),
                            ])
                          ]))
                    ])))));
  }

  Widget _buildBenefitCard(IconData icon, String title, String description) =>
      Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 20, color: CrystalInk.champagne),
            const SizedBox(width: 12),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(title,
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text(description,
                      style: const TextStyle(
                          color: Colors.white70, height: 1.45, fontSize: 13))
                ]))
          ]));

  Widget _buildPlanCard(
      {required String id,
      required StoreKitPrice? product,
      required String title,
      required String price,
      required String subtitle,
      required String? badge,
      required bool active}) {
    final store = ref.watch(premiumServiceProvider);
    final readOnly = store.isPremium &&
        store.activePlanId == PremiumServiceNotifier.kLifetimeId;
    final selected = readOnly ? active : _selectedTier == id;
    final name = product?.displayName.trim() ?? '';
    final detail = product?.description.trim() ?? '';
    return Semantics(
        selected: selected,
        button: !readOnly,
        child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            decoration: BoxDecoration(
                color: selected
                    ? const Color(0x25f2dabc)
                    : const Color(0x0affffff),
                borderRadius: BorderRadius.circular(19),
                border: Border.all(
                    color: selected ? CrystalInk.champagne : Colors.white10)),
            child: Material(
                color: Colors.transparent,
                child: InkWell(
                    borderRadius: BorderRadius.circular(19),
                    onTap: readOnly || store.isLoading
                        ? null
                        : () {
                            HapticFeedback.selectionClick();
                            setState(() => _selectedTier = id);
                          },
                    child: Padding(
                        padding: const EdgeInsets.all(13),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(children: [
                                if (!readOnly) ...[
                                  Icon(
                                      selected
                                          ? Icons.radio_button_checked
                                          : Icons.radio_button_off,
                                      size: 19,
                                      color: selected
                                          ? CrystalInk.champagne
                                          : Colors.white54),
                                  const SizedBox(width: 10)
                                ],
                                Expanded(
                                    child: Text(name.isEmpty ? title : name,
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w600,
                                            fontSize: 15)))
                              ]),
                              const SizedBox(height: 6),
                              Text(price,
                                  style: const TextStyle(
                                      color: CrystalInk.champagne,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 18)),
                              if (active)
                                Text(context.l10n.verifiedDevice,
                                    style: const TextStyle(
                                        color: CrystalInk.champagne)),
                              Text(detail.isEmpty ? subtitle : detail,
                                  style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12.5,
                                      height: 1.35)),
                              if (detail.isNotEmpty && detail != subtitle)
                                Text(subtitle,
                                    style: const TextStyle(
                                        color: Colors.white70, fontSize: 12.5))
                            ]))))));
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
