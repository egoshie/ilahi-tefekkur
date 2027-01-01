import '../../core/theme/crystal_ink.dart';
import '../../l10n/language.dart';
import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/services/app_startup_service.dart';
import 'dua_community_panel.dart';

final communityUserProvider = StreamProvider.autoDispose<String?>((ref) =>
    AppStartupService.authChanges()
        .map(AppStartupService.accountUid)
        .distinct());

class DuaCommunityScreen extends ConsumerWidget {
  const DuaCommunityScreen({super.key, this.notificationId, this.recipient});
  final String? notificationId;
  final String? recipient;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(communityUserProvider);
    return Scaffold(
      backgroundColor: CrystalInk.night,
      appBar: AppBar(
        backgroundColor: CrystalInk.night,
        foregroundColor: CrystalInk.champagne,
        elevation: 0,
        title: Text(
          context.l10n.shareAPrayerShort,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(
        child: session.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(
              child: TextButton.icon(
                  icon: const Icon(Icons.refresh),
                  label: Text(context.l10n.connectionFailedTryAgain),
                  onPressed: () => ref.invalidate(communityUserProvider))),
          data: (uid) =>
              notificationId != null && (uid == null || uid != recipient)
                  ? Center(child: Text(context.l10n.commentGone))
                  : DuaCommunityPanel(
                      key: ValueKey(uid),
                      uid: uid,
                      notificationId: notificationId),
        ),
      ),
    );
  }
}
