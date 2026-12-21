import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data/hourly_verses.g.dart';
import '../../core/services/database_seeder.dart';
import '../../core/services/hifz_progress_service.dart';
import '../../core/services/pricing_and_premium_service.dart';
import '../../core/services/quran_rewarded_ad_service.dart';
import '../../core/services/reward_access.dart';
import '../../core/services/scripture_library.dart';
import '../../core/services/zikir_pro_analytics_service.dart';
import '../../core/theme/glass_container.dart';
import '../../core/theme/illuminations.dart';
import '../../core/theme/story_share_sheet.dart';
import '../../l10n/language.dart';
import '../../l10n/readings.dart';
import 'ad_information.dart';
import 'reward_experiences.dart';

const _gold = Color(0xffe7ca94);
const _mint = Color(0xffa9c5e9);
const _experiences = [
  RewardFeature.hifz,
  RewardFeature.dhikr,
  RewardFeature.comparison,
  RewardFeature.studio,
];

extension on RewardFeature {
  (String, String, IconData, Color) display(AppLocalizations t) =>
      switch (this) {
        RewardFeature.hifz => (
            t.rewardHifz,
            t.rewardHifzDetail,
            Icons.menu_book_rounded,
            _gold
          ),
        RewardFeature.dhikr => (
            t.rewardDhikr,
            t.rewardDhikrDetail,
            Icons.stacked_bar_chart_rounded,
            _mint
          ),
        RewardFeature.comparison => (
            t.rewardComparison,
            t.rewardComparisonDetail,
            Icons.auto_stories_outlined,
            const Color(0xffb4d6ff)
          ),
        RewardFeature.studio => (
            t.huzurStoryStudio,
            t.rewardStudioDetail,
            Icons.filter_vintage_outlined,
            const Color(0xffffcaca)
          ),
        RewardFeature.question =>
          throw StateError('Use the assistant for questions'),
      };
}

class RewardsLink extends StatelessWidget {
  const RewardsLink({super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: GlassContainer(
          emeraldGlow: true,
          borderRadius: 20,
          padding: const EdgeInsets.all(14),
          onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const HuzurRewards())),
          child: Row(children: [
            Illumination.rosette.art(37),
            const SizedBox(width: 12),
            Expanded(
                child: Text(context.l10n.rewardTitle,
                    style: const TextStyle(
                        color: _gold,
                        fontSize: 16,
                        fontWeight: FontWeight.w700))),
            const Icon(Icons.chevron_right_rounded, color: _mint),
          ]),
        ),
      );
}

class HuzurRewards extends ConsumerStatefulWidget {
  const HuzurRewards({super.key});
  @override
  ConsumerState<HuzurRewards> createState() => _HuzurRewardsState();
}

class _HuzurRewardsState extends ConsumerState<HuzurRewards> {
  RewardFeature? _busy;
  RewardLease? _reservation;

  void _releaseReservation() {
    _reservation?.release();
    _reservation = null;
  }

  @override
  void dispose() {
    _releaseReservation();
    super.dispose();
  }

  Set<RewardFeature> _saved = {};
  int _revision = 0, _refresh = 0;
  int _topic = 0, _verse = 0;

  @override
  void initState() {
    super.initState();
    ref.listenManual(premiumServiceProvider.select((s) => s.accountUid),
        (old, uid) {
      _revision++;
      _releaseReservation();
      _saved = {};
      unawaited(_readCredits(uid));
    }, fireImmediately: true);
  }

  Future<void> _readCredits(String? owner) async {
    final token = ++_refresh;
    if (owner == null) return;
    try {
      final bits = await Future.wait(
          [for (final f in _experiences) RewardLedger.earned(owner, f)]);
      if (mounted && token == _refresh) {
        setState(() => _saved = {
              for (var i = 0; i < bits.length; i++)
                if (bits[i]) _experiences[i]
            });
      }
    } catch (_) {
      if (mounted && token == _refresh) _message(context.l10n.rewardFailed);
    }
  }

