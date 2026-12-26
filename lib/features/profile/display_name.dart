import 'package:flutter/material.dart';
import '../../core/services/huzur_api_service.dart';
import '../../core/services/app_startup_service.dart';
import '../../l10n/language.dart';

/// No local profile cache. A device returning after a concurrent edit must
/// read the latest revision before replacing or removing the name.
class DisplayName extends StatefulWidget {
  const DisplayName(this.uid, {super.key, this.initial, this.editing = false});
  final String uid;
  final String? initial;
  final bool editing;

  static Future<bool> edit(BuildContext context, String uid) async =>
      await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (c) => Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
            child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: DisplayName(uid, editing: true))),
      ) ??
      false;

  @override
  State<DisplayName> createState() => _DisplayNameState();
}

class _DisplayNameState extends State<DisplayName> with WidgetsBindingObserver {
  final _api = HuzurApiService();
  final _name = TextEditingController();
  bool _busy = false;
  int? _revision;
  String? _error;
  bool get _current => mounted && AppStartupService.currentUid == widget.uid;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_current) _load();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !widget.editing && _current) {
      _load();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _api.close();
    _name.dispose();
    super.dispose();
  }

  Future<void> _load({bool save = false, bool remove = false}) async {
    if (!_current || _busy) return;
    final t = context.l10n;
    if (save && !remove && _name.text.trim().isEmpty) {
      setState(() => _error = t.invalidProfile);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final data = await _api.displayProfile(widget.uid,
          revision: save ? _revision : null,
          name: save && !remove ? _name.text.trim() : null);
      if (!_current) return;
      _revision = data['revision'] as int;
      _name.text = data['display_name'] as String? ??
          (data['source'] == 'unset' ? widget.initial : null) ??
          '';
      if (mounted && save && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, true);
      }
    } catch (error) {
      if (!_current) return;
      _error = switch (error is HuzurApiException ? error.statusCode : null) {
        409 => t.staleProfile,
        422 => t.invalidProfile,
        _ => t.profileOffline
      };
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final empty = _name.text.isEmpty;
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(t.displayLabel, style: Theme.of(context).textTheme.labelMedium),
          if (widget.editing && _revision != null) ...[
            TextField(
                controller: _name,
                maxLength: 64,
                enabled: !_busy,
                autocorrect: false,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(hintText: t.addProfile)),
            Text(t.profileHint202),
            Wrap(alignment: WrapAlignment.end, children: [
              if (!empty || _revision! > 0)
                TextButton(
                    onPressed: _busy
                        ? null
                        : () async {
                            final ok = await showDialog<bool>(
                                context: context,
                                builder: (c) => AlertDialog(
                                        title: Text(
                                            '${t.removeProfile} · ${t.displayLabel}?'),
                                        actions: [
                                          TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(c, false),
                                              child: Text(t.cancel)),
                                          TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(c, true),
                                              child: Text(t.removeProfile))
                                        ]));
                            if (ok == true && _current) {
                              await _load(save: true, remove: true);
                            }
                          },
                    child: Text(t.removeProfile)),
              FilledButton(
                  onPressed: _busy ? null : () => _load(save: true),
                  child: Text(t.saveProfile))
            ])
          ] else if (!widget.editing) ...[
            if (!empty)
              Text(_name.text,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 17)),
            TextButton.icon(
                icon: const Icon(Icons.edit_outlined, size: 17),
                onPressed: _busy
                    ? null
                    : () async {
                        await DisplayName.edit(context, widget.uid);
                        if (_current) await _load();
                      },
                label: Text(empty ? t.addProfile : t.editProfile))
          ],
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) ...[
            Text(_error!),
            IconButton(
                onPressed: () => _load(),
                icon: const Icon(Icons.refresh),
                tooltip: MaterialLocalizations.of(context)
                    .refreshIndicatorSemanticLabel)
          ]
        ]);
  }
}
