import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/services/app_startup_service.dart';
import '../../core/services/community_push_service.dart';
import '../../core/services/huzur_api_service.dart';
import '../../core/theme/crystal_ink.dart';
import '../../l10n/language.dart';
import '../ai_huzur/adaptive_cloud.dart';

String? normalizeHandle(String raw) {
  final name = raw.trim().toLowerCase();
  return RegExp(r'^[a-z0-9_]{3,24}$').hasMatch(name) ? name : null;
}

String? accountHint(String? address) {
  final email = address?.trim() ?? '';
  if (email.indexOf('@') < 2) return null;
  return "${email.characters.first}•••";
}

Future<UserCredential?> confirmPassword(BuildContext context, User user) async {
  final field = TextEditingController();
  final t = context.l10n;
  try {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.iosConfirm),
        content: TextField(controller: field, obscureText: true, autofocus: true,
            autocorrect: false, enableSuggestions: false,
            decoration: InputDecoration(labelText: t.iosSecret)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t.iosConfirm)),
        ],
      ),
    );
    if (ok != true || user.email == null || field.text.isEmpty ||
        AppStartupService.currentUid != user.uid) {
      return null;
    }
    return await user.reauthenticateWithCredential(
      EmailAuthProvider.credential(email: user.email!, password: field.text),
    );
  } finally {
    field.dispose();
  }
}

enum _Step { login, register, reset, verify, handle }

class AccountAccess extends StatelessWidget {
  const AccountAccess({super.key, required this.enabled, this.pending = false});
  final bool enabled;
  final bool pending;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: !enabled ? null : () => Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => _AccountPage(
        initial: pending ? _Step.verify : _Step.login,
      )),
    ),
    icon: const Icon(Icons.alternate_email_rounded),
    label: Text(pending ? context.l10n.iosVerify : context.l10n.iosAccess,
      textAlign: TextAlign.center),
  );
}

