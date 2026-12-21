import 'package:flutter/material.dart';
import '../../core/services/quran_rewarded_ad_service.dart';
import '../../l10n/language.dart';
import 'ad_information.dart';

/// One device preference. This decision never requests a video or ATT.
Future<bool?> showRewardedAdPreferences(
  BuildContext context, {
  bool Function()? stillCurrent,
}) async {
  final previous = await QuranRewardedAdService.adsAllowed();
  if (!context.mounted || stillCurrent?.call() == false) return null;
  final t = context.l10n;
  final result = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      scrollable: true,
      title: Text(t.rewardedAdPreferences),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(t.adPreferencesBody(previous ? t.enabledLabel : t.disabledLabel)),
        const SizedBox(height: 10),
        const AdInformationButton(),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(t.cancel)),
        FilledButton(
          onPressed: () => Navigator.pop(c, !previous),
          child: Text(previous ? t.disableAds : t.enableAds),
        ),
      ],
    ),
  );
  if (result == null || !context.mounted || stillCurrent?.call() == false) {
    return null;
  }
  await QuranRewardedAdService.setAdsAllowed(result);
  return result;
}
