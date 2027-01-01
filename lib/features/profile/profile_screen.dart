import '../../core/theme/glass_container.dart';
import '../../core/theme/crystal_ink.dart';
import '../../core/services/community_push_service.dart';
import '../ai_huzur/adaptive_cloud.dart';
import '../ai_huzur/adaptive_memory.dart';
import '../../core/services/dua_submission.dart';
import '../rewards/huzur_rewards.dart';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart';
import 'display_name.dart';
import 'ios_accounts.dart';
import 'ios_email_change.dart';
import '../../core/theme/special_badge.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'developer_story.dart';
import '../../core/services/dhikr_sync_service.dart';
import '../ai_huzur/chat_memory.dart';
import '../../core/services/quran_background_audio_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/services/app_startup_service.dart';
import '../../core/services/pricing_and_premium_service.dart';
import '../../l10n/language.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'account_legal_links.dart';
import 'package:flutter/material.dart';

import '../../core/services/huzur_api_service.dart';
import '../ai_huzur/ai_privacy_consent.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.session, this.supportFor});
  final String? supportFor;
  final Stream<User?>? session;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final HuzurApiService _api = HuzurApiService();
  late Stream<User?> _session =
      widget.session ?? AppStartupService.authChanges();
  bool _busy = false;
  String? _consentUid;
  Future<bool>? _consentFuture;

  @override
  void initState() {
    super.initState();
    final uid = widget.supportFor;
    if (uid != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) _support(uid);
      });
    }
  }

  UserInfo? _appleInfo(User user) {
    for (final info in user.providerData) {
      if (info.providerId == 'apple.com') return info;
    }
    return null;
  }

  String _displayName(User user) {
    final apple = _appleInfo(user);
    final value = (user.displayName ?? apple?.displayName ?? '').trim();
    return value;
  }

  String _email(User user) {
    final apple = _appleInfo(user);
    final value = (user.email ?? apple?.email ?? '').trim();
    return value.isEmpty ? context.l10n.emailUnavailable : value;
  }

  Future<bool> _consentFor(String uid) {
    if (_consentUid != uid || _consentFuture == null) {
      _consentUid = uid;
      _consentFuture = AiPrivacyConsent.hasConsent(uid);
    }
    return _consentFuture!;
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(value)),
    );
  }

  Future<OAuthCredential> _googleCredential(String? expectedUid) async {
    if (!Platform.isAndroid || AppStartupService.currentUid != expectedUid) {
      throw StateError('Session changed');
    }
    const channel = MethodChannel('com.ilahi.tefekkur/google');
    final id = await channel
        .invokeMethod<String>('credential')
        .timeout(const Duration(minutes: 2));
    if (!mounted ||
        id == null ||
        id.isEmpty ||
        AppStartupService.currentUid != expectedUid) {
      throw StateError('Credential unavailable');
    }
    return GoogleAuthProvider.credential(idToken: id);
  }

  Future<void> _google({User? link}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final auth = AppStartupService.auth;
      if (link == null) {
        if (!mounted || AppStartupService.currentUid != null) return;
        await auth
            .signInWithCredential(await _googleCredential(null))
            .timeout(const Duration(minutes: 2));
      } else {
        final t = context.l10n;
        final agreed = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
                    title: Text(t.linkProvider),
                    content: Text(t.linkWarning),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(c, false),
                          child: Text(t.cancel)),
                      FilledButton(
                          onPressed: () => Navigator.pop(c, true),
                          child: Text(t.linkProvider))
                    ]));
        if (agreed != true ||
            !mounted ||
            link.uid != AppStartupService.currentUid) {
          return;
        }
        final apple = _appleInfo(link) != null;
        final verified = await (apple
                ? link.reauthenticateWithProvider(AppleAuthProvider())
                : link.reauthenticateWithCredential(
                    await _googleCredential(link.uid)))
            .timeout(const Duration(minutes: 2));
        if (verified.user?.uid != link.uid ||
            link.uid != AppStartupService.currentUid) {
          return;
        }
        if (apple) {
          await link
              .linkWithCredential(await _googleCredential(link.uid))
              .timeout(const Duration(minutes: 2));
        } else {
          await link
              .linkWithProvider(AppleAuthProvider()
                ..addScope('name')
                ..addScope('email'))
              .timeout(const Duration(minutes: 2));
        }
        if (link.uid == AppStartupService.currentUid) await link.reload();
      }
    } catch (_) {
      if (mounted) _message(context.l10n.providerError);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<UserCredential?> _reauthenticate(User user, AppleAuthProvider apple) async {
    if (_appleInfo(user) != null) {
      return user.reauthenticateWithProvider(apple).timeout(const Duration(minutes: 2));
    }
    if (Platform.isIOS && AppStartupService.passwordUser(user)) {
      final value = await confirmPassword(context, user);
      if (value == null || AppStartupService.currentUid != user.uid) return null;
      return value;
    }
    return user.reauthenticateWithCredential(await _googleCredential(user.uid))
        .timeout(const Duration(minutes: 2));
  }

  Future<void> _support(String uid) async {
    if (_busy || AppStartupService.currentUid != uid) return;
    setState(() => _busy = true);
    final t = context.l10n;
    try {
      FocusManager.instance.primaryFocus?.unfocus();
      final agreed = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
                  scrollable: true,
                  title: Text(t.purchaseSupport),
                  content: Text(t.caseConfirm),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(c, false),
                        child: Text(t.cancel)),
                    FilledButton(
                        onPressed: () => Navigator.pop(c, true),
                        child: Text(
                            MaterialLocalizations.of(c).continueButtonLabel))
                  ]));
      if (!mounted || agreed != true || AppStartupService.currentUid != uid) {
        return;
      }
      final user = AppStartupService.auth.currentUser!;
      final checked = await _reauthenticate(user, AppleAuthProvider());
      if (!mounted ||
          checked?.user?.uid != uid ||
          AppStartupService.currentUid != uid) {
        return;
      }
      await user.getIdToken(true).timeout(const Duration(seconds: 10));
      if (!mounted || AppStartupService.currentUid != uid) return;
      final id = await _api.supportReference(uid);
      if (!mounted || AppStartupService.currentUid != uid) return;
      await showDialog<void>(
          context: context,
          builder: (c) => PurchaseSupportDialog(reference: id));
    } on FirebaseAuthException {
      if (mounted && AppStartupService.currentUid == uid) {
        _message(t.providerError);
      }
    } catch (_) {
      if (mounted && AppStartupService.currentUid == uid) {
        _message('${t.submissionService} · huzurapp@outlook.com');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signInWithApple() async {
    if (_busy) return;

    setState(() => _busy = true);

    try {
      final provider = AppleAuthProvider()
        ..addScope('email')
        ..addScope('name');

      await AppStartupService.auth
          .signInWithProvider(provider)
          .timeout(const Duration(minutes: 2));
    } on FirebaseAuthException catch (error) {
      final message = error.code == 'canceled'
          ? appText.signInWasCanceled
          : appText.couldNotSignInWithAppleShort;
      _message(message);
    } catch (_) {
      _message(appText.anUnexpectedErrorOccurredDuringSign);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changeConsent(User user, bool enabled) async {
    if (_busy) return;

    try {
      if (enabled) {
        final accepted = await AiPrivacyConsent.ensureConsent(
          context,
          user.uid,
        );
        if (!mounted) return;

        setState(() {
          _consentFuture = Future<bool>.value(accepted);
        });

        _message(
          accepted
              ? appText.aiDataSharingConsentSaved
              : appText.aiDataSharingDeclined,
        );
      } else {
        await AiPrivacyConsent.setConsent(user.uid, false);
        if (!mounted) return;

        setState(() {
          _consentFuture = Future<bool>.value(false);
        });

        _message(
          appText.consentWithdrawnNoNewAiRequests,
        );
      }
    } catch (_) {
      _message(appText.couldNotSaveYourPrivacyChoice);
    }
  }

  Future<void> _signOut() async {
    if (_busy) return;

    setState(() => _busy = true);

    try {
      final leaving = AppStartupService.auth;
      final departing = leaving.currentUser?.uid;
      final epoch = AppStartupService.epoch;
      final uid = AppStartupService.currentUid;
      if (uid != null) {
        AdaptiveCloud.cancel(uid);
        await CommunityPushService.instance.retireToken(uid);
        if (AppStartupService.currentUid != uid) return;
      }
      if (epoch != AppStartupService.epoch || leaving.currentUser?.uid != departing) return;
      await leaving
          .signOut()
          .timeout(const Duration(seconds: 30));
      if (mounted && ModalRoute.of(context)?.isCurrent == true &&
          AppStartupService.currentUid == null) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      _message(appText.couldNotSignOutTryAgain);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteAccount(User user, {bool pending=false}) async {
    if (_busy || ModalRoute.of(context)?.isCurrent != true) return;
    final epoch = AppStartupService.epoch;
    bool sameSession() => AppStartupService.epoch == epoch &&
        (pending
            ? AppStartupService.pendingVerification &&
                AppStartupService.auth.currentUser?.uid == user.uid
            : AppStartupService.currentUid == user.uid);
    // The first prompt only explains deletion. Validate the live session
    // after that prompt and before requesting any credential or doing work.
    FocusScope.of(context).unfocus();
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          scrollable: true,
          backgroundColor: CrystalInk.slate,
          title: Text(
            dialogContext.l10n.deleteYourAccount,
            style: const TextStyle(color: Colors.white),
          ),
          content: Text(
            dialogContext.l10n.thisPermanentlyDeletesYourHuzurAccount,
            style: const TextStyle(color: Colors.white70, height: 1.45),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(
                dialogContext.l10n.cancel,
                style: const TextStyle(color: Colors.white70),
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFB64235),
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(dialogContext.l10n.deleteAccount),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted || _busy || !sameSession() ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }

    setState(() => _busy = true);

    try {
      if(pending) {
        bool active() => mounted && sameSession();
        if(!active()) return;
        final proof=await confirmPassword(context,user,pending:true);
        if(proof==null || proof.user?.uid!=user.uid || !active()) return;
        await user.reload().timeout(const Duration(seconds:15));
        if(!active()) return;
        await _api.cancelPendingActivation(user.uid);
        if(!active()) return;
        await user.delete().timeout(const Duration(seconds:30));
        return;
      }
      final provider = AppleAuthProvider()
        ..addScope('email')
        ..addScope('name');

      // Apple'dan yeni bir yetkilendirme kodu al.
      final apple = _appleInfo(user) != null;
      final reauthenticated = await _reauthenticate(user, provider);
      if (reauthenticated == null || !mounted || !sameSession()) return;
      if (reauthenticated.user?.uid != user.uid ||
          AppStartupService.currentUid != user.uid) {
        throw StateError('Account changed during reauthentication');
      }

      final authorizationCode =
          reauthenticated.additionalUserInfo?.authorizationCode?.trim();

      if (apple && (authorizationCode == null || authorizationCode.isEmpty)) {
        throw StateError(
          appText.couldNotGetTheAppleAuthorization,
        );
      }

      // Önce geliştiricinin kontrolündeki sunucu verilerini sil.
      // Bu adım başarısızsa Apple/Firebase hesabı silinmez; kullanıcı tekrar deneyebilir.
      await CommunityPushService.instance.retireToken(user.uid);
      if (!sameSession()) return;
      await _api.deleteMyAccount(expectedUid: user.uid);
      if (AppStartupService.currentUid != user.uid) {
        throw StateError('Account changed during deletion');
      }

      // Sunucu temizliği tamamlandıktan sonra Sign in with Apple yetkisini iptal et.
      if (apple) {
        await AppStartupService.auth
            .revokeTokenWithAuthorizationCode(
              authorizationCode!,
            )
            .timeout(const Duration(seconds: 30));
      }
      // Ardından Firebase Authentication hesabını sil.
      if (AppStartupService.currentUid != user.uid) {
        throw StateError('Account changed before deletion');
      }
      await user.delete().timeout(const Duration(seconds: 30));

      // Bu hesaba ait yerel AI iznini ve AI kullanım sayacını temizle.
      await Future.wait([
        AdaptiveCloud.unlink(user.uid),
        AdaptiveMemory.clear(user.uid),
        ChatMemory(user.uid).clear(),
        DuaSubmission(user.uid).clear(),
        HuzurApiService.clearCommentRetries(user.uid),
        AiPrivacyConsent.clearForAccount(user.uid),
        AccountQuestionRewards.clearForAccount(user.uid),
        LastVerifiedPremium.clearForAccount(user.uid),
        DhikrSyncService.clearForAccount(user.uid),
      ]).timeout(const Duration(seconds: 12));
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(QuranBackgroundAudioNotifier.counterKey(user.uid));

      if (mounted && ModalRoute.of(context)?.isCurrent == true &&
          AppStartupService.currentUid == null) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } on HuzurApiException catch (error) {
      _message(error.apiCode=='recent_login_required' || error.statusCode==401
          ? appText.securityVerificationRequiredTryAgain : appText.couldNotCompleteThisActionTry);
    } on FirebaseAuthException catch (error) {
      final message = error.code == 'requires-recent-login'
          ? appText.securityVerificationRequiredTryAgain
          : appText.couldNotDeleteAccountTryAgain(error.code);
      _message(message);
    } catch (error) {
      debugPrint('Account deletion: ${error.runtimeType}');
      _message(appText.couldNotCompleteThisActionTry);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _card(Widget child) {
    return GlassContainer(
      borderRadius: 28,
      padding: const EdgeInsets.all(18),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }

  Widget _buildSignedOut() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const LanguageSelector(),
        const DeveloperStoryCard(),
        const RewardsLink(),
        const ScriptureLicenses(),
        _card(
          Column(
            children: [
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: CrystalInk.champagne.withValues(alpha: 0.12),
                ),
                child: const Icon(
                  Icons.person_outline_rounded,
                  color: CrystalInk.champagne,
                  size: 39,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                context.l10n.myHuzurProfile,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 9),
              Text(
                Platform.isAndroid
                    ? context.l10n.googleLogin
                    : context.l10n.iosAccountIntro,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 22),
              if (Platform.isIOS) ...[
                AccountAccess(enabled: !_busy),
                const AccountLegalLinks(),
                const SizedBox(height: 12),
                AccountSwitcher(key: const ValueKey('out'), enabled: !_busy),
                const SizedBox(height: 12),
              ],
              if (Platform.isAndroid)
                OutlinedButton.icon(
                    onPressed: _busy ? null : () => _google(),
                    icon: const Icon(Icons.login),
                    label: Text(context.l10n.googleLogin)),
              ConstrainedBox(
                constraints: const BoxConstraints(
                    minHeight: 52, minWidth: double.infinity),
                child: ElevatedButton.icon(
                  onPressed: _busy ? null : _signInWithApple,
                  icon: const Icon(Icons.apple),
                  label: Text(
                    _busy
                        ? context.l10n.connecting
                        : context.l10n.continueWithApple,
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSignedIn(User user) {
    final name = _displayName(user);
    final email = _email(user);
    final consentFuture = _consentFor(user.uid);

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 34),
      children: [
        const LanguageSelector(),
        const DeveloperStoryCard(),
        const RewardsLink(),
        const ScriptureLicenses(),
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 58,
                    height: 58,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [
                          Color(0xFFFFD27A),
                          CrystalInk.champagne,
                        ],
                      ),
                    ),
                    child: const Icon(
                      Icons.person_rounded,
                      color: Color(0xFF20170D),
                      size: 30,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: DisplayName(user.uid,
                        key: ValueKey(user.uid), initial: name),
                  ),
                ],
              ),
              if (Platform.isIOS) ...[
                Consumer(builder:(context,ref,_) {
                  final premium=ref.watch(premiumServiceProvider);
                  if(premium.accountUid != user.uid || !premium.isPremium || premium.isEntitlementPending) {
                    return const SizedBox.shrink();
                  }
                  if (premium.isDeveloper) {
                    return const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: DeveloperProfileBadge(),
                    );
                  }
                  return Padding(padding: const EdgeInsets.only(top:10),child:
                    Wrap(crossAxisAlignment:WrapCrossAlignment.center,spacing:6,
                      children:[const SpecialBadge(), Text(context.l10n.premiumName)]));
                }),
                const SizedBox(height: 16),
                AccountSwitcher(
                  key: ValueKey('accounts-${user.uid}'),
                  enabled: !_busy, owner: user,
                ),
              ],
              if (Platform.isAndroid &&
                  user.providerData
                          .where((p) => {'google.com', 'apple.com'}
                              .contains(p.providerId))
                          .length ==
                      1)
                TextButton(
                    onPressed: _busy ? null : () => _google(link: user),
                    child: Text(
                        "${context.l10n.linkProvider} · ${_appleInfo(user) == null ? 'Apple' : 'Google'}")),
              const SizedBox(height: 22),
              TextButton.icon(
                  onPressed: _busy ? null : () => _support(user.uid),
                  icon: const Icon(Icons.support_agent_outlined),
                  label: Text(context.l10n.purchaseSupport)),
              Text(
                context.l10n.emailAddress,
                style: const TextStyle(
                  color: CrystalInk.champagne,
                  fontSize: 10,
                  letterSpacing: 1,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 7),
              SelectableText(
                email,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
              if (Platform.isIOS && user.emailVerified && user.email != null && AppStartupService.passwordUser(user))
                TextButton.icon(
                  icon: const Icon(Icons.edit_outlined, size:18),
                  label: Text(context.l10n.iosChangeEmail),
                  onPressed: _busy ? null : () async {
                    if (AppStartupService.currentUid!=user.uid) return;
                    final session = EmailChangeSession.forUser(user);
                    final updated=await Navigator.push<bool>(context,MaterialPageRoute(
                      builder: (_) => ChangeEmailPage(session:session)));
                    if (mounted && updated==true && AppStartupService.currentUid==user.uid) {
                      _message(context.l10n.iosAddressUpdated);
                    }
                  }),
              const SizedBox(height: 8),
              if (_appleInfo(user) != null)
              Text(
                context.l10n.ifYouChoseHideMyEmail,
                style: const TextStyle(
                  color: Colors.white54,
                  fontSize: 11,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.shield_outlined,
                    color: CrystalInk.champagne,
                    size: 21,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      context.l10n.aiPrivacySettings,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                context.l10n.manageConsentForSharingYourQuestion,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 10),
              FutureBuilder<bool>(
                future: consentFuture,
                builder: (context, snapshot) {
                  final ready =
                      snapshot.connectionState == ConnectionState.done;
                  return SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: snapshot.data ?? false,
                    onChanged: ready && !_busy
                        ? (value) => _changeConsent(user, value)
                        : null,
                    activeThumbColor: CrystalInk.champagne,
                    title: Text(
                      snapshot.data == true
                          ? context.l10n.consentGranted
                          : context.l10n.consentOff,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    subtitle: Text(
                      context.l10n.withConsentOffNoNewAi,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 11,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _card(
          Column(
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.logout_rounded,
                  color: Colors.white70,
                ),
                title: Text(
                  context.l10n.signOut,
                  style: const TextStyle(color: Colors.white),
                ),
                onTap: _busy ? null : _signOut,
              ),
              Divider(color: Colors.white.withValues(alpha: 0.12)),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.delete_forever_outlined,
                  color: Color(0xFFFF8175),
                ),
                title: Text(
                  context.l10n.deleteMyAccount,
                  style: const TextStyle(
                    color: Color(0xFFFF8175),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  context.l10n.permanentlyDeletesYourHuzurAccountAnd,
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 11,
                  ),
                ),
                onTap: _busy ? null : () => _deleteAccount(user),
              ),
            ],
          ),
        ),
        if (_busy) ...[
          const SizedBox(height: 18),
          const Center(
            child: CircularProgressIndicator(
              color: CrystalInk.champagne,
              strokeWidth: 2,
            ),
          ),
        ],
      ],
    );
  }

  @override
  void dispose() {
    _api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CrystalInk.night,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          context.l10n.myProfile,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              CrystalInk.night,
              Color(0xff212f46),
              CrystalInk.night,
            ],
          ),
        ),
        child: StreamBuilder<User?>(
          stream: _session,
          builder: (context, snapshot) {
            if (snapshot.hasError ||
                snapshot.connectionState == ConnectionState.waiting) {
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  const LanguageSelector(),
                  const DeveloperStoryCard(),
                  const ScriptureLicenses(),
                  if (snapshot.hasError) ...[
                    Text(context.l10n.profileUnavailable,
                        textAlign: TextAlign.center),
                    TextButton.icon(
                        onPressed: () => setState(
                            () => _session = AppStartupService.authChanges()),
                        icon: const Icon(Icons.refresh),
                        label: Text(context.l10n.retry))
                  ] else
                    const LinearProgressIndicator(color: CrystalInk.champagne),
                ],
              );
            }

            final user = snapshot.data;
            if (user != null && AppStartupService.pendingVerification) {
              return ListView(padding: const EdgeInsets.all(20), children: [
                AccountAccess(key: ValueKey(user.uid), enabled: !_busy, pending: true),
                TextButton.icon(onPressed:_busy?null:()=>_deleteAccount(user,pending:true),
                  icon:const Icon(Icons.delete_forever_outlined),label:Text(context.l10n.deleteMyAccount)),
                AccountSwitcher(key: ValueKey('pending-${user.uid}'), enabled: !_busy, owner: user),
                TextButton(onPressed: _busy ? null : _signOut,
                  child: Text(context.l10n.signOut)),
              ]);
            }
            if (user == null || AppStartupService.accountUid(user) == null) {
              return _buildSignedOut();
            }

            return _buildSignedIn(user);
          },
        ),
      ),
    );
  }
}

class PurchaseSupportDialog extends StatelessWidget {
  const PurchaseSupportDialog({super.key, required this.reference});
  final String reference;

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    return AlertDialog(
        scrollable: true,
        title: Text(t.purchaseSupport),
        content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.caseNotice),
              const SizedBox(height: 16),
              Text(t.caseHeading,
                  style: Theme.of(context).textTheme.labelLarge),
              Text(reference, textDirection: TextDirection.ltr),
              TextButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: reference));
                    if (context.mounted) {
                      SemanticsService.sendAnnouncement(
                          View.of(context),
                          MaterialLocalizations.of(context).copyButtonLabel,
                          Directionality.of(context));
                    }
                  },
                  icon: const Icon(Icons.copy_rounded),
                  label: Text(t.caseCopy)),
              const Text('huzurapp@outlook.com',
                  textDirection: TextDirection.ltr),
            ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(MaterialLocalizations.of(context).closeButtonLabel))
        ]);
  }
}
