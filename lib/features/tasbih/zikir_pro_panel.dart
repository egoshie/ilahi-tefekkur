import 'package:material_ui/material_ui.dart';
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
          const Row(
            children: [
              Icon(Icons.insights_rounded, color: Color(0xFFFFD77A), size: 18),
              SizedBox(width: 7),
              Expanded(
                child: Text(
                  'Zikir Pro • İstatistikler',
                  style: TextStyle(
                    color: Color(0xFFFFD77A),
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          if (premium.isLoading)
            const Text('Premium erişimi kontrol ediliyor…',
                style: TextStyle(color: Colors.white60, fontSize: 10.5))
          else if (!premium.isPremium) ...[
            const Text(
              '7 ve 30 günlük zikir raporları, günlük hedefler ve sayaç bazlı geçmiş.',
              style: TextStyle(
                  color: Colors.white70, fontSize: 10.5, height: 1.35),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => LiquidGlassPaywallSheet.show(context),
                child: const Text('Huzur Özel’i keşfet'),
              ),
            ),
          ] else if (analytics.isLoading)
            const LinearProgressIndicator(minHeight: 2)
          else ...[
            Row(
              children: [
                _Metric(
                    value: '${analytics.totalForDays(7)}', label: 'Son 7 gün'),
                const SizedBox(width: 8),
                _Metric(
                    value: '${analytics.totalForDays(30)}',
                    label: 'Son 30 gün'),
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
                              color: const Color(0xFFFFA21A).withValues(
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
            const Text(
              'Geçmiş, 17.6 sürümünden itibaren bu cihazda kaydedilir.',
              style: TextStyle(color: Colors.white38, fontSize: 9),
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
