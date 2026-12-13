import '../../l10n/language.dart';
import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/services/pricing_and_premium_service.dart';
import '../../core/theme/glass_container.dart';
import '../../core/theme/liquid_glass_theme.dart';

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

  Future<void> _openOfficialUrl(String url) async {
    HapticFeedback.selectionClick();
    try {
      await _nativeChannel.invokeMethod(
        'openExternalUrl',
        {'url': url},
      );
    } catch (error) {
      debugPrint('Open official page: ${error.runtimeType}');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(context.l10n.couldNotCompleteThisActionTry)));
      }
    }
  }

  // HUZUR_17_3_PAYWALL
  @override
  Widget build(BuildContext context) {
    final premium = ref.watch(premiumServiceProvider);
    final notifier = ref.read(premiumServiceProvider.notifier);
    final offer = premium.regionalOffer;
    final missingPrice = premium.isLoading && !premium.storeAvailable
        ? context.l10n.loadingPrice
        : context.l10n.storePriceUnavailable;

    final selectedStoreId = _selectedTier == 'monthly'
        ? PremiumServiceNotifier.kMonthlyId
        : _selectedTier == 'annual'
            ? PremiumServiceNotifier.kAnnualId
            : PremiumServiceNotifier.kLifetimeId;

    final selectedPlanAlreadyActive = premium.isPremium &&
        (premium.activePlanId == selectedStoreId ||
            premium.activePlanId == PremiumServiceNotifier.kLifetimeId ||
            premium.activePlanId == 'verified');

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
                        Color(0xFF153B3B),
                        Color(0xFF0A1D2A),
                        Color(0xFF211A12),
                      ],
                    ),
                    border: Border.all(
                      color: const Color(0xFFFFD98A).withValues(alpha: 0.38),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF16A58B).withValues(alpha: 0.12),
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
                              color: const Color(0xFFFFE082)
                                  .withValues(alpha: 0.13),
                              borderRadius: BorderRadius.circular(15),
                              border: Border.all(
                                color: const Color(0xFFFFE082)
                                    .withValues(alpha: 0.36),
                              ),
                            ),
                            child: const Icon(
                              Icons.auto_awesome_rounded,
                              color: Color(0xFFFFE082),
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
                                    color: Color(0xFFFFE082),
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
                                    fontSize: 19,
                                    fontWeight: FontWeight.w900,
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
                          _buildHeroPill(Icons.lock_rounded,
                              context.l10n.securePaymentViaApple),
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
                      color: const Color(0xFFFFD98A).withValues(alpha: 0.22),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.auto_awesome,
                          color: Color(0xFFFFD77A), size: 25),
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
                          color: Color(0xFF63D6B4), size: 20),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                Text(
                  context.l10n.includedWithHuzurPremium,
                  style: const TextStyle(
                    color: Color(0xFFFFD77A),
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
                const SizedBox(height: 18),
                Text(
                  context.l10n.freeForEveryone,
                  style: const TextStyle(
                    color: Color(0xFF8EDFCB),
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
                const SizedBox(height: 18),
                Text(
                  context.l10n.chooseYourPlan,
                  style: const TextStyle(
                    color: Color(0xFFFFD77A),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.45,
                  ),
                ),
                const SizedBox(height: 10),
                _buildPlanCard(
                  id: 'monthly',
                  title: context.l10n.monthlyHuzurPremium,
                  price: offer.monthlyPrice ?? missingPrice,
                  subtitle: context.l10n.renewsMonthlyManageAnytime,
                  badge: null,
                ),
                const SizedBox(height: 9),
                _buildPlanCard(
                  id: 'annual',
                  title: context.l10n.annualHuzurPremium,
                  price: offer.annualPrice ?? missingPrice,
                  subtitle: context.l10n.annualSubscriptionManagedInTheApp,
                  badge: context.l10n.recommended,
                ),
                const SizedBox(height: 9),
                _buildPlanCard(
                  id: 'lifetime',
                  title: context.l10n.lifetimeAccess,
                  price: offer.lifetimePrice ?? missingPrice,
                  subtitle: context.l10n.onePaymentLifetimeAccess,
                  badge: context.l10n.oneTime,
                ),
                const SizedBox(height: 14),
                if (premium.statusMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      premium.statusMessage!(context.l10n),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFFFD77A),
                        fontSize: 11.5,
                        height: 1.4,
                      ),
                    ),
                  ),
                if (premium.isPremium)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      context.l10n.verifiedPlanOnThisAccount(activePlanName),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF70DDB9),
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
                  onTap: premium.isLoading
                      ? null
                      : () async {
                          if (!selectedPlanAlreadyActive) {
                            await notifier.activatePlan(_selectedTier);
                          }
                        },
                  child: Center(
                    child: premium.isLoading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Color(0xFFFFE082),
                            ),
                          )
                        : Text(
                            premium.isPremium
                                ? (selectedPlanAlreadyActive
                                    ? context.l10n.activeOnYourAccount
                                    : context.l10n.changePlan)
                                : context.l10n.getHuzurPremium,
                            style: const TextStyle(
                              color: Color(0xFFFFE082),
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 9),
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
                                color: Color(0xFFFFD77A),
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
                                color: Color(0xFFFFE082),
                                fontSize: 11,
                                fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ),
                  ],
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
          Icon(icon, color: const Color(0xFFFFE082), size: 13),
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
              color: const Color(0xFFFFD77A).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: const Color(0xFFFFD77A), size: 19),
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
    required String title,
    required String price,
    required String subtitle,
    required String? badge,
  }) {
    final isSelected = _selectedTier == id;

    return GlassContainer(
      goldAccentBorder: isSelected,
      emeraldGlow: isSelected,
      borderRadius: 20,
      padding: const EdgeInsets.all(14),
      onTap: () => setState(() => _selectedTier = id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (badge != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 3,
              ),
              decoration: BoxDecoration(
                color: const Color(0xFFFFE082).withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: const Color(0xFFFFE082),
                  width: 0.8,
                ),
              ),
              child: Text(
                badge,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFFFE082),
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
                title,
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
                  color: Color(0xFFFFA21A),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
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
                          ? const Color(0xFFFFA21A)
                          : const Color(0xFFFFE082),
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFFFE082),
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
                GlassContainer(
                  borderRadius: 14,
                  emeraldGlow: true,
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  onTap: () => _openOfficialUrl(url),
                  child: Center(
                    child: Text(
                      context.l10n.openOfficialDocumentInSafari,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                        color: Color(0xFFFFA21A),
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

// ============================================================
// ÖZEL SVG / VEKTÖR ÇİZİMLERİ ( PARLAYAN YILDIZ &  HİLAL AMBLEMİ)
// ============================================================

class HuzurGlowingStarSvg extends StatelessWidget {
  final double size;
  const HuzurGlowingStarSvg({super.key, this.size = 18});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _GlowingStarSvgPainter(),
      ),
    );
  }
}

class _GlowingStarSvgPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerRadius = size.width * 0.48;
    final innerRadius = size.width * 0.19;

    final glowPaint = Paint()
      ..color = const Color(0xFFFFE082).withValues(alpha: 0.38)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    canvas.drawCircle(center, outerRadius * 0.75, glowPaint);

    final path = Path();
    const int points = 5;
    for (int i = 0; i < points * 2; i++) {
      final radius = i.isEven ? outerRadius : innerRadius;
      final angle = (i * pi / points) - (pi / 2);
      final x = center.dx + cos(angle) * radius;
      final y = center.dy + sin(angle) * radius;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();

    final fillPaint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFFFF59D), Color(0xFFFFCA28), Color(0xFFFFB300)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(Rect.fromCircle(center: center, radius: outerRadius));

    final borderPaint = Paint()
      ..color = const Color(0xFFFFA21A).withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;

    canvas.drawPath(path, fillPaint);
    canvas.drawPath(path, borderPaint);

    final sparkPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.9)
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(
      Offset(center.dx - outerRadius * 0.15, center.dy - outerRadius * 0.15),
      size.width * 0.06,
      sparkPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class HuzurCrescentEmblemSvg extends StatelessWidget {
  final double size;
  const HuzurCrescentEmblemSvg({super.key, this.size = 24});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _CrescentEmblemPainter(),
      ),
    );
  }
}

