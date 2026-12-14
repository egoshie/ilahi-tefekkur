import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/services/quran_rewarded_ad_service.dart';
import '../../l10n/language.dart';

class AdInformationButton extends StatelessWidget {
  const AdInformationButton({super.key});

  static const address = 'huzurapp@outlook.com';

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    return TextButton.icon(
      icon: const Icon(Icons.privacy_tip_outlined, size: 18),
      label: Text(t.adInfoAndReport),
      onPressed: () => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          scrollable: true,
          title: Text(t.adInfoAndReport),
          content:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t.adTargeting),
            const Divider(height: 28),
            Text(t.adReportHelp),
            const SizedBox(height: 8),
            const SelectableText(address),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c), child: Text(t.cancel)),
            FilledButton.icon(
              icon: const Icon(Icons.flag_outlined),
              label: Text(t.reportAd),
              onPressed: () async {
                if (await QuranRewardedAdService.report() || !c.mounted) return;
                final messenger = ScaffoldMessenger.of(c);
                try {
                  await Clipboard.setData(const ClipboardData(text: address))
                      .timeout(const Duration(seconds: 4));
                  if (c.mounted) {
                    Navigator.pop(c);
                    messenger
                        .showSnackBar(SnackBar(content: Text(t.reportCopied)));
                  }
                } catch (_) {
                  if (c.mounted) {
                    messenger
                        .showSnackBar(const SnackBar(content: Text(address)));
                  }
                }
              },
            )
          ],
        ),
      ),
    );
  }
}
