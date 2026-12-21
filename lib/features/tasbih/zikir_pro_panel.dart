import '../../core/theme/crystal_ink.dart';
import '../../l10n/language.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/pricing_and_premium_service.dart';
import '../../core/services/zikir_pro_analytics_service.dart';
import '../../core/theme/glass_container.dart';
import '../paywall/liquid_glass_paywall.dart';

class ZikirProPanel extends ConsumerWidget {
  const ZikirProPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final premium = ref.watch(premiumServiceProvider);
    final analytics = ref.watch(zikirProAnalyticsProvider);

    return GlassContainer(
      borderRadius: 20,
      emeraldGlow: true,
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.insights_rounded,
                  color: CrystalInk.champagne, size: 18),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  context.l10n.dhikrProStatistics,
                  style: const TextStyle(
                    color: CrystalInk.champagne,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          if (premium.isLoading)
            Text(context.l10n.checkingPremiumAccessShort,
                style: const TextStyle(color: Colors.white60, fontSize: 10.5))
          else if (!premium.isPremium) ...[
            Text(
              context.l10n.reportsForAndDaysDailyGoals,
              style: const TextStyle(
                  color: Colors.white70, fontSize: 10.5, height: 1.35),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: () => LiquidGlassPaywallSheet.show(context),
                child: Text(context.l10n.exploreHuzurPremium),
              ),
            ),
          ] else if (analytics.isLoading)
            const LinearProgressIndicator(minHeight: 2)
          else ...[
            Row(
              children: [
                _Metric(
                    value: '${analytics.totalForDays(7)}',
                    label: context.l10n.lastDays),
                const SizedBox(width: 8),
                _Metric(
                    value: '${analytics.totalForDays(30)}',
                    label: context.l10n.lastDaysShort),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final count in analytics.lastSevenDays)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Column(
                        children: [
                          Text('$count',
                              style: const TextStyle(
                                  color: Colors.white54, fontSize: 8)),
                          const SizedBox(height: 3),
                          Container(
                            height: count == 0
                                ? 3
                                : 4 +
                                    (count /
                                            analytics.lastSevenDays.fold<int>(
                                                1,
                                                (value, item) => item > value
                                                    ? item
                                                    : value)) *
                                        18,
                            decoration: BoxDecoration(
                              color: CrystalInk.champagne.withValues(
                                alpha: count == 0 ? 0.12 : 0.70,
                              ),
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              context.l10n.historyIsSavedOnThisDevice,
              style: const TextStyle(color: Colors.white38, fontSize: 9),
            ),
          ],
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  final String value;
  final String label;
  const _Metric({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w900)),
            Text(label,
                style: const TextStyle(color: Colors.white60, fontSize: 9)),
          ],
        ),
      ),
    );
  }
}