class _AccountPage extends StatefulWidget {
  const _AccountPage({required this.initial});
  final _Step initial;
  @override
  State<_AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<_AccountPage> {
  final _id = TextEditingController();
  final _name = TextEditingController();
  final _password = TextEditingController();
  final _api = HuzurApiService();
  late _Step _step = widget.initial;
  late final _epoch = AppStartupService.epoch;
  late final _auth = AppStartupService.auth;
  late final String? _existing = _auth.currentUser?.uid;
  bool _busy = false;
  bool _obscure = true;
  String? _message;

  bool get _current => mounted && _epoch == AppStartupService.epoch;

  @override
  void dispose() {
    _id.dispose();
    _name.dispose();
    _password.dispose();
    _api.close();
    super.dispose();
  }

  void _go(_Step step, [String? notice]) {
    if (!_current) return;
    _password.clear();
    setState(() {
      _step = step;
      _message = notice;
      _obscure = true;
    });
  }

  Future<void> _run({bool resend = false}) async {
    if (_busy || !_current) return;
    final t = context.l10n;
    final locale = Localizations.localeOf(context).languageCode;
    final identifier = _id.text.trim();
    final handle = normalizeHandle(_name.text);
    final secret = _password.text;
    FocusScope.of(context).unfocus();
    setState(() { _busy = true; _message = null; });
    try {
      if ((_step == _Step.register || _step == _Step.handle) && handle == null) {
        _message = t.iosHandleNote;
        return;
      }
      if (_step == _Step.register && secret.length < 6) {
        _message = t.iosPasswordRule;
        return;
      }
      await AppStartupService.ensureFirebaseCoreReady();
      if (!_current) return;
      await _auth.setLanguageCode(locale);
      if (!_current) return;
      if (_step == _Step.reset) {
        if (!identifier.contains('@')) {
          _message = t.iosMail;
          return;
        }
        try {
          await _auth.sendPasswordResetEmail(email: identifier);
        } on FirebaseAuthException catch (e) {
          if (!{'user-not-found', 'user-disabled', 'invalid-email'}.contains(e.code)) rethrow;
        }
        _go(_Step.login, t.iosResetDone);
        return;
      }

      if (_step == _Step.register || _step == _Step.login) {
        if (_auth.currentUser != null || secret.isEmpty || identifier.isEmpty) {
          _message = t.iosBadLogin;
          return;
        }
        if (_step == _Step.register) {
          final created = await _auth.createUserWithEmailAndPassword(
            email: identifier, password: secret,
          );
          if (!_current || created.user == null) return;
          _go(_Step.verify);
          await created.user!.sendEmailVerification();
          return;
        }
        var email = identifier;
        if (!identifier.contains('@')) {
          final key = normalizeHandle(identifier);
          if (key == null) {
            _message = t.iosBadLogin;
            return;
          }
          await AppStartupService.ensureFirebaseReady();
          if (!_current) return;
          email = await _api.emailForLogin(key, secret);
        }
        if (!_current || _auth.currentUser != null) return;
        await _auth.signInWithEmailAndPassword(email: email, password: secret);
        if (!mounted || !_current) return;
        _password.clear();
        if (_auth.currentUser?.emailVerified != true) {
          _go(_Step.verify);
          return;
        }
        // A failed username service must not block a valid email sign-in.
        Navigator.pop(context);
        return;
      }

      final user = _auth.currentUser;
      if (user == null || (_existing != null && _existing != user.uid) ||
          !AppStartupService.passwordUser(user)) {
        _message = t.iosTryLater;
        return;
      }
      if (_step == _Step.verify) {
        if (resend && !user.emailVerified) {
          await user.sendEmailVerification();
          _message = t.iosVerifyNote;
          return;
        }
        await user.reload();
        if (!_current) return;
        final fresh = _auth.currentUser;
        if (fresh == null || fresh.uid != user.uid || !fresh.emailVerified) {
          _message = t.iosVerifyNote;
          return;
        }
        await fresh.getIdToken(true);
        if (!_current) return;
        _go(_Step.handle);
        if (handle == null) return;
      }
      await AppStartupService.ensureFirebaseReady();
      if (!_current || AppStartupService.currentUid != user.uid) return;
      await _api.username(user.uid, claim: handle!);
      if (mounted && _current) Navigator.pop(context);
    } on FirebaseAuthException catch (e) {
      _message = switch (e.code) {
        'weak-password' => t.iosPasswordRule,
        'network-request-failed' || 'too-many-requests' || 'operation-not-allowed' => t.iosTryLater,
        _ => _step == _Step.register ? t.iosRegistered : t.iosBadLogin,
      };
    } on HuzurApiException catch (e) {
      _message = switch (e.statusCode) {
        409 || 422 => t.iosUnavailable,
        401 => t.iosBadLogin,
        _ => t.iosTryLater,
      };
    } catch (_) {
      _message = t.iosTryLater;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final login = _step == _Step.login;
    final signup = _step == _Step.register;
    final verifying = _step == _Step.verify;
    final title = switch (_step) {
      _Step.login => t.iosLogin, _Step.register => t.iosNew,
      _Step.reset => t.iosReset, _Step.verify => t.iosCheck,
      _Step.handle => t.iosChoose,
    };
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        backgroundColor: CrystalInk.night,
        appBar: AppBar(backgroundColor: Colors.transparent),
        body: SafeArea(child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          child: AutofillGroup(child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.person_outline_rounded, size: 44, color: CrystalInk.champagne),
              const SizedBox(height: 20),
              Text(verifying ? t.iosVerify : title, textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: Colors.white)),
              const SizedBox(height: 24),
              if (verifying) Text(t.iosVerifyNote),
              if (login || signup || _step == _Step.reset)
                TextField(controller: _id, enabled: !_busy, autocorrect: false,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: [login ? AutofillHints.username : AutofillHints.email],
                  decoration: InputDecoration(labelText: login ? t.iosIdentifier : t.iosMail)),
              if (signup || _step == _Step.handle) ...[
                const SizedBox(height: 12),
                TextField(controller: _name, enabled: !_busy, autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(labelText: t.iosHandle,
                    helperText: t.iosHandleNote, helperMaxLines: 5)),
              ],
              if (signup || login) ...[
                const SizedBox(height: 12),
                TextField(controller: _password, enabled: !_busy, obscureText: _obscure,
                  autocorrect: false, enableSuggestions: false,
                  autofillHints: [signup ? AutofillHints.newPassword : AutofillHints.password],
                  onSubmitted: (_) => _run(),
                  decoration: InputDecoration(labelText: t.iosSecret, suffixIcon: IconButton(
                    tooltip: t.iosSecret,
                    onPressed: () => setState(() => _obscure = !_obscure),
                    icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined)))),
              ],
              if (_message != null) Padding(padding: const EdgeInsets.only(top: 14),
                child: Semantics(liveRegion: true, child: Text(_message!,
                  style: const TextStyle(color: CrystalInk.champagne)))),
              const SizedBox(height: 22),
              if (_busy) const LinearProgressIndicator() else ...[
                FilledButton(onPressed: _run, child: Text(title)),
                if (verifying) TextButton(onPressed: () => _run(resend: true), child: Text(t.iosResend)),
                if (login) ...[
                  TextButton(onPressed: () => _go(_Step.reset), child: Text(t.iosForgot)),
                  OutlinedButton(onPressed: () => _go(_Step.register), child: Text(t.iosNew)),
                ] else if (_step == _Step.reset || signup)
                  TextButton(onPressed: () => _go(_Step.login), child: Text(t.iosLogin)),
              ],
            ],
          )),
        )),
      ),
    );
  }
}

class AccountSwitcher extends StatefulWidget {
  const AccountSwitcher({super.key, required this.enabled, this.owner});
  final bool enabled;
  final User? owner;
  @override
  State<AccountSwitcher> createState() => _AccountSwitcherState();
}

