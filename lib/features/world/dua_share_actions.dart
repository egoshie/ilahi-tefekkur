import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/services/dua_submission.dart';
import '../../core/services/huzur_api_service.dart';
import '../../core/services/quran_rewarded_ad_service.dart';
import '../../l10n/language.dart';
import '../rewards/rewarded_ad_preferences.dart';

// A bounded five-minute wait. Only a new authenticated status can grant credit.
const sharePollSeconds = [
  2,
  4,
  6,
  8,
  10,
  15,
  15,
  15,
  15,
  15,
  15,
  15,
  15,
  15,
  15,
  15,
  15,
  15,
  15,
  15,
  15,
  15,
  15
];

typedef ShareVideo = Future<RewardedAdOutcome> Function(
    bool Function() valid, Future<String> Function() reserve);
final shareVideoProvider = Provider<ShareVideo>((_) => (valid, reserve) =>
    QuranRewardedAdService.showReward(
        stillEligible: valid,
        readyToPresent: () =>
            valid() &&
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
        // Native bridge sets customRewardString once. Purpose lives at the server.
        reservePin: reserve));

class DuaShareActions extends ConsumerStatefulWidget {
  const DuaShareActions(
      {super.key,
      required this.uid,
      required this.api,
      required this.current,
      required this.draft,
      required this.confirm,
      required this.cancel,
      required this.sending});
  final String uid;
  final HuzurApiService api;
  final bool Function() current;
  final String Function() draft;
  final Future<void> Function(String?) confirm;
  final VoidCallback cancel;
  final bool sending;
  @override
  ConsumerState<DuaShareActions> createState() => _DuaShareActionsState();
}

