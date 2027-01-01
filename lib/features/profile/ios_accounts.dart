import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'account_legal_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/services/app_startup_service.dart';
import '../../core/services/community_push_service.dart';
import '../../core/services/huzur_api_service.dart';
import '../../core/services/ios_account_service.dart';
import '../../core/theme/crystal_ink.dart';
import '../../l10n/language.dart';
import '../ai_huzur/adaptive_cloud.dart';

import 'handle_editor.dart';
export 'handle_editor.dart' show normalizeHandle;

String? accountHint(String? address) {
  final email = address?.trim() ?? '';
  if (email.indexOf('@') < 2) return null;
  return "${email.characters.first}•••";
}

Future<UserCredential?> confirmPassword(BuildContext context, User user, {bool pending=false}) async {
  final epoch = AppStartupService.epoch;
  bool matches() => epoch==AppStartupService.epoch && (pending
      ? AppStartupService.pendingVerification && AppStartupService.auth.currentUser?.uid==user.uid
      : AppStartupService.currentUid==user.uid);
  final password = await showDialog<String>(
    context: context,
    builder: (_) => const _PasswordDialog(),
  );
  if (!context.mounted || password == null || password.isEmpty ||
      ModalRoute.of(context)?.isCurrent == false || !matches()) {
    return null;
  }
  final address = user.email;
  if (address == null) return null;
  final proof = await user.reauthenticateWithCredential(
    EmailAuthProvider.credential(email: address, password: password),
  ).timeout(const Duration(seconds: 30));
  return context.mounted && matches() && proof.user?.uid == user.uid ? proof : null;
}

// A dialog's result completes before its exit animation disposes the field.
// Keep the controller owned by the route, including back and barrier dismissals.
class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog();

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _finish({bool submit = false}) {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    FocusScope.of(context).unfocus();
    Navigator.pop(context, submit ? _field.text : null);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    return AlertDialog(
      scrollable: true,
      title: Text(t.iosConfirm),
      content: TextField(
        controller: _field,
        obscureText: true,
        autofocus: true,
        autocorrect: false,
        enableSuggestions: false,
        onSubmitted: (_) => _finish(submit: true),
        decoration: InputDecoration(labelText: t.iosSecret),
      ),
      actions: [
        TextButton(onPressed: _finish, child: Text(t.cancel)),
        FilledButton(onPressed: () => _finish(submit: true), child: Text(t.iosConfirm)),
      ],
    );
  }
}

enum _Step { login, register, reset, verify, handle }

String activationDigits(String input) => String.fromCharCodes(
  input.runes.map((c) {
    for (final zero in const [0x660, 0x6f0, 0xff10]) {
      if (c >= zero && c < zero + 10) return c - zero + 48;
    }
    return c;
  }).where((c) => c >= 48 && c <= 57).take(6),
);

class AccountAccess extends StatefulWidget {
  const AccountAccess({super.key, required this.enabled, this.pending = false,
    this.createService, this.probe = IosAccountService.ready});
  final IosAccountService Function()? createService;
  final Future<bool> Function() probe;
  final bool enabled;
  final bool pending;

  @override
  State<AccountAccess> createState() => _AccountAccessState();
}

class _AccountAccessState extends State<AccountAccess> {
  bool _checking = false;
  Future<void> _open() async {
    if (_checking || !widget.enabled) return;
    final epoch = AppStartupService.epoch;
    setState(() => _checking = true);
    bool available = false;
    try {
      available = await widget.probe().timeout(const Duration(seconds: 7));
    } catch (_) {
      available = false;
    }
    if (!mounted) return;
    setState(() => _checking = false);
    if (!widget.enabled || AppStartupService.epoch != epoch ||
        ModalRoute.isCurrentOf(context) == false) {
      return;
    }
    if (!available) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(context.l10n.iosAccountsPaused)));
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => _AccountPage(initial: widget.pending ? _Step.verify : _Step.login,
          createService: widget.createService)));
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: !widget.enabled || _checking ? null : _open,
    icon: _checking ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) :
        const Icon(Icons.alternate_email_rounded),
    label: Text(widget.pending ? context.l10n.iosVerify : context.l10n.iosAccess,
      textAlign: TextAlign.center),
  );
}

