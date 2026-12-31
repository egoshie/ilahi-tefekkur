import 'package:flutter/material.dart';
import '../../core/theme/special_badge.dart';
import '../../l10n/language.dart';
import '../paywall/liquid_glass_paywall.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/services/pricing_and_premium_service.dart';
import '../../core/services/app_startup_service.dart';

String? publicHandle(Object? value) =>
    value is String && RegExp(r'^[a-z0-9_]{3,24}$').hasMatch(value)
        ? '@$value'
        : null;
String? previewToken(Object? value) =>
    value is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(value) ? value : null;

/// Accept only an explicit public author from the combined feed. Profile data,
/// a local purchase, or the reader's own username cannot label another post.
class PrayerAuthor extends StatelessWidget {
  const PrayerAuthor(
      {super.key,
      required this.post,
      required this.mask,
      this.comment = false});
  final bool comment;
  final Map<String, dynamic> post;
  final String? mask;

  @override
  Widget build(BuildContext context) {
    final handle = publicHandle(post['author_username']);
    final name = handle ?? mask;
    final developer = name != null && post['is_developer'] == true;
    final member = name != null && post['is_premium'] == true;
    final gold = comment && (developer || member);
    return Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 5,
        children: [
          Text(name ?? context.l10n.prayerAuthorAnonymous,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textDirection: name == null
                  ? null
                  : (RegExp(r'^[\u0590-\u08ff\ufb1d-\ufefc]').hasMatch(name)
                      ? TextDirection.rtl
                      : TextDirection.ltr),
              style: TextStyle(
                  color:
                      gold ? const Color(0xffe5b84b) : const Color(0xffffedd4),
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  height: 1.35)),
          if (developer)
            InkResponse(
              radius: 22,
              onTap: () => showDeveloperInfo(context),
              child: const SizedBox.square(
                  dimension: 44, child: Center(child: DeveloperBadge())),
            )
          else if (member)
            InkResponse(
              radius: 22,
              onTap: () => showMemberInfo(context),
              child: SizedBox.square(
                  dimension: 44,
                  child: Center(
                      child: DecoratedBox(
                          decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              boxShadow: gold
                                  ? const [
                                      BoxShadow(
                                          blurRadius: 9,
                                          color: Color(0x559CAFC5))
                                    ]
                                  : null),
                          child: const SpecialBadge()))),
            ),
        ]);
  }
}

/// All three choices send either no header or an opaque server confirmation.
/// Do not infer consent from opening a draft or creating an email account.
class AuthorOptions extends StatelessWidget {
  const AuthorOptions(
      {super.key,
      required this.data,
      required this.mask,
      required this.selected,
      required this.onSelect,
      this.allowBoth = false});
  final bool allowBoth;
  final Map<String, dynamic> data;
  final String? mask, selected;
  final ValueChanged<String?>? onSelect;

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final handle = publicHandle(data['username']);
    final key = previewToken(data['username_confirmation']);
    final masked =
        previewToken(data['mask_confirmation'] ?? data['confirmation']);
    final options = <String?, String>{
      null: t.iosPrivatePost,
      if (handle != null && key != null) key: handle,
      if ((allowBoth || handle == null) &&
          mask != null &&
          masked != null &&
          key != masked)
        masked: mask!,
    };
    final chosen = options.containsKey(selected) ? selected : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(t.prayerAuthorPreview,
          style: const TextStyle(
              fontWeight: FontWeight.w600, color: Color(0xffffeed5))),
      Wrap(spacing: 8, children: [
        for (final entry in options.entries)
          ChoiceChip(
            key: ValueKey(entry.key == null
                ? 'prayer-anonymous'
                : entry.key == key
                    ? 'prayer-handle'
                    : 'prayer-mask'),
            label: Text(entry.value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textDirection: entry.key == null ? null : TextDirection.ltr),
            selected: chosen == entry.key,
            onSelected: onSelect == null ? null : (_) => onSelect!(entry.key),
          ),
      ]),
      if (chosen != null)
        Text(t.iosPublicNote,
            style: const TextStyle(
                fontSize: 13, height: 1.4, color: Colors.white70)),
    ]);
  }
}

Future<void> showDeveloperInfo(BuildContext context) async {
  if (ModalRoute.of(context)?.isCurrent == false) return;
  FocusScope.of(context).unfocus();
  await showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: const Color(0xff161c26),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      side: BorderSide(color: Color(0x52ffe09a)),
    ),
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Align(
              alignment: AlignmentDirectional.centerEnd, child: CloseButton()),
          const DeveloperBadge(size: 42),
          const SizedBox(height: 16),
          Text(sheet.l10n.developerBadgeMessage,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 17,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                  color: Color(0xfffaf4e4))),
        ]),
      ),
    ),
  );
}

Future<void> showMemberInfo(BuildContext context) async {
  if (ModalRoute.of(context)?.isCurrent == false) return;
  FocusScope.of(context).unfocus();
  final epoch = AppStartupService.epoch;
  final owner = AppStartupService.currentUid;
  final join = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: const Color(0xff171c25),
      builder: (sheet) => Consumer(builder: (_, ref, __) {
            final premium = ref.watch(premiumServiceProvider);
            final offer = !premium.isPremium &&
                !premium.hasLastVerifiedPremium &&
                !premium.isEntitlementPending &&
                !premium.isLoading &&
                premium.accountUid == owner;
            return MemberCard(offer: offer);
          }));
  if (join != true ||
      !context.mounted ||
      ModalRoute.of(context)?.isCurrent == false ||
      AppStartupService.epoch != epoch ||
      AppStartupService.currentUid != owner) {
    return;
  }
  final state = ProviderScope.containerOf(context, listen: false)
      .read(premiumServiceProvider);
  if (state.accountUid != owner ||
      state.isPremium ||
      state.hasLastVerifiedPremium ||
      state.isEntitlementPending ||
      state.isLoading) {
    return;
  }
  await LiquidGlassPaywallSheet.show(context);
}

class MemberCard extends StatelessWidget {
  const MemberCard({super.key, required this.offer});
  final bool offer;
  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    return SafeArea(
        child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                const Spacer(),
                CloseButton(onPressed: () => Navigator.pop(context, false))
              ]),
              const SpecialBadge(),
              const SizedBox(height: 12),
              Text(t.iosBadgeMessage,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: Color(0xfff9f6ee),
                      fontSize: 17,
                      fontWeight: FontWeight.w600)),
              if (offer)
                TextButton.icon(
                    onPressed: () => Navigator.pop(context, true),
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(Icons.arrow_forward_ios_rounded,
                        color: Color(0xff76bbff), size: 14),
                    label: Text(t.iosBadgeJoin,
                        style: const TextStyle(
                            color: Color(0xff76bbff),
                            decoration: TextDecoration.underline,
                            decorationColor: Color(0xff76bbff)))),
            ])));
  }
}
