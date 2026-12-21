import '../../core/theme/crystal_ink.dart';
import '../../l10n/language.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/hifz_progress_service.dart';
import '../../core/services/pricing_and_premium_service.dart';
import '../../core/theme/glass_container.dart';
import '../paywall/liquid_glass_paywall.dart';

class HifzProPanel extends ConsumerWidget {
  const HifzProPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final premium = ref.watch(premiumServiceProvider);
    final progress = ref.watch(hifzProgressProvider);
    final dueKeys = progress.dueReviewKeys;

    return GlassContainer(
      borderRadius: 22,
      goldAccentBorder: true,
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome_rounded,
                  color: CrystalInk.champagne, size: 19),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.l10n.hifzProSmartReviewCalendar,
                  style: const TextStyle(
                    color: CrystalInk.champagne,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (premium.isPremium)
                const Icon(Icons.verified_rounded,
                    color: CrystalInk.blue, size: 17),
            ],
          ),
          const SizedBox(height: 6),
          if (premium.isLoading)
            Text(context.l10n.checkingPremiumAccessShort,
                style: const TextStyle(color: Colors.white60, fontSize: 11))
          else if (!premium.isPremium) ...[
            Text(
              context.l10n.reviewsAfterAndDaysBasedOn,
              style: const TextStyle(
                  color: Colors.white70, fontSize: 11, height: 1.4),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: () => LiquidGlassPaywallSheet.show(context),
                child: Text(context.l10n.exploreHuzurPremium),
              ),
            ),
          ] else ...[
            Row(
              children: [
                _Metric(
                    value: '${progress.totalMemorized}',
                    label: context.l10n.memorized),
                const SizedBox(width: 8),
                _Metric(
                    value: '${dueKeys.length}',
                    label: context.l10n.timeToReview),
              ],
            ),
            const SizedBox(height: 9),
            if (dueKeys.isEmpty)
              Text(
                context.l10n.noReviewsDueTodayMarkYour,
                style: const TextStyle(
                    color: Colors.white60, fontSize: 11, height: 1.4),
              )
            else ...[
              for (final key in dueKeys.take(4))
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.l10n.surahVerse(
                              key.split(':').first, key.split(':').last),
                          style: const TextStyle(
                              color: Colors.white, fontSize: 11.5),
                        ),
                      ),
                      TextButton(
                        onPressed: () => ref
                            .read(hifzProgressProvider.notifier)
                            .reviewVerseByKey(key),
                        child: Text(context.l10n.reviewed),
                      ),
                    ],
                  ),
                ),
              if (dueKeys.length > 4)
                Text(
                  context.l10n.moreVerses(dueKeys.length - 4),
                  style: const TextStyle(color: Colors.white54, fontSize: 10),
                ),
            ],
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
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.055),
          borderRadius: BorderRadius.circular(13),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value,
                style: const TextStyle(
                    color: CrystalInk.champagne,
                    fontSize: 19,
                    fontWeight: FontWeight.w900)),
            Text(label,
                style: const TextStyle(color: Colors.white60, fontSize: 10)),
          ],
        ),
      ),
    );
  }
}