class _AccountPage extends StatefulWidget {
  const _AccountPage({required this.initial, this.createService});
  final IosAccountService Function()? createService;
  final _Step initial;
  @override
  State<_AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<_AccountPage> {
  final _id = TextEditingController();
  final _name = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  late final _service = widget.createService?.call() ?? IosAccountService();
  late _Step _step = widget.initial;
  bool _busy = false;
  bool _obscure = true;
  String? _message;
  Timer? _resendTimer;
  int _remaining = 0;

  bool get _current => mounted && _service.current;

  @override
  void dispose() {
    _resendTimer?.cancel();
    _id.dispose();
    _name.dispose();
    _password.dispose();
    _code.dispose();
    _service.close();
    super.dispose();
  }

  void _go(_Step step, [String? notice]) {
    if (!_current) return;
    _password.clear();
    _code.clear();
    if (step == _Step.login) _name.clear();
    if (step == _Step.reset && !_id.text.contains('@')) _id.clear();
    if (step != _Step.verify) _resendTimer?.cancel();
    setState(() {
      _step = step;
      _message = notice;
      _obscure = true;
    });
  }

  void _cooldown() {
    if (!_current) return;
    _resendTimer?.cancel();
    _remaining = 60;
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!_current) {
        timer.cancel();
        return;
      }
      setState(() => _remaining--);
      if (_remaining == 0) timer.cancel();
    });
  }

  Future<void> _sendCode(String locale) async {
    await _service.sendCode(locale);
    if (!mounted || !_current) return;
    _code.clear();
    _message = context.l10n.iosCodeSent;
    _cooldown();
  }

  Future<void> _run({bool resend = false}) async {
    if (_busy || !_current || (resend && _remaining > 0)) return;
    final t = context.l10n;
    final locale = Localizations.localeOf(context).languageCode;
    final identifier = _id.text.trim();
    final handle = normalizeHandle(_name.text);
    final secret = _password.text;
    final code = _code.text;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final registering = _step == _Step.register;
      if ((registering || _step == _Step.handle) && handle == null) {
        _message = t.iosHandleNote;
        return;
      }
      if (registering && (secret.length < 6 || secret.length > 4096)) {
        _message = t.iosPasswordRule;
        return;
      }
      if ((registering || _step == _Step.reset) &&
          (identifier.length > 254 || !RegExp(r'^[^@\s,;<>]+@[^@\s,;<>]+\.[^@\s,;<>]+$').hasMatch(identifier))) {
        _message = t.iosInvalidMail;
        return;
      }
      if (_step == _Step.reset) {
        await _service.reset(identifier, locale);
        _go(_Step.login, t.iosResetDone);
        return;
      }
      if (registering || _step == _Step.login) {
        final login = identifier.contains('@') ? identifier : normalizeHandle(identifier);
        if (secret.isEmpty || login == null) {
          _message = t.iosBadLogin;
          return;
        }
        final verified = await _service.authenticate(login, secret, register: registering);
        if (!mounted || !_current) return;
        _password.clear();
        if (verified) {
          if (ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
          return;
        }
        _go(_Step.verify);
        await _sendCode(locale);
        return;
      }
      if (_step == _Step.verify) {
        if (resend) {
          await _sendCode(locale);
          return;
        }
        if (!RegExp(r'^[0-9]{6}$').hasMatch(code)) {
          _message = t.iosCodeLength;
          return;
        }
        await _service.verify(code);
        if (!_current) return;
        _go(_Step.handle);
        if (handle == null) return;
      }
      await _service.claim(handle!);
      if (mounted && _current && ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
    } on FirebaseAuthException catch (e) {
      if (!_current) return;
      // Never display provider details, disclose the address's provider, or
      // automatically sign in, link accounts or send a password reset.
      _message = switch (e.code) {
        'weak-password' || 'password-does-not-meet-requirements' =>
          t.iosPasswordRule,
        'invalid-email' || 'missing-email' => t.iosInvalidMail,
        'user-disabled' => t.iosBlocked,
        'invalid-user-token' || 'user-token-expired' || 'requires-recent-login' => t.iosReauthNeeded,
        'quota-exceeded' => t.iosTooMany,
        'network-request-failed' => t.connectionFailedCheckYourInternetConnection,
        'too-many-requests' => t.iosTooMany,
        'operation-not-allowed' || 'admin-restricted-operation' ||
        'app-not-authorized' || 'invalid-api-key' || 'configuration-not-found' =>
          t.iosAccountsPaused,
        'internal-error' || 'unknown' || 'keychain-error' ||
        'app-verification-failed' => t.iosTryLater,
        _ when _step == _Step.register => t.iosRegistered,
        _ when _step == _Step.login => t.iosBadLogin,
        _ => t.iosTryLater,
      };
    } on HuzurApiException catch (e) {
      if (e.statusCode == 429 && _step == _Step.verify) _cooldown();
      _message = switch (e.statusCode) {
        400 when _step == _Step.verify => t.iosInvalidCode,
        409 || 422 when _step == _Step.handle => t.iosUnavailable,
        401 when _step == _Step.login => t.iosBadLogin,
        429 => t.iosTooMany,
        401 || 403 => t.iosReauthNeeded,
        502 || 503 when _step == _Step.verify || _step == _Step.reset => t.iosMailService,
        404 || 503 => t.iosAccountsPaused,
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
              Icon(verifying ? Icons.mark_email_read_outlined : Icons.person_outline_rounded, size: 44, color: CrystalInk.champagne),
              const SizedBox(height: 20),
              Text(verifying ? t.iosVerify : title, textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: Colors.white)),
              const SizedBox(height: 24),
              if (verifying) ...[
                Text(t.iosVerifyNote, textAlign: TextAlign.center,
                  style: const TextStyle(color: CrystalInk.muted, height: 1.5)),
                const SizedBox(height: 20),
                TextField(
                  controller: _code, enabled: !_busy,
                  keyboardType: TextInputType.number,
                  maxLength: 6, textDirection: TextDirection.ltr,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 26, letterSpacing: 6),
                  autofillHints: const [AutofillHints.oneTimeCode],
                  inputFormatters: [TextInputFormatter.withFunction((_, edit) {
                    final value = activationDigits(edit.text);
                    if (value == edit.text) return edit;
                    return TextEditingValue(text: value,
                        selection: TextSelection.collapsed(offset: value.length));
                  })],
                  autocorrect: false, enableSuggestions: false,
                  decoration: InputDecoration(labelText: t.iosCode, counterText: ''),
                  onSubmitted: (_) => _run(),
                ),
              ],
              if (_step == _Step.reset) ...[
                Text(t.iosResetHint, style: const TextStyle(color: CrystalInk.muted, height: 1.5)),
                const SizedBox(height: 16),
              ],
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
                if (verifying) TextButton(
                  onPressed: _remaining == 0 ? () => _run(resend: true) : null,
                  child: Text(_remaining == 0 ? t.iosResend : '${t.iosResend} ($_remaining)'),
                ),
                if (login || signup) const AccountLegalLinks(),
                if (login) ...[
                  TextButton(onPressed: () => _go(_Step.reset), child: Text(t.iosForgot)),
                  OutlinedButton(onPressed: () => _go(_Step.register), child: Text(t.iosNew)),
                ] else if (_step == _Step.reset || signup) ...[
                  TextButton(onPressed: () => _go(_Step.login), child: Text(t.iosLogin)),
                  if (signup && _message != null)
                    TextButton(onPressed: () => _go(_Step.reset), child: Text(t.iosForgot)),
                ],
              ],
            ],
          )),
        )),
      ),
    );
  }
}

