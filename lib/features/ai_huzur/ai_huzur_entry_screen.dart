import '../../core/theme/crystal_ink.dart';
import '../../core/services/app_startup_service.dart';
import '../../l10n/language.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'ai_huzur_screen.dart';

class AiHuzurEntryScreen extends StatefulWidget {
  final ValueChanged<int>? onNavigateToTab;
  const AiHuzurEntryScreen({super.key, this.onNavigateToTab});
  @override
  State<AiHuzurEntryScreen> createState() => _AiHuzurEntryScreenState();
}

class _AiHuzurEntryScreenState extends State<AiHuzurEntryScreen> {
  Stream<User?> _session = AppStartupService.authChanges();
  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
      stream: _session,
      builder: (context, snapshot) {
        if (snapshot.hasError ||
            snapshot.connectionState == ConnectionState.waiting) {
          return Scaffold(
              backgroundColor: CrystalInk.night,
              appBar: AppBar(title: Text(context.l10n.adaptiveBrand)),
              body: Center(
                  child: snapshot.hasError
                      ? TextButton.icon(
                          onPressed: () => setState(
                              () => _session = AppStartupService.authChanges()),
                          icon: const Icon(Icons.refresh),
                          label: Text(context.l10n.retry))
                      : const CircularProgressIndicator()));
        }
        final uid = AppStartupService.accountUid(snapshot.data);
        // Recreate all ephemeral state on account changes, including guest access.
        return AiHuzurScreen(
            key: ValueKey(uid),
            uid: uid,
            onNavigateToTab: widget.onNavigateToTab);
      });
}
