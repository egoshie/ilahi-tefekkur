import 'package:material_ui/material_ui.dart';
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
                  color: Color(0xFFFFD77A), size: 19),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Hıfz Pro • Akıllı Ezber Takvimi',
                  style: TextStyle(
                    color: Color(0xFFFFD77A),
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (premium.isPremium)
                const Icon(Icons.verified_rounded,
                    color: Color(0xFF63D6B4), size: 17),
            ],
          ),
          const SizedBox(height: 6),
          if (premium.isLoading)
            const Text('Premium erişimi kontrol ediliyor…',
                style: TextStyle(color: Colors.white60, fontSize: 11))
          else if (!premium.isPremium) ...[
            const Text(
              'Ezber durumuna göre 1, 3 ve 7 günlük tekrar planı ve günlük tekrar listesi.',
              style:
                  TextStyle(color: Colors.white70, fontSize: 11, height: 1.4),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => LiquidGlassPaywallSheet.show(context),
                child: const Text('Huzur Özel’i keşfet'),
              ),
            ),
          ] else ...[
            Row(
              children: [
                _Metric(
                    value: '${progress.totalMemorized}', label: 'Ezberlendi'),
                const SizedBox(width: 8),
                _Metric(value: '${dueKeys.length}', label: 'Tekrar zamanı'),
              ],
            ),
            const SizedBox(height: 9),
            if (dueKeys.isEmpty)
              const Text(
                'Bugün için bekleyen tekrar yok. Ezber durumlarını işaretledikçe takvimin oluşur.',
                style:
                    TextStyle(color: Colors.white60, fontSize: 11, height: 1.4),
              )
            else ...[
              for (final key in dueKeys.take(4))
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Sure ${key.split(':').first} • Ayet ${key.split(':').last}',
                          style: const TextStyle(
                              color: Colors.white, fontSize: 11.5),
                        ),
                      ),
                      TextButton(
                        onPressed: () => ref
                            .read(hifzProgressProvider.notifier)
                            .reviewVerseByKey(key),
                        child: const Text('Tekrar ettim'),
                      ),
                    ],
                  ),
                ),
              if (dueKeys.length > 4)
                Text(
                  '+${dueKeys.length - 4} ayet daha',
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
                    color: Color(0xFFFFD77A),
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