  void _message(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<bool> _watch(RewardFeature feature, bool Function() valid) async {
    final t = context.l10n;
    final selected = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              scrollable: true,
              title: Text(feature.display(t).$1),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(feature.display(t).$2),
                const SizedBox(height: 12),
                Text(t.rewardPrompt),
                const AdInformationButton(),
              ]),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c), child: Text(t.cancel)),
                FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: Text(t.watchAd)),
              ],
            ));
    bool eligible() =>
        valid() &&
        ModalRoute.of(context)?.isCurrent == true &&
        !ref.read(premiumServiceProvider).isPremium;
    if (selected != true || !eligible()) return false;
    final result =
        await ref.read(requestVideoProvider)(stillEligible: eligible);
    if (!eligible()) return false;
    if (result.result == RewardedAdResult.earned) return true;
    _message(result.withCode(switch (result.result) {
      RewardedAdResult.disabled => t.rewardedAdsAreDisabledOnThis,
      RewardedAdResult.dismissed => t.rewardSkipped,
      _ => t.rewardNoAd,
    }));
    return false;
  }

  Future<void> _open(RewardFeature feature) async {
    if (_busy != null) return;
    final owner = ref.read(premiumServiceProvider).accountUid;
    if (owner == null) return;
    final revision = _revision;
    bool valid() =>
        mounted &&
        revision == _revision &&
        ref.read(premiumServiceProvider).accountUid == owner;
    final t = context.l10n;
    setState(() => _busy = feature);
    RewardLease? lease;
    try {
      final premium = await ref
          .read(premiumServiceProvider.notifier)
          .ensurePremiumAccess()
          .timeout(const Duration(seconds: 25));
      if (!valid()) return;
      final access = ref.read(premiumServiceProvider);
      if (premium != access.isPremium ||
          (!premium &&
              (access.hasLastVerifiedPremium ||
                  access.isEntitlementPending ||
                  access.isLoading))) {
        _message(t.serverVerificationFailedTryAgain);
        return;
      }

      // Prepare all fallible content before asking the user for a video.
      final Widget page;
      bool allowed() =>
          valid() &&
          (premium
              ? ref.read(premiumServiceProvider).isPremium
              : lease?.active == true);
      switch (feature) {
        case RewardFeature.hifz:
          final hifz = ref.read(hifzProgressProvider.notifier);
          await hifz.ready.timeout(const Duration(seconds: 10));
          if (!valid()) return;
          final progress = ref.read(hifzProgressProvider);
          final verses = await ScriptureLibrary.quran();
          page = RecallSession(verses: reviewSelection(verses, progress));
        case RewardFeature.dhikr:
          final data = await ref
              .read(zikirProAnalyticsProvider.notifier)
              .snapshot()
              .timeout(const Duration(seconds: 10));
          page = DhikrPreview(data: data);
        case RewardFeature.comparison:
          page = ReflectionPreview(
              topic: localizedTopics(
                  DatabaseService.kCrossReferenceTopics)[_topic]);
        case RewardFeature.studio:
          final verse = kHourlyShortVerseCatalog[_verse];
          page = StoryShareSheet(
            arabic: verse.arabicShort,
            turkishText: verse.meaning(t.localeName),
            reference: verse.citation(t.localeName),
            canExportGarden: allowed,
          );
        case RewardFeature.question:
          return;
      }
      if (!mounted || !valid() || ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      if (!premium) {
        lease = await RewardLedger.reserve(
            owner, feature, () async => valid() && await _watch(feature, valid),
            onReserved: (ticket) => _reservation = ticket);
      }
      if (!allowed() || !mounted || ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      // Commit on the first displayed frame, not when the sheet eventually
      // closes. Killing the app mid-preview must not reissue the same credit.
      Future<bool>? delivery;
      Future<bool> consume(RewardLease ticket) async {
        try {
          await ticket.complete();
          return true;
        } catch (_) {
          return false;
        }
      }

      final studio = feature == RewardFeature.studio;
      final exported = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        isDismissible: !studio,
        enableDrag: !studio,
        backgroundColor: Colors.transparent,
        builder: (_) => RewardSession(
          owner: owner,
          requiresPremium: premium,
          onDisplayed: () {
            if (!studio && allowed() && lease != null) {
              delivery ??= consume(lease);
            }
          },
          child: page,
        ),
      );
      // A preview is used once displayed. Studio is used only after a
      // successful hand-off/save. Closing the editor keeps the credit.
      if (lease != null) {
        if (exported == true && studio && lease.active) {
          delivery = consume(lease);
        }
        final result = delivery;
        if (result == null) {
          if (valid() && lease.active) _message(t.rewardSaved);
        } else if (!await result && valid()) {
          _message(t.rewardFailed);
        }
      }
    } catch (_) {
      if (valid()) _message(t.rewardFailed);
    } finally {
      _releaseReservation();
      if (mounted) {
        setState(() => _busy = null);
        unawaited(_readCredits(ref.read(premiumServiceProvider).accountUid));
      }
    }
  }

  Future<void> _choose(bool studio) async {
    final t = context.l10n;
    final topics = localizedTopics(DatabaseService.kCrossReferenceTopics);
    final value = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (c) => ListView.builder(
        itemCount: studio ? kHourlyShortVerseCatalog.length : topics.length,
        itemBuilder: (_, i) => ListTile(
          selected: i == (studio ? _verse : _topic),
          title: Text(studio
              ? kHourlyShortVerseCatalog[i].citation(t.localeName)
              : topics[i].topic),
          subtitle: studio
              ? Text(kHourlyShortVerseCatalog[i].meaning(t.localeName),
                  maxLines: 2, overflow: TextOverflow.ellipsis)
              : null,
          onTap: () => Navigator.pop(c, i),
        ),
      ),
    );
    if (mounted && value != null) {
      setState(() {
        if (studio) {
          _verse = value;
        } else {
          _topic = value;
        }
      });
    }
  }

  Widget _card(RewardFeature feature, PremiumState access) {
    final t = context.l10n;
    final (name, detail, icon, color) = feature.display(t);
    final studio = feature == RewardFeature.studio;
    final direct = access.isPremium || _saved.contains(feature);
    return GlassContainer(
        key: ValueKey(feature),
        padding: const EdgeInsets.all(18),
        borderColor: color.withValues(alpha: .28),
        gradientColors: [color.withValues(alpha: .11), const Color(0x60151a25)],
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            DecoratedBox(
                decoration: BoxDecoration(
                    color: color.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(15)),
                child: Padding(
                    padding: const EdgeInsets.all(11),
                    child: Icon(icon, color: color))),
            const SizedBox(width: 12),
            Expanded(
                child: Text(name,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w700))),
          ]),
          const SizedBox(height: 12),
          Text(detail,
              style: const TextStyle(color: Color(0xffd6e1dd), height: 1.45)),
          if (studio || feature == RewardFeature.comparison)
            TextButton.icon(
              onPressed: _busy == null ? () => _choose(studio) : null,
              icon: const Icon(Icons.unfold_more_rounded),
              label: Text(
                  studio
                      ? kHourlyShortVerseCatalog[_verse].citation(t.localeName)
                      : localizedTopics(
                              DatabaseService.kCrossReferenceTopics)[_topic]
                          .topic,
                  style: TextStyle(color: color)),
            ),
          if (access.accountUid != null) ...[
            const SizedBox(height: 10),
            FilledButton.icon(
              key: ValueKey('open-${feature.name}'),
              style: FilledButton.styleFrom(
                  backgroundColor:
                      direct ? color : color.withValues(alpha: .13),
                  foregroundColor: direct ? const Color(0xff11151c) : color,
                  minimumSize: const Size(0, 46),
                  padding:
                      const EdgeInsets.symmetric(vertical: 12, horizontal: 12)),
              onPressed: _busy == null ? () => _open(feature) : null,
              icon: _busy == feature
                  ? const Icon(Icons.hourglass_top_rounded)
                  : Icon(direct
                      ? Icons.arrow_outward_rounded
                      : Icons.play_circle_outline_rounded),
              label: Text(
                  access.isPremium
                      ? t.rewardOpen
                      : _saved.contains(feature)
                          ? t.rewardReady
                          : t.rewardWatch,
                  textAlign: TextAlign.center),
            )
          ],
        ]));
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(premiumServiceProvider);
    final t = context.l10n;
    return Scaffold(
      backgroundColor: const Color(0xff0b0e16),
      appBar: AppBar(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          title: FittedBox(fit: BoxFit.scaleDown, child: Text(t.rewardTitle))),
      body: DecoratedBox(
        decoration: const BoxDecoration(
            gradient: RadialGradient(
                center: AlignmentDirectional.topStart,
                radius: 1.05,
                colors: [Color(0xff2c364d), Color(0xff111622)])),
        child: SafeArea(
            child: Center(
                child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 610),
          child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
              children: [
                Center(child: Illumination.rosette.art(62)),
                const SizedBox(height: 10),
                Text(
                    access.isPremium
                        ? t.rewardPaid
                        : access.accountUid == null
                            ? t.rewardGuest
                            : t.rewardIntro,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 15, height: 1.5, color: Color(0xfff6efdc))),
                if (!access.isPremium) const AdInformationButton(),
                for (final feature in _experiences) ...[
                  const SizedBox(height: 14),
                  _card(feature, access)
                ],
              ]),
        ))),
      ),
    );
  }
}