class _CrescentEmblemPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.42;

    final glowPaint = Paint()
      ..color = const Color(0xFFFFA21A).withValues(alpha: 0.25)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    canvas.drawCircle(center, r, glowPaint);

    final outerCircle = Path()
      ..addOval(Rect.fromCircle(center: center, radius: r));
    final innerCircle = Path()
      ..addOval(
        Rect.fromCircle(
          center: Offset(center.dx + r * 0.34, center.dy - r * 0.12),
          radius: r * 0.82,
        ),
      );

    final crescentPath =
        Path.combine(PathOperation.difference, outerCircle, innerCircle);

    final paint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFFFE082), Color(0xFFFFA21A)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(Rect.fromCircle(center: center, radius: r));

    canvas.drawPath(crescentPath, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class HuzurDeveloperSvgBadge extends StatelessWidget {
  final double fontSize;
  const HuzurDeveloperSvgBadge({super.key, this.fontSize = 11.5});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const HuzurCrescentEmblemSvg(size: 16),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            context.l10n.huzurTeam,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: const Color(0xFFFFE082),
              fontSize: fontSize,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.2,
            ),
          ),
        ),
        const SizedBox(width: 5),
        const HuzurGlowingStarSvg(size: 15),
      ],
    );
  }
}

// ============================================================
// HUZUR UYGULAMA İÇİ CANLI DESTEK BUTONU