class _AccountSwitcherState extends State<AccountSwitcher> {
  static const _bridge = MethodChannel('com.ilahi.tefekkur/native_bridge');
  late Future<FirebaseAuth> _other = AppStartupService.otherAuth();
  bool _busy = false;

  Future<void> _switch(FirebaseAuth target, {bool forget = false}) async {
    if (!widget.enabled || _busy) return;
    final t = context.l10n;
    final previous = widget.owner?.uid;
    final next = target.currentUser;
    final epoch = AppStartupService.epoch;
    bool valid() => mounted && epoch == AppStartupService.epoch &&
        AppStartupService.auth.currentUser?.uid == previous &&
        target.currentUser?.uid == next?.uid;
    if (!valid()) return;
    setState(() => _busy = true);
    try {
      if (forget) {
        final ok = await showDialog<bool>(context: context, builder: (ctx) =>
          AlertDialog(title: Text(t.iosForget), content: Text(t.iosForgetNote),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t.cancel)),
              TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t.iosForget)),
            ]));
        if (ok == true && valid()) await target.signOut();
        return;
      }
      if (next != null) {
        if (await _bridge.invokeMethod<bool>('confirmAccountSwitch', t.iosSwitchReason) != true) {
          throw StateError('Locked');
        }
        if (!valid()) return;
        await next.reload().timeout(const Duration(seconds: 15));
        if (!valid()) return;
        final freshToken = await target.currentUser!.getIdToken(true)
            .timeout(const Duration(seconds: 15));
        if (freshToken == null || freshToken.isEmpty) throw StateError('Session');
      }
      if (!valid()) return;
      if (previous != null && AppStartupService.currentUid == previous) {
        AdaptiveCloud.cancel(previous);
        await CommunityPushService.instance.retireToken(previous);
      }
      if (!valid()) return;
      await AppStartupService.selectOther(
        target: target, previous: previous, next: next?.uid, expectedEpoch: epoch,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.iosNoSession)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _handle() async {
    final uid = widget.owner!.uid;
    await AppStartupService.ensureFirebaseReady();
    if (!mounted || AppStartupService.currentUid != uid) return null;
    final api = HuzurApiService();
    try {
      return await api.username(uid);
    } finally {
      api.close();
    }
  }

  late Future<String?> _name = _handle();

  @override
  Widget build(BuildContext context) {
    if (!Platform.isIOS) return const SizedBox.shrink();
    final t = context.l10n;
    final enabled = widget.enabled && !_busy;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.owner?.emailVerified == true && AppStartupService.passwordUser(widget.owner!))
        FutureBuilder<String?>(future: _name, builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const LinearProgressIndicator();
          if (snap.hasError) {
            return TextButton(onPressed: !enabled ? null :
                () => setState(() => _name = _handle()),
              child: Text([t.iosHandle, t.retry].join(' · ')));
          }
          if (snap.data != null) {
            return ListTile(leading: const Icon(Icons.alternate_email),
              title: Text(t.iosHandle), subtitle: Text(snap.data!));
          }
          return TextButton(onPressed: !enabled ? null : () async {
            await Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const _AccountPage(initial: _Step.handle)));
            if (mounted) setState(() => _name = _handle());
          }, child: Text(t.iosChoose));
        }),
      FutureBuilder<FirebaseAuth>(future: _other, builder: (context, snapshot) {
        if (snapshot.hasError) {
          return TextButton(onPressed: !enabled ? null :
              () => setState(() => _other = AppStartupService.otherAuth()),
            child: Text([t.iosSwitch, t.retry].join(' · ')));
        }
        final other = snapshot.data;
        if (other == null) return const SizedBox.shrink();
        final next = other.currentUser;
        if (next == null && widget.owner == null) return const SizedBox.shrink();
        final duplicate = next != null && next.uid == widget.owner?.uid;
        return DecoratedBox(
          decoration: BoxDecoration(color: CrystalInk.slate, borderRadius: BorderRadius.circular(20),
            border: Border.all(color: CrystalInk.champagne.withValues(alpha: 0.25))),
          child: Padding(padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(t.iosSeparate, style: const TextStyle(color: CrystalInk.muted)),
              const SizedBox(height: 10),
              if (_busy) const LinearProgressIndicator() else ...[
                if (!duplicate) OutlinedButton.icon(
                  icon: Icon(next == null ? Icons.person_add_alt : Icons.switch_account_outlined),
                  onPressed: enabled ? () => _switch(other) : null,
                  label: Text(next == null ? t.iosAnother :
                    [t.iosSwitch, accountHint(next.email) ?? t.iosOtherAccount].join(' · '))),
                if (next != null) TextButton(
                  onPressed: enabled ? () => _switch(other, forget: true) : null,
                  child: Text(t.iosForget)),
              ],
            ])),
        );
      }),
    ]);
  }
}