class _DuaShareActionsState extends ConsumerState<DuaShareActions>
    with WidgetsBindingObserver {
  bool _busy = false, _enabled = false;
  String? _state, _credit, _message;
  int _tries = 0;
  bool _refreshOnResume = false;
  int _foreground = 0;
  Timer? _poll;
  bool get valid => mounted && widget.current();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (valid) unawaited(_load());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _foreground++;
    } else if (valid && !widget.sending) {
      if (_busy) {
        _refreshOnResume = true;
      } else {
        unawaited(_load());
      }
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _apply(Map<String, dynamic> data) {
    if (data['purpose'] != 'share-v1' ||
        !const ['ready', 'pending', 'available', 'premium']
            .contains(data['state']) ||
        (data['state'] == 'premium' &&
            (data['policy'] != 'ios207' || data['credit'] != null))) {
      throw const FormatException();
    }
    final credit = data['credit'];
    if (data['state'] == 'ready' &&
        (credit is! String ||
            !RegExp(r'^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$')
                .hasMatch(credit))) {
      throw const FormatException();
    }
    _state = data['state'];
    _credit = _state == 'ready' ? credit as String : null;
  }

  Future<void> _check(String uid) async {
    final generation = _foreground;
    await widget.api.requireDuaAds(uid, pin: false);
    if (!valid || widget.uid != uid || generation != _foreground) {
      throw DuaAdsBlocked.unavailable;
    }
  }

  Future<void> _load(
      {bool watch = false, bool preference = false, bool poll = false}) async {
    if (_busy || widget.sending || !valid) return;
    final t = context.l10n;
    final requestGeneration = _foreground;
    if (watch && (_state != 'available' || !_enabled)) return;
    _refreshOnResume = false;
    if (!poll) _tries = 0;
    _poll?.cancel();
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (preference) {
        await showRewardedAdPreferences(context, stillCurrent: () => mounted);
        if (!valid) return;
      }
      final api = widget.api, uid = widget.uid;
      // The public service switch cannot grant access. The authenticated
      // status determines the action and the write revalidates it atomically.
      await _check(uid);
      if (!valid || widget.uid != uid) return;
      if (watch) {
        if (!mounted) return;
        FocusScope.of(context).unfocus();
        final body = widget.draft().trim();
        if (body.length < 8 || body.length > 500) {
          _message = body.length < 8
              ? t.enterAtLeastCharacters
              : t.yourPrayerCanContainUpTo;
          return;
        }
        final prefs = await SharedPreferences.getInstance()
            .timeout(const Duration(seconds: 5));
        final country = prefs.getString('huzur_world_country_code') ?? 'TR';
        if (!valid) return;
        await DuaSubmission(uid).saveDraft(body, country);
        if (!valid) return;
        _apply(await api.checkShare(uid, body, country));
        bool eligible() =>
            valid && widget.uid == uid && widget.draft().trim() == body;
        if (!eligible() || _state != 'available') return;
        final shown = await ref.read(shareVideoProvider)(eligible, () async {
          if (!eligible()) throw StateError('session');
          await _check(uid);
          if (!eligible() ||
              (defaultTargetPlatform == TargetPlatform.iOS &&
                  WidgetsBinding.instance.lifecycleState !=
                      AppLifecycleState.resumed)) {
            throw StateError('Inactive share request');
          }
          final resp = await api.checkShare(uid, body, country, reserve: true);
          if (!eligible() ||
              resp['purpose'] != 'share-v1' ||
              resp['placement'] != QuranRewardedAdService.activePlacementId ||
              resp['state'] != 'reserved' ||
              resp['sid'] is! String ||
              !RegExp(r'^[0-9a-f]{48}$').hasMatch(resp['sid'])) {
            throw StateError('reservation');
          }
          return resp['sid'] as String;
        });
        if (!valid) return;
        await _check(uid);
        if (!valid || widget.uid != uid) return;
        if (shown.result != RewardedAdResult.earned) {
          _message = shown.result == RewardedAdResult.dismissed
              ? t.shareSkipped
              : t.shareNoAd;
        }
      }
      // Even an earned SDK event never grants credit or publishes content.
      final data = await api.shareStatus(uid);
      if (!valid || requestGeneration != _foreground || widget.uid != uid) {
        return;
      }
      _apply(data);
      if (_state == 'premium') {
        _message = null;
        return;
      }
      if (_credit != null) {
        _message = null;
        return;
      }
      _enabled = await QuranRewardedAdService.adsAllowed()
          .timeout(const Duration(seconds: 4));
    } catch (e) {
      _state = null;
      _credit = null;
      _message = switch (e) {
        HuzurApiException(apiCode: 'policy_unavailable') =>
          t.sharePolicyUpdating,
        DuaAdsBlocked.paused => t.duaAdsPaused,
        HuzurApiException(
          statusCode: 403,
          serverDetail: 'share_pilot_required'
        ) =>
          t.iosPilotOnly,
        DuaAdsBlocked.unavailable => t.duaAdsCheckFailed,
        HuzurApiException(statusCode: 503, serverDetail: 'share_unavailable') =>
          t.duaAdsPaused,
        _ => switch (e is HuzurApiException ? e.statusCode : 0) {
            401 => t.aiSessionFailed,
            403 => t.accessRestricted,
            422 => t.submissionRejected,
            429 => t.hourlyPostingLimitReached,
            _ => t.shareUnavailable
          }
      };
    } finally {
      if (mounted) setState(() => _busy = false);
      if (valid &&
          _refreshOnResume &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(_load());
      } else if (valid &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          _state == 'pending' &&
          _tries < sharePollSeconds.length) {
        _poll = Timer(Duration(seconds: sharePollSeconds[_tries++]), () {
          if (valid) unawaited(_load(poll: true));
        });
      }
    }
  }

  Future<void> _confirm() async {
    final credit = _credit;
    final direct = _state == 'premium';
    if (!valid || (!direct && credit == null) || _busy || widget.sending) {
      return;
    }
    setState(() => _busy = true);
    try {
      if (!direct) await _check(widget.uid);
      if (valid && _credit == credit) await widget.confirm(credit);
    } on DuaAdsBlocked {
      // Refresh below; a ready credit stays on the server.
    } finally {
      if (mounted) setState(() => _busy = false);
      if (valid && !widget.sending) await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final direct = _state == 'premium',
        ready = _state == 'ready' || direct,
        can = _state == 'available',
        busy = _busy || widget.sending;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
          liveRegion: true,
          child: Text(
              direct
                  ? t.sharePremiumDirect
                  : ready
                      ? t.shareReady
                      : _state == 'pending'
                          ? t.sharePending
                          : t.shareRule,
              style: const TextStyle(height: 1.45, color: Colors.white))),
      if (_message != null)
        Text(_message!, style: const TextStyle(color: Color(0xffffddaa))),
      if (can && !_enabled) Text(t.adPreferencesBody(t.disabledLabel)),
      const SizedBox(height: 10),
      FilledButton(
          onPressed: busy
              ? null
              : ready
                  ? _confirm
                  : () => _load(
                      watch: can && _enabled, preference: can && !_enabled),
          style: FilledButton.styleFrom(
              minimumSize: const Size(44, 50),
              backgroundColor: const Color(0xffe8cca0),
              foregroundColor: const Color(0xff101823)),
          child: Text(widget.sending
              ? t.sharing
              : busy
                  ? t.checkingShort
                  : ready
                      ? t.postPrayer
                      : can
                          ? (_enabled ? t.shareOne : t.enableAds)
                          : t.retry)),
      TextButton(
          onPressed: widget.sending ? null : widget.cancel,
          child: Text(t.cancel))
    ]);
  }
}
