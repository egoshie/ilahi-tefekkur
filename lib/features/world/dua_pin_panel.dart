import 'package:flutter/material.dart';
import '../../core/services/app_startup_service.dart';
import '../../core/services/huzur_api_service.dart';
import '../../core/services/quran_rewarded_ad_service.dart';
import '../../l10n/language.dart';

class DuaPinState {
  final String id;
  final int ads, remaining, expiresAt, resetsAt;
  final int? pinnedUntil;
  final bool waiting;
  final int slots;
  const DuaPinState(this.id, this.ads, this.remaining, this.expiresAt,
      this.resetsAt, this.pinnedUntil, this.waiting, this.slots);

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
        expires <= 0 ||
        resets <= 0 ||
        (pinned != null && (pinned is! int || ads != 2 || pinned <= 0))) {
      throw const FormatException('Invalid pin state');
    }
    return DuaPinState(
        id, ads, remaining, expires, resets, pinned as int?, waiting, slots);
  }
}

class DuaPinPanel extends StatefulWidget {
  final HuzurApiService api;
  final String uid, postId;
  const DuaPinPanel({
    super.key,
    required this.api,
    required this.uid,
    required this.postId,
  });

  @override
  State<DuaPinPanel> createState() => _DuaPinPanelState();
}

class _DuaPinPanelState extends State<DuaPinPanel> {
  DuaPinState? _state;
  bool _busy = false, _waiting = false;
  String? _error;
  bool get _valid => mounted && AppStartupService.currentUid == widget.uid;

  Future<void> _refresh({bool begin = false}) async {
    if (!_valid || _busy) return;
    final t = context.l10n;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final next = DuaPinState.parse(begin || _state == null
          ? await widget.api.beginDuaPin(widget.postId, widget.uid)
          : await widget.api.duaPinStatus(_state!.id, widget.uid));
      if (!_valid) return;
      if (_state != null && next.id != _state!.id) {
        throw const FormatException('Pin identity changed');
      }
      setState(() {
        _waiting = next.waiting;
        if (_waiting) _error = t.pinPending;
        _state = next;
      });
    } catch (_) {
      if (_valid) setState(() => _error = t.pinUnavailable);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _watch() async {
    final previous = _state;
    if (!_valid ||
        _busy ||
        _waiting ||
        previous == null ||
        previous.ads >= 2 ||
        previous.remaining == 0) {
      return;
    }
    final t = context.l10n;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!await QuranRewardedAdService.adsAllowed() || !_valid) {
        if (_valid) setState(() => _error = t.pinUnavailable);
        return;
      }
      final outcome = await QuranRewardedAdService.showReward(
        stillEligible: () =>
            _valid && ModalRoute.of(context)?.isCurrent == true,
        reservePin: () async {
          final issued =
              await widget.api.issueDuaPinAd(previous.id, widget.uid);
          return issued['sid'] as String;
        },
      );
      if (!_valid) return;
      if (outcome.result == RewardedAdResult.earned) {
        setState(() => _waiting = true);
      }
      final next = DuaPinState.parse(
          await widget.api.duaPinStatus(previous.id, widget.uid));
      if (!_valid) return;
      if (next.id != previous.id || next.ads < previous.ads) {
        throw const FormatException('Invalid reward progress');
      }
      setState(() {
        _state = next;
        _waiting = next.waiting;
        if (!_waiting && next.ads == previous.ads) _error = t.pinUnavailable;
        if (_waiting) _error = t.pinPending;
      });
    } catch (_) {
      if (_valid) setState(() => _error = t.pinUnavailable);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final state = _state;
    final pinned = state?.pinnedUntil != null;
    return AlertDialog(
      backgroundColor: const Color(0xff20232c),
      scrollable: true,
      title: Row(children: [
        const Icon(Icons.push_pin_outlined, color: Color(0xffd9bc84)),
        const SizedBox(width: 10),
        Expanded(child: Text(t.pinPrayer)),
      ]),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(t.pinRules),
        if (state != null) Text("${t.pinSlots}  ${state.slots}/4"),
        if (state != null) ...[
          const SizedBox(height: 20),
          LinearProgressIndicator(value: state.ads / 2),
          const SizedBox(height: 10),
          Text('${t.pinAds}: ${state.ads}/2'),
          Text('${t.pinRemaining}: ${state.remaining}/2'),
          Text(
              '${t.pinReset}: ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(state.resetsAt).toLocal()))}'),
        ],
        if (pinned) ...[
          const SizedBox(height: 12),
          Text(t.pinSuccess, style: const TextStyle(color: Color(0xffd9bc84))),
        ],
        if (_error != null)
          Padding(
              padding: const EdgeInsets.only(top: 12), child: Text(_error!)),
        if (_busy)
          const Padding(
              padding: EdgeInsets.all(12), child: CircularProgressIndicator()),
      ]),
      actions: [
        TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: Text(t.closeLabel)),
        if (!pinned && state == null)
          FilledButton(
              onPressed: _busy ? null : () => _refresh(begin: true),
              child: Text(t.pinStart)),
        if (!pinned && state != null) ...[
          TextButton(
              onPressed: _busy ? null : () => _refresh(), child: Text(t.retry)),
          FilledButton(
            onPressed: _busy ||
                    _waiting ||
                    state.ads >= 2 ||
                    state.remaining == 0 ||
                    state.slots == 0
                ? null
                : _watch,
            child: Text('${t.watchAd} (${state.ads + 1}/2)'),
          ),
        ],
      ],
    );
  }
}
