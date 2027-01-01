import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../rewards/rewarded_ad_preferences.dart';
import '../../core/theme/glass_container.dart';
import '../../core/services/app_startup_service.dart';
import '../../core/services/huzur_api_service.dart';
import '../../core/services/quran_rewarded_ad_service.dart';
import '../../l10n/language.dart';

const pinPollSeconds = [
  2,
  3,
  5,
  8,
  12,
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

class DuaPinState {
  final String id;
  final int ads, remaining, expiresAt, resetsAt;
  final int? pinnedUntil;
  final bool waiting;
  final int slots, serverMs;
  bool get canStart =>
      !waiting &&
      pinnedUntil == null &&
      remaining > 0 &&
      slots >= 2 - ads &&
      ads < 2 &&
      expiresAt > serverMs;
  const DuaPinState(this.id, this.ads, this.remaining, this.expiresAt,
      this.resetsAt, this.pinnedUntil, this.waiting, this.slots, this.serverMs);

  factory DuaPinState.parse(Map<String, dynamic> value) {
    final id = value['id'];
    final ads = value['ads'];
    final remaining = value['remaining'];
    final expires = value['expires_at'];
    final resets = value['resets_at'];
    final waiting = value["waiting"], slots = value["slots"];
    if (waiting is! bool ||
        slots is! int ||
        slots < 0 ||
        slots > 4 ||
        value["server_ms"] is! int) {
      throw const FormatException();
    }
    final now = value['server_ms'] as int;
    final pinned = value['pinned_until'];
    if (id is! String ||
        !RegExp(r'^[a-f0-9]{48}$').hasMatch(id) ||
        ads is! int ||
        ads < 0 ||
        ads > 2 ||
        remaining is! int ||
        remaining < 0 ||
        remaining > 2 ||
        expires is! int ||
        resets is! int ||
        now <= 0 ||
        expires <= now ||
        expires > resets ||
        resets - now > const Duration(days: 1).inMilliseconds ||
        (ads == 2) != (pinned != null) ||
        (pinned != null &&
            (pinned is! int ||
                waiting ||
                pinned <= now ||
                pinned - now > const Duration(hours: 5).inMilliseconds))) {
      throw const FormatException('Invalid pin state');
    }
    return DuaPinState(id, ads, remaining, expires, resets, pinned as int?,
        waiting, slots, now);
  }
}

// Read the current identity at each async boundary, including native ad callbacks.
final pinSessionProvider =
    Provider<String? Function()>((ref) => () => AppStartupService.currentUid);

class DuaPinPanel extends ConsumerStatefulWidget {
  final HuzurApiService api;
  final String uid, postId;
  const DuaPinPanel({
    super.key,
    required this.api,
    required this.uid,
    required this.postId,
  });

  @override
  ConsumerState<DuaPinPanel> createState() => _DuaPinPanelState();
}

class _DuaPinPanelState extends ConsumerState<DuaPinPanel>
    with WidgetsBindingObserver {
  DuaPinState? _state;
  bool _busy = false;
  String? _error;
  Timer? _poll, _deadline;
  int _polls = 0;
  bool? _allowed;
  bool _editing = false;
  bool _preferenceError = false;
  bool _committing = false;
  int _preferenceRead = 0;
  int _foreground = 0;
  bool _refreshOnResume = false;
  bool get _valid => mounted && ref.read(pinSessionProvider)() == widget.uid;

  Future<void> _readPreference() async {
    final pass = ++_preferenceRead;
    try {
      final value = await QuranRewardedAdService.adsAllowed();
      if (_valid && pass == _preferenceRead) {
        setState(() {
          _allowed = value;
          _preferenceError = false;
        });
      }
    } catch (_) {
      if (_valid && pass == _preferenceRead) {
        setState(() {
          _allowed = null;
          _preferenceError = true;
        });
      }
    }
  }

  Future<void> _preferences() async {
    if (_editing || _busy || !_visible) return;
    _preferenceRead++;
    setState(() => _editing = true);
    try {
      final enabled =
          await showRewardedAdPreferences(context, stillCurrent: () => _valid);
      if (!_valid || enabled == null) return;
      setState(() {
        _allowed = enabled;
        _preferenceError = false;
      });
      // Changing a preference never issues a ticket or starts a video.
      if (_error != null || _state == null) await _refresh();
    } catch (_) {
      if (_valid) setState(() => _preferenceError = true);
    } finally {
      if (mounted) setState(() => _editing = false);
    }
  }

  bool get _visible => _valid && ModalRoute.of(context)?.isCurrent == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_visible) {
        unawaited(_readPreference());
        unawaited(_refresh());
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _deadline?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _foreground++;
    } else if (_visible && !_editing) {
      unawaited(_readPreference());
      if (_busy) {
        _refreshOnResume = true;
      } else {
        unawaited(_refresh());
      }
    }
  }

  Future<void> _check(String uid) async {
    final generation = _foreground;
    await widget.api.requireDuaAds(uid, pin: true);
    if (!_visible || uid != widget.uid || generation != _foreground) {
      throw DuaAdsBlocked.unavailable;
    }
  }

  // Never infer progress from a device callback. The two distinct, signed
  // orders may arrive after the video closes or after a lost HTTP response.
  Future<void> _refresh({bool watch = false, bool poll = false}) async {
    final previous = _state;
    if (!_visible ||
        _busy ||
        (watch &&
            (_editing ||
                _allowed != true ||
                _preferenceError ||
                previous?.canStart != true ||
                _error != null))) {
      return;
    }
    final t = context.l10n;
    _poll?.cancel();
    _deadline?.cancel();
    _refreshOnResume = false;
    final uid = widget.uid;
    if (!poll) _polls = 0;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _check(uid);
      if (!_visible || widget.uid != uid) return;
      RewardedAdOutcome? outcome;
      if (watch && previous != null) {
        outcome = await QuranRewardedAdService.showReward(
          stillEligible: () => _visible && widget.uid == uid,
          readyToPresent: () =>
              _visible &&
              WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed,
          pinPresentation: (sid,started) async {
            if(AppStartupService.currentUid!=uid) return;
            final client=HuzurApiService();
            try {await client.pinPresentation(previous.id,uid,sid,started);}
            finally {client.close();}
          },
          reservePin: () async {
            await _check(uid);
            if (!_visible ||
                widget.uid != uid ||
                _allowed != true ||
                _committing ||
                WidgetsBinding.instance.lifecycleState !=
                    AppLifecycleState.resumed) {
              throw StateError('Inactive pin request');
            }
            setState(() => _committing = true);
            final issued = await widget.api
                .issueDuaPinAd(previous.id, widget.uid, previous.ads + 1)
                .timeout(const Duration(seconds: 18));
            if (!_visible ||
                issued['id'] != previous.id ||
                issued['step'] != previous.ads + 1 ||
                issued['placement'] !=
                    QuranRewardedAdService.activePlacementId) {
              throw const FormatException();
            }
            return issued['sid'] as String;
          },
        );
        if (!_valid) return;
        setState(() => _committing = false);
        await _readPreference();
        if (!_valid) return;
        await _check(uid);
        if (!_visible || widget.uid != uid) return;
      }
      final raw = await (previous == null
              ? widget.api.beginDuaPin(widget.postId, widget.uid)
              : widget.api.duaPinStatus(previous.id, widget.uid))
          .timeout(const Duration(seconds: 18));
      if (!_valid) return;
      final next = DuaPinState.parse(raw);
      if (raw['post_id'] != widget.postId ||
          (previous != null &&
              (next.id != previous.id || next.ads < previous.ads))) {
        throw const FormatException();
      }
      setState(() {
        _state = next;
        if (outcome != null &&
            outcome.result != RewardedAdResult.disabled &&
            !next.waiting &&
            next.ads == previous?.ads) {
          _error = t.pinUnavailable;
        }
      });
      if (next.waiting && _polls < pinPollSeconds.length) {
        _poll = Timer(Duration(seconds: pinPollSeconds[_polls++]), () {
          if (_visible &&
              WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed) {
            unawaited(_refresh(poll: true));
          }
        });
      }
      final end = next.pinnedUntil ?? next.expiresAt;
      _deadline = Timer(Duration(milliseconds: end - next.serverMs), () {
        if (_valid && !_busy) {
          setState(() {
            _state = null;
            _error = t.pinIneligible;
          });
        }
      });
    } catch (e) {
      if (_valid) {
        setState(() {
          if (e is DuaAdsBlocked) _state = null;
          _error = switch (e) {
            DuaAdsBlocked.paused => t.duaAdsPaused,
            DuaAdsBlocked.unavailable => t.duaAdsCheckFailed,
            HuzurApiException(statusCode: 409) => t.pinIneligible,
            HuzurApiException(statusCode: 429) => t.pinQuota,
            HuzurApiException(statusCode: 403) => t.accessRestricted,
            _ => t.pinUnavailable,
          };
          if (e is HuzurApiException && e.statusCode == 409) _state = null;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _committing = false;
        });
        if (_refreshOnResume &&
            _visible &&
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed) {
          unawaited(_refresh());
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_committing,
      child: DuaPinSheet(
        state: _valid ? _state : null,
        busy: _busy,
        committing: _committing,
        allowed: _allowed == true,
        onPreferences: _editing ? null : _preferences,
        error: !_valid
            ? context.l10n.pinUnavailable
            : _preferenceError
                ? context.l10n.couldNotSaveYourAdPreference
                : _error,
        onRefresh: () async {
          await _readPreference();
          if (_visible) await _refresh();
        },
        onWatch: () => _refresh(watch: true),
      ));
}

/// Stateless so that the status, button availability and accessibility tree
/// are always rendered from one validated server snapshot.
class DuaPinSheet extends StatelessWidget {
  const DuaPinSheet(
      {super.key,
      this.allowed = true,
      this.committing = false,
      this.onPreferences,
      required this.state,
      required this.busy,
      required this.error,
      required this.onRefresh,
      required this.onWatch});
  final DuaPinState? state;
  final bool allowed, committing;
  final VoidCallback? onPreferences;
  final bool busy;
  final String? error;
  final VoidCallback onRefresh, onWatch;

  static const _gold = Color(0xffe7ca94);
  static const _ink = Color(0xff111620);
  static const _body = Color(0xfff7f2ea);
  static const _soft = Color(0xffc8ced9);

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final s = state;
    final pinned = s?.pinnedUntil != null;
    String local(int ms) => MaterialLocalizations.of(context).formatTimeOfDay(
          TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(ms)),
          alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
        );
    Widget line(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            Expanded(child: Text(label, style: const TextStyle(color: _soft))),
            const SizedBox(width: 12),
            Flexible(
                child: Text('\u2068$value\u2069',
                    style: const TextStyle(
                        color: _body, fontWeight: FontWeight.w600))),
          ]),
        );
    final optedOut = !allowed && !pinned && s?.canStart == true;
    final message = error ??
        (optedOut ? t.pinOptedOut : null) ??
        (s?.waiting == true
            ? t.pinPending
            : s != null && !pinned && !s.canStart
                ? t.pinQuota
                : null);
    return GlassContainer(
      borderRadius: 30,
      enableBlur: true,
      blurSigma: 15,
      gradientColors: const [
        Color(0xf02a303e),
        Color(0xf0111520),
        Color(0xfb0f1119)
      ],
      borderColor: const Color(0x40ebcb8f),
      child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 20),
            child: DefaultTextStyle(
              style:
                  (Theme.of(context).textTheme.bodyMedium ?? const TextStyle())
                      .copyWith(fontSize: 15, height: 1.4, color: _body),
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                        child: Container(
                            width: 34,
                            height: 4,
                            decoration: BoxDecoration(
                                color: Colors.white24,
                                borderRadius: BorderRadius.circular(3)))),
                    const SizedBox(height: 14),
                    Row(children: [
                      const CircleAvatar(
                          backgroundColor: Color(0x22ebcb8f),
                          foregroundColor: _gold,
                          child: Icon(Icons.push_pin_rounded, size: 21)),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Text(pinned ? t.pinSuccess : t.pinPrayer,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 22))),
                      IconButton(
                          tooltip: t.closeLabel,
                          onPressed: committing
                              ? null
                              : () => Navigator.of(context).maybePop(),
                          icon: const Icon(Icons.close_rounded, color: _soft)),
                    ]),
                    const SizedBox(height: 12),
                    Text(t.pinRules, style: const TextStyle(color: _soft)),
                    const SizedBox(height: 18),
                    if (s != null) ...[
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                            color: const Color(0x10ffffff),
                            border: Border.all(color: Colors.white12),
                            borderRadius: BorderRadius.circular(20)),
                        child: Column(children: [
                          line(t.pinAds, '${s.ads}/2'),
                          const SizedBox(height: 6),
                          Semantics(
                              label: t.pinAds,
                              value: '${s.ads}/2',
                              child: Row(children: [
                                for (var i = 0; i < 2; i++) ...[
                                  if (i > 0) const SizedBox(width: 8),
                                  Expanded(
                                      child: AnimatedContainer(
                                          duration:
                                              MediaQuery.disableAnimationsOf(
                                                      context)
                                                  ? Duration.zero
                                                  : const Duration(
                                                      milliseconds: 230),
                                          height: 6,
                                          decoration: BoxDecoration(
                                              color: i < s.ads
                                                  ? _gold
                                                  : Colors.white12,
                                              borderRadius:
                                                  BorderRadius.circular(4)))),
                                ],
                              ])),
                          const SizedBox(height: 12),
                          if (pinned) line(t.pinUntil, local(s.pinnedUntil!)),
                          line(t.pinRemaining, '${s.remaining}/2'),
                          line(t.pinSlots, '${s.slots}/4'),
                          line(t.pinReset, local(s.resetsAt)),
                        ]),
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (message != null)
                      Semantics(
                          liveRegion: true,
                          child: Text(message,
                              style: const TextStyle(color: _gold))),
                    if (busy)
                      const Padding(
                          padding: EdgeInsets.all(14),
                          child: Center(
                              child: SizedBox.square(
                                  dimension: 22,
                                  child: CircularProgressIndicator(
                                      color: _gold, strokeWidth: 2)))),
                    if (!pinned && !busy) ...[
                      const SizedBox(height: 10),
                      if (optedOut && onPreferences != null)
                        FilledButton.icon(
                          key: const ValueKey('pin-enable'),
                          icon: const Icon(Icons.tune_rounded),
                          label: Text(t.enableAds),
                          onPressed: onPreferences,
                        ),
                      if (allowed && s != null && s.canStart && error == null)
                        FilledButton.icon(
                            style: FilledButton.styleFrom(
                                backgroundColor: _gold,
                                foregroundColor: _ink,
                                padding: const EdgeInsets.all(15)),
                            icon: const Icon(Icons.play_circle_outline),
                            onPressed: onWatch,
                            label: Text(
                                '${t.watchAd}  \u2066${s.ads + 1}/2\u2069')),
                      if (error != null ||
                          (!optedOut && message != null) ||
                          s == null)
                        TextButton.icon(
                            style: TextButton.styleFrom(foregroundColor: _gold),
                            onPressed: onRefresh,
                            icon: const Icon(Icons.refresh),
                            label: Text(t.retry)),
                    ],
                  ]),
            ),
          )),
    );
  }
}
