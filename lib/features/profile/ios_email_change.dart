import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../core/services/app_startup_service.dart';
import '../../core/theme/crystal_ink.dart';
import '../../l10n/language.dart';

/// Each operation belongs to one Firebase app slot and one UID. Never mutate
/// a profile or a username record based on an email address.
class EmailChangeSession {
  EmailChangeSession(
      this.address, this.active, this.authenticate, this.request, this.reload);

  factory EmailChangeSession.forUser(User user) {
    final epoch = AppStartupService.epoch;
    final address = user.email!;
    final auth = AppStartupService.auth;
    return EmailChangeSession(
      address,
      () =>
          AppStartupService.epoch == epoch &&
          AppStartupService.currentUid == user.uid &&
          auth.currentUser?.emailVerified == true &&
          AppStartupService.passwordUser(auth.currentUser!),
      (secret) async {
        final proof = await user.reauthenticateWithCredential(
            EmailAuthProvider.credential(email: address, password: secret));
        return proof.user?.uid == user.uid &&
            auth.currentUser?.email == address;
      },
      (target) => user.verifyBeforeUpdateEmail(target),
      () async {
        await user.reload();
        final current = auth.currentUser;
        if (current?.uid != user.uid || current?.emailVerified != true) {
          return null;
        }
        await current!.getIdToken(true);
        return current.email;
      },
    );
  }

  final String address;
  final bool Function() active;
  final Future<bool> Function(String) authenticate;
  final Future<void> Function(String) request;
  final Future<String?> Function() reload;

  void _guard() {
    if (!active()) throw StateError('session');
  }

  Future<bool> send(String target, String secret,
      {bool Function()? stillOpen}) async {
    _guard();
    if (target.toLowerCase() == address.toLowerCase() ||
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(target) ||
        secret.isEmpty) {
      throw const FormatException();
    }
    if (!await authenticate(secret).timeout(const Duration(seconds: 25))) {
      throw StateError('session');
    }
    _guard();
    if (stillOpen != null && !stillOpen()) return false;
    await request(target).timeout(const Duration(seconds: 20));
    _guard();
    return true;
  }

  Future<bool> confirmed(String target) async {
    _guard();
    final actual = await reload().timeout(const Duration(seconds: 20));
    _guard();
    return actual != null && actual.toLowerCase() == target.toLowerCase();
  }
}

class ChangeEmailPage extends StatelessWidget {
  const ChangeEmailPage({super.key, required this.session});
  final EmailChangeSession session;
  @override
  Widget build(BuildContext context) =>
      _EmailEditor(key: ObjectKey(session), session: session);
}

class _EmailEditor extends StatefulWidget {
  const _EmailEditor({required super.key, required this.session});
  final EmailChangeSession session;
  @override
  State<_EmailEditor> createState() => _ChangeEmailPageState();
}

class _ChangeEmailPageState extends State<_EmailEditor>
    with WidgetsBindingObserver {
  final _address = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false, _waiting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _address.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _waiting &&
        !_busy &&
        mounted &&
        ModalRoute.of(context)?.isCurrent == true) {
      unawaited(_submit());
    }
  }

  Future<void> _submit() async {
    if (_busy || !mounted || ModalRoute.of(context)?.isCurrent != true) return;
    FocusScope.of(context).unfocus();
    final t = context.l10n;
    final session = widget.session;
    final target = _address.text.trim();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_waiting) {
        if (await session.confirmed(target)) {
          if (mounted && ModalRoute.of(context)?.isCurrent == true) {
            Navigator.pop(context, true);
          }
        } else {
          _error = t.iosLinkPending;
        }
      } else if (target.toLowerCase() == session.address.toLowerCase()) {
        _error = t.iosDifferentMail;
      } else if (_password.text.isEmpty) {
        _error = t.iosBadLogin;
      } else {
        final secret = _password.text;
        _password.clear();
        bool stillOpen() =>
            mounted &&
            identical(widget.session, session) &&
            ModalRoute.of(context)?.isCurrent == true;
        final sent = await session.send(target, secret, stillOpen: stillOpen);
        if (mounted && identical(widget.session, session)) _waiting = sent;
      }
    } on FirebaseAuthException catch (e) {
      _error = switch (e.code) {
        'too-many-requests' => t.iosTooMany,
        'invalid-email' => t.iosInvalidMail,
        'invalid-credential' || 'wrong-password' => t.iosBadLogin,
        'requires-recent-login' ||
        'user-token-expired' ||
        'invalid-user-token' ||
        'user-not-found' =>
          t.iosReauthNeeded,
        'email-already-in-use' => t.iosMailConflict,
        'user-disabled' => t.iosBlocked,
        'network-request-failed' =>
          t.connectionFailedCheckYourInternetConnection,
        'operation-not-allowed' || 'app-not-authorized' => t.iosAccountsPaused,
        _ => t.iosTryLater,
      };
    } on FormatException {
      _error = t.iosInvalidMail;
    } on StateError {
      _error = t.iosReauthNeeded;
    } catch (_) {
      _error = t.iosTryLater;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    return Scaffold(
        appBar: AppBar(
            title: Text(t.iosChangeEmail, style: const TextStyle(fontSize: 17)),
            leading: CloseButton(onPressed: () => Navigator.maybePop(context))),
        body: SafeArea(
            child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.all(22),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(
                          _waiting
                              ? Icons.mark_email_read_outlined
                              : Icons.alternate_email_rounded,
                          size: 44,
                          color: CrystalInk.champagne),
                      const SizedBox(height: 20),
                      Text(_waiting ? t.iosLinkSent : t.iosChangeInfo,
                          style: const TextStyle(height: 1.45)),
                      const SizedBox(height: 20),
                      TextField(
                          controller: _address,
                          enabled: !_busy && !_waiting,
                          autocorrect: false,
                          enableSuggestions: false,
                          keyboardType: TextInputType.emailAddress,
                          textDirection: TextDirection.ltr,
                          textInputAction: TextInputAction.next,
                          decoration:
                              InputDecoration(labelText: t.iosNewAddress)),
                      if (!_waiting)
                        TextField(
                            controller: _password,
                            enabled: !_busy,
                            obscureText: true,
                            autocorrect: false,
                            enableSuggestions: false,
                            onSubmitted: (_) => _submit(),
                            decoration:
                                InputDecoration(labelText: t.iosSecret)),
                      const SizedBox(height: 22),
                      if (_error != null)
                        Semantics(
                            liveRegion: true,
                            child: Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Text(_error!,
                                    style: const TextStyle(
                                        color: CrystalInk.champagne)))),
                      if (_busy)
                        const LinearProgressIndicator()
                      else
                        FilledButton(
                            onPressed: _submit,
                            child: Text(
                                _waiting ? t.iosLinkCheck : t.iosLinkAction,
                                textAlign: TextAlign.center)),
                      if (_waiting && !_busy)
                        TextButton(
                            onPressed: () => setState(() {
                                  _waiting = false;
                                  _error = null;
                                }),
                            child: Text(t.iosChangeEmail)),
                    ]))));
  }
}