// Each await can outlive the original slot, route or device-authentication dialog.
Future<bool> authorizeRememberedSession({
  required bool Function() current,
  required Future<bool?> Function() confirm,
  required Future<void> Function() reload,
  required Future<String?> Function() token,
}) async {
  if (!current() || await confirm().timeout(const Duration(seconds: 90)) != true ||
      !current()) {
    return false;
  }
  await reload().timeout(const Duration(seconds: 15));
  if (!current()) return false;
  final fresh = await token().timeout(const Duration(seconds: 15));
  return current() && fresh != null && fresh.isNotEmpty;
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
    if (!forget && next?.uid == previous) return;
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
        if (ok == true && valid()) await target.signOut().timeout(const Duration(seconds: 20));
        return;
      }
      if (next != null) {
        final ok = await authorizeRememberedSession(
          current: valid,
          confirm: () => _bridge.invokeMethod<bool>('confirmAccountSwitch', t.iosSwitchReason),
          reload: next.reload,
          token: () => target.currentUser!.getIdToken(true),
        );
        if (!ok) throw StateError('Locked');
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

  bool get _canName {
    final user=widget.owner;
    return user!=null && mayChooseHandle(user.providerData.map((p)=>p.providerId),user.emailVerified);
  }

  Future<void> _editHandle(String? initial) async {
    if(_busy || !_canName) return;
    final uid=widget.owner!.uid;
    final epoch=AppStartupService.epoch;
    bool current()=>mounted && widget.owner?.uid==uid && AppStartupService.currentUid==uid && AppStartupService.epoch==epoch;
    if(!current()) return;
    final api=HuzurApiService();
    try{
      await Navigator.of(context).push(MaterialPageRoute<String>(
        builder:(_)=>HandleEditor(initial:initial,current:current,save:(name) =>
          api.username(uid,claim:name,previous:initial))));
    }finally{
      api.close();
    }
  }

  late Future<String?> _name = _handle();
  bool? _wasCurrent;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = ModalRoute.isCurrentOf(context) != false;
    if (visible && _wasCurrent == false && _canName) {
      _name = _handle();
    }
    _wasCurrent = visible;
  }

  @override
  Widget build(BuildContext context) {
    if (!Platform.isIOS) return const SizedBox.shrink();
    final t = context.l10n;
    final enabled = widget.enabled && !_busy;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // A verification reload may rebuild Profile before the handle claim
      // completes on the route above. Read the name when Profile is visible.
      if (ModalRoute.isCurrentOf(context) != false && _canName)
        FutureBuilder<String?>(future: _name, builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const LinearProgressIndicator();
          if (snap.hasError) {
            return TextButton(onPressed: !enabled ? null :
                () => setState(() => _name = _handle()),
              child: Text([t.iosHandle, t.retry].join(' · ')));
          }
          final name=snap.data;
          return Card(color:CrystalInk.slate,child:ListTile(
            leading:const Icon(Icons.alternate_email_rounded,color:CrystalInk.champagne),
            title:name==null?Text(t.iosChoose):Text('@$name',textDirection:TextDirection.ltr,
              style:const TextStyle(fontWeight:FontWeight.w700)),
            subtitle:Text(name==null?t.handlePublicHint:t.iosHandle),
            trailing:Tooltip(message:t.editProfile,child:const Icon(Icons.edit_outlined)),
            onTap:enabled ? ()=>_editHandle(name) : null));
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