// HUZUR DEVELOPER STORY - TETİKLEYİCİ BUTON
// ============================================================

class HuzurDeveloperStoryButton extends StatelessWidget {
  const HuzurDeveloperStoryButton({super.key});

  @override
  Widget build(BuildContext context) {
    return GlassContainer(
      borderRadius: 20,
      emeraldGlow: true,
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 14,
      ),
      onTap: () => showHuzurDeveloperStoryModal(context),
      child: Row(
        children: [
          const Icon(
            Icons.auto_stories_rounded,
            color: Color(0xFFFFA21A),
            size: 23,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.l10n.theStoryOfHuzur,
                  style: const TextStyle(
                    color: Color(0xFFFFA21A),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  context.l10n.discoverTheIdeasAndWorkBehind,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11.5,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(
            Icons.arrow_forward_ios_rounded,
            color: Color(0xFFFFA21A),
            size: 15,
          ),
        ],
      ),
    );
  }
}

// ============================================================
// HUZUR DEVELOPER STORY - LIQUID GLASS MODAL
// ============================================================

Future<void> showHuzurDeveloperStoryModal(
  BuildContext context,
) async {
  HapticFeedback.selectionClick();

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black54,
    builder: (sheetContext) {
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.90,
        minChildSize: 0.58,
        maxChildSize: 0.96,
        builder: (sheetContext, scrollController) {
          return GlassContainer(
            borderRadius: 32,
            enableBlur: true,
            blurSigma: 26,
            goldAccentBorder: true,
            padding: const EdgeInsets.fromLTRB(
              20,
              14,
              20,
              18,
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.max,
                children: [
                  Center(
                    child: Container(
                      width: 46,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.38),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      const HuzurCrescentEmblemSvg(size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          appText.theStoryOfHuzur,
                          style: const TextStyle(
                            color: Color(0xFFFFE082),
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const HuzurGlowingStarSvg(size: 18),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      appText.theWorkFaithAndJourneyBehind,
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 11.5,
                        height: 1.35,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: ListView(
                      controller: scrollController,
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.only(
                        top: 5,
                        bottom: 14,
                      ),
                      children: [
                        Text.rich(
                          _huzurDeveloperStoryText(),
                          textAlign: TextAlign.start,
                        ),
                        const SizedBox(height: 22),
                        const SizedBox(height: 10),
                        GlassContainer(
                          borderRadius: 16,
                          emeraldGlow: true,
                          padding: const EdgeInsets.symmetric(
                            vertical: 13,
                          ),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            Navigator.of(sheetContext).pop();
                          },
                          child: Center(
                            child: Text(
                              appText.closeLabel,
                              style: const TextStyle(
                                color: Color(0xFFFFA21A),
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

// ============================================================
// HUZUR DEVELOPER STORY - RENKLİ TEXTSPAN GÖVDESİ
// ============================================================

TextSpan _huzurDeveloperStoryText() {
  const base = TextStyle(
    color: Color(0xFFE8EAF0),
    fontSize: 13.2,
    height: 1.72,
    letterSpacing: 0.08,
  );

  const emerald = TextStyle(
    color: Color(0xFFFFA21A),
    fontWeight: FontWeight.w700,
  );

  const signature = TextStyle(
    color: Color(0xFFFFE082),
    fontSize: 14,
    height: 1.7,
    fontWeight: FontWeight.w800,
    letterSpacing: 0.15,
  );

  return TextSpan(
    style: base,
    children: [
      TextSpan(
        text: appText.huzurIsADigitalCompanionThat,
      ),
      const TextSpan(text: '\n\n'),
      TextSpan(
        text: appText.atTheHeartOfHuzurAre,
      ),
      TextSpan(
        text: appText.simplicityPrivacyAndCalm,
        style: emerald,
      ),
      TextSpan(
        text: appText.youControlHowYouUseThe,
      ),
      const TextSpan(text: '\n\n'),
      TextSpan(
        text: appText.huzurBringsTogetherQuranRecitationPrayer,
      ),
      const TextSpan(text: '\n\n'),
      TextSpan(
        text: appText.weValueReadableTextAccessibilityAnd,
      ),
      const TextSpan(text: '\n\n'),
      TextSpan(
        text: appText.thankYouForSupportingHuzurAnd,
      ),
      const TextSpan(text: '\n\n'),
      TextSpan(
        text: appText.huzurTeam,
        style: signature,
      ),
    ],
  );
}
