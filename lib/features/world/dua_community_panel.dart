import '../../core/theme/crystal_ink.dart';
import '../../core/services/dua_submission.dart';
import '../../core/services/adaptive_release_scope.dart';
import '../../l10n/geography.dart';
import '../../l10n/language.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:async';
import 'dua_share_actions.dart';
import 'prayer_identity.dart';
import 'comments_sheet.dart';
import '../profile/profile_screen.dart';
import '../../core/theme/glass_container.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/huzur_api_service.dart';
import 'dua_pin_panel.dart';
import '../profile/display_name.dart';
import '../../core/services/app_startup_service.dart';

// Display only the two server mask formats. Never derive initials from
// the prayer, a public id, a device profile or a raw response field.
const _initial = r'\p{L}\p{M}{0,5}';
final _maskFormat = RegExp(
    '^(?:(?:$_initial){1,2}'
    r'\*{4}|'
    '$_initial'
    r'\*{3}'
    '(?:$_initial'
    r'\*{4}){0,6}'
    '$_initial'
    r'\*{3})$',
    unicode: true);
String? safePrayerMask(Object? value) =>
    value is String && value.length <= 96 && _maskFormat.hasMatch(value)
        ? value
        : null;

class DuaCommunityPanel extends ConsumerStatefulWidget {
  final String? uid;
  final HuzurApiService? api;
  final String? notificationId;
  const DuaCommunityPanel({super.key, this.uid, this.api,this.notificationId});

  @override
  ConsumerState<DuaCommunityPanel> createState() => _DuaCommunityPanelState();
}

class _DuaCommunityPanelState extends ConsumerState<DuaCommunityPanel>
    with WidgetsBindingObserver {
  static const _gold = Color(0xFFE8CCA0);
  static const _turquoise = Color(0xFFB8C7DE);

  late final HuzurApiService _api = widget.api ?? HuzurApiService();
  bool _attached = true;

  // The modal route lives above this panel. A keyed account switch can
  // rebuild the route between deactivation and disposal of the old panel.
  @override
  void deactivate() {
    _attached = false;
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _attached = true;
  }

  bool _uncertain = false;
  String _draft = '';
  String? _authorPreview;
  Future<Map<String, dynamic>>? _authorRequest;
  String? _composerError;
  void _openSignIn() {
    if(!mounted || _signedIn) return;
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ProfileScreen()));
  }

  ModalRoute<void>? _commentsRoute;
  bool _commentsOpen=false;

  Future<void> _comments(String post) async {
    if(_commentsOpen) return;
    _commentsOpen=true;
    final owner=widget.uid;
    final epoch=AppStartupService.epoch;
    bool current()=>mounted && _attached && owner==widget.uid && owner==AppStartupService.currentUid && AppStartupService.epoch==epoch;
    try {
      await showModalBottomSheet<void>(
        context:context, isScrollControlled:true, useSafeArea:true,
        backgroundColor:Colors.transparent,
        builder:(ctx){
          _commentsRoute=ModalRoute.of<void>(ctx);
          return CommentsSheet(api:_api,post:post,uid:owner,current:current,login:_openSignIn,changed:(blocked){
            if(!current()) return;
            if(blocked!=null) {
              // Do not retain any unfiltered content while the new feed loads.
              setState(() { _posts.clear(); _pinned.clear(); _loading=true; });
            }
            unawaited(_loadPosts(background:true));
          });
        });
    } finally {
      _commentsRoute=null;
      _commentsOpen=false;
    }
  }

  ModalRoute<void>? _composerRoute;

  List<Map<String, dynamic>> _posts = [];
  final Set<String> _busyPosts = {};

  bool _loading = true;
  bool _sending = false;
  bool _openingComposer = false;
  bool _restrictionLoading = true;
  Map<String, dynamic>? _communityRestriction;
  bool _loadFailed = false, _accessFailed = false;
  bool _pinEnabled = false;
  final _serverClock = Stopwatch();
  int _serverAt = 0;
  int get _now => _serverAt + _serverClock.elapsedMilliseconds;
  List<Map<String, dynamic>> _pinned = [];
  Timer? _pinTick;
  ModalRoute<void>? _pinRoute;
  bool _presentingPin = false;
  final _tick = ValueNotifier<int>(0);
  int _pinGeneration = 0;
  bool _canPin = false;
  bool _pinReadFailed = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted && _pinRoute == null) {
      if (!_loading && _busyPosts.isEmpty) unawaited(_loadPosts(background: true));
    }
  }

  Future<void> _loadPins(int generation, Map<String, dynamic> response) async {
    final request = ++_pinGeneration;
    bool current() =>
        mounted && generation == _generation && request == _pinGeneration;
    try {
      final data = response.containsKey('pins')
          ? response['pins'] as Map<String, dynamic>
          : await _api.getDuaPins(widget.uid).timeout(_limit);
      if (!current()) return;
      if (!await AdaptiveReleaseScope.canShowPins(data)) {
        throw const FormatException();
      }
      if (!current()) return;
      final server = data['server_ms'] as int;
      final seen = <String>{};
      final pins = (data["posts"] as List)
          .whereType<Map<String, dynamic>>()
          .where((p) =>
              p["id"] is String &&
              p['body'] is String &&
              p['amin_count'] is int &&
              p['pinned_until'] is int &&
              p['pinned_until'] > server &&
              p['pinned_until'] <= server + 18000000 &&
              p['amin_count'] >= 0 &&
              (p['country_code'] == null || p['country_code'] is String) &&
              (p['country_name'] == null || p['country_name'] is String) &&
              seen.add(p["id"]))
          .toList();
      final previousById = {for (final p in _pinned) p["id"]: p};
      for (final pin in pins) {
        final previous = previousById[pin["id"]];
        if (previous != null) {
          if (pin['id'] == previous['id'] &&
              _supported.contains(pin['id']) &&
              previous['amin_count'] > pin['amin_count']) {
            pin['amin_count'] = previous['amin_count'];
          }
        }
      }
      _pinTick?.cancel();
      setState(() {
        _pinReadFailed = false;
        _pinEnabled = true;
        _canPin = data['can_pin'] == true && widget.uid != null;
        _serverAt = server;
        _serverClock
          ..reset()
          ..start();
        _pinned = pins;
      });
      if (pins.isNotEmpty) {
        _pinTick = Timer.periodic(const Duration(seconds: 1), (timer) {
          if (!mounted || _pinned.isEmpty) {
            timer.cancel();
            return;
          }
          if (WidgetsBinding.instance.lifecycleState !=
              AppLifecycleState.resumed) {
            return;
          }
          final now = _now;
          if (_pinned.any((p) => p['pinned_until'] <= now)) {
            setState(
                () => _pinned.removeWhere((p) => p['pinned_until'] <= now));
            // Re-enter only through the normal, moderated, paginated order.
            if (!_loading && _busyPosts.isEmpty) {
              unawaited(_loadPosts(background: true));
            }
          } else {
            _tick.value++;
          }
        });
      }
    } catch (_) {
      if (!current()) return;
      _pinTick?.cancel();
      setState(() {
        _pinReadFailed = true;
        _pinEnabled = false;
        _canPin = false;
        _pinned = [];
      });
    }
  }

  String _countdown(int until) {
    final d = Duration(milliseconds: (until - _now).clamp(0, 18000000));
    return '${d.inHours}:${(d.inMinutes % 60).toString().padLeft(2, "0")}:${(d.inSeconds % 60).toString().padLeft(2, "0")}';
  }

  bool _enoughTime(Map<String, dynamic> post) {
    final expires = DateTime.tryParse(post['expires_at']?.toString() ?? '');
    return post['pinned_until'] == null &&
        expires != null &&
        expires.millisecondsSinceEpoch - _now >= 18000000;
  }

  int _generation = 0, _accessGeneration = 0;
  Timer? _poll;
  final Set<String> _supported = {};
  static const _limit = Duration(seconds: 18);
  bool get _signedIn => widget.uid != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshCommunityData();
    // The REST endpoint has no push subscription. Refresh only on a visible route.
    _poll = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted &&
          !_loading &&
          !_loadFailed &&
          _busyPosts.isEmpty &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent == true) {
        unawaited(_loadPosts(background: true));
      }
    });
  }

  Future<void> _loadPosts({bool background = false}) async {
    if (!mounted) return;
    final generation = ++_generation;
    if (!background) {
      setState(() {
        _loading = true;
        _loadFailed = false;
      });
    }
    try {
      final event=widget.notificationId;
      final response = await (event==null ? _api.getDuaPosts() :
          _api.notificationPrayer(widget.uid!,event)).timeout(_limit);
      final raw = response['posts'];
      if (raw is! List) throw const FormatException();
      final posts = <Map<String, dynamic>>[];
      final ids = <String>{};
      for (final item in raw) {
        if (item is! Map || item['id'] == null || item['body'] is! String) {
          throw const FormatException();
        }
        final id = item['id'].toString();
        if (id.isEmpty || !ids.add(id)) continue;
        final count = int.tryParse(
            (item['amin_count'] ?? item['aminCount'] ?? 0).toString());
        if (count == null || count < 0) throw const FormatException();
        posts.add({
          ...Map<String, dynamic>.from(item),
          'id': id,
          'amin_count': count
        });
      }
      if (!mounted || generation != _generation) return;
      // Do not present chronological cards as final while the pin feed is pending.
      await _loadPins(generation, response);
      if (!mounted || generation != _generation) return;
      // A poll that began before an Amen response cannot roll its count back.
      final previousById = {for (final p in _posts) p["id"]: p};
      for (final post in posts) {
        final previous = previousById[post["id"]];
        if (previous != null) {
          if (previous['id'] == post['id'] &&
              _supported.contains(post['id']) &&
              previous['amin_count'] > post['amin_count']) {
            post['amin_count'] = previous['amin_count'];
          }
        }
      }
      setState(() {
        _posts = posts;

        _loadFailed = false;
      });
    } catch (e) {
      if (mounted && generation == _generation) {
        setState(() => _loadFailed = true);
      }
      if(mounted && generation==_generation && widget.notificationId!=null &&
          e is HuzurApiException && const {403,404,410}.contains(e.statusCode)){
        setState((){
          _posts.clear();_pinned.clear();_loadFailed=false;_pinReadFailed=false;
        });
      }
      debugPrint('Community feed: ${e.runtimeType}');
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _loadCommunityRestriction() async {
    if (!mounted) return;
    final generation = ++_accessGeneration;
    setState(() {
      _restrictionLoading = _signedIn;
      _accessFailed = false;
    });
    if (!_signedIn) return;
    try {
      final me = await _api.getCurrentUser().timeout(_limit);
      final raw = me['community_restriction'];
      if (!mounted || generation != _accessGeneration) return;
      setState(() => _communityRestriction = raw is Map && raw['active'] == true
          ? Map<String, dynamic>.from(raw)
          : null);
    } catch (e) {
      if (mounted && generation == _accessGeneration) {
        setState(() => _accessFailed = true);
      }
      debugPrint('Community access: ${e.runtimeType}');
    } finally {
      if (mounted && generation == _accessGeneration) {
        setState(() => _restrictionLoading = false);
      }
    }
  }

  Future<void> _refreshCommunityData() async {
    await Future.wait<void>([
      _loadPosts(),
      _loadCommunityRestriction(),
    ]);
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(value),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openDuaComposer() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_openingComposer || _sending) {
      return;
    }

    if (!_signedIn) {
      _openSignIn();
      return;
    }

    if (_communityRestriction != null) {
      _message(appText.accessRestricted);
      return;
    }

    setState(() => _openingComposer = true);

    try {
      final owner = widget.uid!;
      if (ref.read(pinSessionProvider)() != owner) return;
      final pending = await DuaSubmission(widget.uid!).read();
      if (!mounted || ref.read(pinSessionProvider)() != widget.uid) {
        return;
      }
      _uncertain = pending != null && pending['rejected'] != true;
      if (pending != null && (_draft.isEmpty || _uncertain)) {
        _draft = pending['body'];
      }
      _authorPreview =
          _uncertain ? (pending?['authorPreview'] as String?) : null;
      _authorRequest = _api
          .duaAuthorPreview(widget.uid!)
          .timeout(const Duration(seconds: 4));
      _composerError = _uncertain ? context.l10n.submissionUnknown : null;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.68),
        builder: (sheetContext) {
          _composerRoute = ModalRoute.of<void>(sheetContext);
          return StatefulBuilder(
              builder: (context, refresh) => mounted && _attached
                  ? _buildComposerSheet(context, refresh)
                  : const SizedBox.shrink());
        },
      );
      _composerRoute = null;
      if (mounted &&
          !_sending &&
          !_uncertain &&
          widget.uid == owner &&
          ref.read(pinSessionProvider)() == owner) {
        await DuaSubmission(owner).saveDraft(_draft, 'TR');
      }
    } catch (error) {
      _message(appText.submissionService);
      debugPrint('Huzur Dua: ${error.runtimeType}');
    } finally {
      if (mounted) setState(() => _openingComposer = false);
    }
  }

  Widget _authorChoice(StateSetter refresh) {
    final t = context.l10n;
    return FutureBuilder<Map<String, dynamic>>(
        future: _authorRequest,
        builder: (context, snapshot) {
          if (!mounted) return const SizedBox.shrink();
          final mask = safePrayerMask(snapshot.data?['mask']);
          final key = snapshot.data?['confirmation'];
          final options = snapshot.data ?? const <String,dynamic>{};
          final choices = (publicHandle(options['username'])!=null &&
              previewToken(options['username_confirmation'])!=null) ||
              (mask!=null && previewToken(options['mask_confirmation'])!=null);
          final available = mask != null &&
              key is String &&
              RegExp(r'^[0-9a-f]{64}$').hasMatch(key);
          final masked = available && _authorPreview == key;
          final name = masked ? '\u2068$mask\u2069' : t.prayerAuthorAnonymous;
          return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if(choices) AuthorOptions(data:options,mask:mask,selected:_authorPreview,
                    onSelect:_sending||_uncertain ? null : (value)=>refresh(()=>_authorPreview=value))
                else Text('${t.prayerAuthorPreview}  ·  $name',
                    style: const TextStyle(
                        color: Color(0xffffeed5),
                        fontWeight: FontWeight.w600,
                        height: 1.45)),
                TextButton.icon(
                    onPressed: _uncertain || _sending || widget.uid == null
                        ? null
                        : () async {
                            final uid = widget.uid!;
                            FocusManager.instance.primaryFocus?.unfocus();
                            await DisplayName.edit(context, uid);
                            if (!mounted ||
                                !context.mounted ||
                                uid != widget.uid ||
                                uid != AppStartupService.currentUid) {
                              return;
                            }
                            refresh(() {
                              _authorPreview = null;
                              _authorRequest = _api
                                  .duaAuthorPreview(uid)
                                  .timeout(const Duration(seconds: 8));
                            });
                          },
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: Text(t.displayLabel)),
                if (!choices && available)
                  Material(
                      type: MaterialType.transparency,
                      child: SwitchListTile.adaptive(
                        key: const ValueKey('prayer-anonymous'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(t.prayerShareAnonymously,
                            style: const TextStyle(
                                color: Colors.white, fontSize: 15)),
                        value: !masked,
                        onChanged: _sending || _uncertain
                            ? null
                            : (anonymous) => refresh(
                                () => _authorPreview = anonymous ? null : key),
                      ))
                else if (!choices && snapshot.connectionState == ConnectionState.done)
                  Text(t.prayerAuthorUnavailable,
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 13)),
                const SizedBox(height: 10),
              ]);
        });
  }

  void _dismissComposer(BuildContext sheet) {
    if (!sheet.mounted ||
        _composerRoute?.isCurrent != true ||
        ModalRoute.of(sheet) != _composerRoute) {
      return;
    }
    FocusScope.of(sheet).unfocus();
    Navigator.of(sheet).pop();
  }

  Widget _buildComposerSheet(BuildContext sheetContext, StateSetter refresh) {
    final t = sheetContext.l10n;
    void done() => FocusScope.of(sheetContext).unfocus();
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
      child: Material(
        color: CrystalInk.slate,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              IconButton(
                  key: const ValueKey('dua-close'),
                  tooltip:
                      MaterialLocalizations.of(sheetContext).closeButtonLabel,
                  onPressed: () => _dismissComposer(sheetContext),
                  icon: const Icon(Icons.close_rounded, color: Colors.white)),
              Expanded(
                  child: Text(t.shareAPrayer,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w700))),
              TextButton(
                  key: const ValueKey('dua-done'),
                  onPressed: done,
                  child: Text(t.finishEditing,
                      style: const TextStyle(color: _gold))),
            ]),
            Flexible(
                child: GestureDetector(
                    onTap: done,
                    behavior: HitTestBehavior.translucent,
                    child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(t.shareAPrayerFromYourHeart,
                                style: const TextStyle(color: Colors.white70)),
                            const SizedBox(height: 12),
                            _authorChoice(refresh),
                            TextFormField(
                              initialValue: _draft,
                              readOnly: _sending || _uncertain,
                              onChanged: (text) {
                                _draft = text;
                                if (_composerError != null) {
                                  refresh(() => _composerError = null);
                                }
                              },
                              onTapOutside: (_) => done(),
                              keyboardType: TextInputType.multiline,
                              textInputAction: TextInputAction.newline,
                              minLines: 3,
                              maxLines: 8,
                              maxLength: 500,
                              textCapitalization: TextCapitalization.sentences,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 15),
                              decoration: InputDecoration(
                                hintText: context.l10n.writeYourPrayerHere,
                                hintStyle:
                                    const TextStyle(color: Colors.white38),
                                counterStyle:
                                    const TextStyle(color: Colors.white38),
                                filled: true,
                                fillColor:
                                    Colors.white.withValues(alpha: 0.045),
                                contentPadding: const EdgeInsets.all(16),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(18),
                                  borderSide:
                                      const BorderSide(color: Colors.white12),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(18),
                                  borderSide:
                                      const BorderSide(color: Colors.white12),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(18),
                                  borderSide: const BorderSide(color: _gold),
                                ),
                              ),
                            ),
                            const SizedBox(height: 7),
                            Text(
                              context
                                  .l10n.beforeSharingRemovePersonalDetailsAnd,
                              style: const TextStyle(
                                  color: Colors.white38,
                                  fontSize: 10,
                                  height: 1.45),
                            ),
                            if (_uncertain)
                              TextButton(
                                  onPressed: _sending
                                      ? null
                                      : () async {
                                          done();
                                          final yes = await showDialog<bool>(
                                              context: context,
                                              builder: (dialog) => AlertDialog(
                                                      scrollable: true,
                                                      content: Text(context.l10n
                                                          .submissionDiscardWarning),
                                                      actions: [
                                                        TextButton(
                                                            onPressed: () =>
                                                                Navigator.pop(
                                                                    dialog,
                                                                    false),
                                                            child: Text(context
                                                                .l10n.cancel)),
                                                        TextButton(
                                                            onPressed: () =>
                                                                Navigator.pop(
                                                                    dialog,
                                                                    true),
                                                            child: Text(context
                                                                .l10n
                                                                .submissionDiscard))
                                                      ]));
                                          if (yes != true ||
                                              !mounted ||
                                              _sending ||
                                              !sheetContext.mounted) {
                                            return;
                                          }
                                          try {
                                            await DuaSubmission(widget.uid!)
                                                .clear();
                                          } catch (_) {
                                            if (mounted) {
                                              _message(appText
                                                  .couldNotCompleteThisActionTry);
                                            }
                                            return;
                                          }
                                          if (mounted && sheetContext.mounted) {
                                            _dismissComposer(sheetContext);
                                          }
                                          _uncertain = false;
                                          _authorPreview = null;
                                          _draft = '';
                                        },
                                  child: Text(context.l10n.submissionDiscard)),
                            if (_composerError != null)
                              Semantics(
                                  liveRegion: true,
                                  child: Text(_composerError!,
                                      key: const ValueKey('dua-error'),
                                      style: const TextStyle(
                                          color: Color(0xffffc4b8),
                                          height: 1.45))),
                            const SizedBox(height: 17),
                            if (!_uncertain)
                              DuaShareActions(
                                  key: ValueKey(widget.uid),
                                  uid: widget.uid!,
                                  api: _api,
                                  draft: () => _draft,
                                  current: () =>
                                      mounted &&
                                      _attached &&
                                      _composerRoute?.isCurrent == true &&
                                      _communityRestriction == null &&
                                      ref.read(pinSessionProvider)() ==
                                          widget.uid,
                                  confirm: (id) => _createPost(
                                      sheetContext, refresh,
                                      credit: id),
                                  cancel: () => _dismissComposer(sheetContext),
                                  sending: _sending)
                            else
                              FilledButton.icon(
                                onPressed: _sending
                                    ? null
                                    : () => _createPost(sheetContext, refresh),
                                icon: _sending
                                    ? const SizedBox(
                                        width: 17,
                                        height: 17,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: CrystalInk.night,
                                        ),
                                      )
                                    : const Icon(Icons.send_rounded, size: 17),
                                label: Text(_sending
                                    ? context.l10n.sharing
                                    : _uncertain
                                        ? context.l10n.submissionCheck
                                        : context.l10n.postPrayer),
                                style: FilledButton.styleFrom(
                                  backgroundColor: _gold,
                                  foregroundColor: CrystalInk.night,
                                  minimumSize: const Size(double.infinity, 52),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(15),
                                  ),
                                ),
                              ),
                          ],
                        )))),
          ]),
        ),
      ),
    );
  }

  Future<void> _createPost(BuildContext sheetContext, StateSetter refresh,
      {String? credit}) async {
    if (_sending || !mounted) return;
    FocusScope.of(sheetContext).unfocus();
    final body = _draft.trim();
    final owner = widget.uid;

    if (!_signedIn) {
      _message(appText.signInWithAppleToShare);
      return;
    }

    if (body.length < 8) {
      refresh(() => _composerError = appText.enterAtLeastCharacters);
      return;
    }

    if (body.length > 500) {
      refresh(() => _composerError = appText.yourPrayerCanContainUpTo);
      return;
    }

    refresh(() {
      _composerError = null;
      _sending = true;
    });

    try {
      // A late moderation decision still takes precedence over publishing.
      if (_communityRestriction != null) {
        throw const HuzurApiException('Restricted',
            apiCode: 'community_restricted');
      }
      if (ref.read(pinSessionProvider)() != widget.uid) {
        throw const HuzurApiException('Session', statusCode: 401);
      }
      final prefs = await SharedPreferences.getInstance().timeout(_limit);
      if (!mounted ||
          !sheetContext.mounted ||
          widget.uid != owner ||
          _composerRoute?.isCurrent != true) {
        return;
      }
      final countryCode = prefs.getString('huzur_world_country_code') ?? 'TR';

      final uid = widget.uid!;
      await DuaSubmission(uid).send(_api, body, countryCode,
          creditId: credit,
          authorPreview: _authorPreview,
          current: () =>
              mounted &&
              widget.uid == uid &&
              ref.read(pinSessionProvider)() == uid);
      if (!mounted ||
          widget.uid != uid ||
          ref.read(pinSessionProvider)() != uid) {
        return;
      }
      _uncertain = false;
      if (!mounted) return;
      _draft = '';
      if (sheetContext.mounted) _dismissComposer(sheetContext);
      _message(appText.prayerShared);
      unawaited(_loadPosts());
    } catch (error) {
      if (!mounted || widget.uid != owner) return;
      if (error is HuzurApiException &&
          error.apiCode == 'community_restricted') {
        await _loadCommunityRestriction();
        if (sheetContext.mounted) _dismissComposer(sheetContext);
        _message(appText.yourCommunityAccessHasBeenRestricted);
      } else {
        final apiError = error is HuzurApiException ? error : null;
        _uncertain = await DuaSubmission(widget.uid!).read().then(
            (v) => v != null && v['rejected'] != true,
            onError: (_) => true);
        if (!mounted || widget.uid != owner) return;
        if (sheetContext.mounted && _composerRoute?.isCurrent == true) {
          FocusScope.of(sheetContext).unfocus();
        }
        _composerError = switch ((apiError?.apiCode, apiError?.statusCode)) {
          ('credit_required', _) => appText.shareRefresh,
          ('preview_changed', _) => appText.iosAuthorChanged,
          ('share_pilot_required', _) => appText.iosPilotOnly,
          (_, 404) => appText.shareUnavailable,
          ('result_unknown', _) => appText.submissionUnknown,
          ('submission_conflict', _) => appText.submissionConflict,
          (_, 401) => appText.aiSessionFailed,
          ('post_rejected', 403) => appText.accessRestricted,
          (_, 409) => appText.submissionService,
          ('community_restricted', _) => appText.accessRestricted,
          (_, 403) => appText.accessRestricted,
          (_, 422) => appText.submissionRejected,
          (_, 429) => appText.hourlyPostingLimitReached,
          (_, int n) when n >= 500 => appText.submissionService,
          _ => appText.couldNotShareYourPrayerTry,
        };
        if (!sheetContext.mounted) _message(_composerError!);
      }
      debugPrint('Huzur dua paylaşımı: ${error.runtimeType}');
    } finally {
      _sending = false;
      if (sheetContext.mounted) refresh(() {});
      if (mounted) setState(() {});
    }
  }

  Future<void> _amen(String postId) async {
    if (!_signedIn) {
      _message(appText.signInWithAppleToSay);
      return;
    }

    if (_busyPosts.contains(postId)) return;
    setState(() => _busyPosts.add(postId));

    try {
      final result =
          await _api.amenDuaPost(postId).timeout(const Duration(seconds: 30));
      // Older API builds returned aminCount; current builds return amin_count.
      final count = int.tryParse(
          (result['amin_count'] ?? result['aminCount']).toString());
      if (count == null || count < 0) throw const FormatException();

      if (!mounted) return;
      setState(() {
        for (final post in _pinned) {
          if (post['id'] == postId) {
            _supported.add(postId);
            post['amin_count'] = count;
          }
        }
        final index = _posts.indexWhere(
          (post) => post['id']?.toString() == postId,
        );
        if (index >= 0) {
          _supported.add(postId);
          _posts[index] = {
            ..._posts[index],
            'amin_count': count,
          };
        }
      });

      _message(
        result['duplicate'] == true || result['added'] == false
            ? appText.youAlreadySaidAmeenToThis
            : appText.ameenMayAllahAcceptIt,
      );
    } catch (error) {
      if (!mounted) return;
      if (error is HuzurApiException &&
          error.apiCode == 'community_restricted') {
        await _loadCommunityRestriction();
        _message(appText.communityRestrictionsPreventYouFromSaying);
      } else if (error is HuzurApiException &&
          error.apiCode == 'cannot_amin_own_dua') {
        _message(appText.sayAmeenToSomeoneElseS);
      } else if (error is HuzurApiException && error.statusCode == 429) {
        _message(appText.pleaseWaitBeforeSayingAmeenAgain);
      } else if (error is HuzurApiException && error.statusCode == 404) {
        _message(appText.thisPrayerIsNoLongerAvailable);
      } else {
        _message(appText.couldNotSayAmeenTryAgain);
      }
      debugPrint('Huzur Âmin işlemi: ${error.runtimeType}');
    } finally {
      if (mounted) setState(() => _busyPosts.remove(postId));
    }
  }

  bool _sameOwner(String uid, int epoch) =>
      mounted && _attached && widget.uid == uid &&
      AppStartupService.epoch == epoch && AppStartupService.currentUid == uid;

  Future<void> _report(String postId, String reason) async {
    if (!_signedIn) {
      _message(appText.signInWithAppleToReport);
      return;
    }

    final uid = widget.uid!;
    final epoch = AppStartupService.epoch;
    if (!_sameOwner(uid, epoch) || _busyPosts.contains(postId)) return;
    setState(() => _busyPosts.add(postId));

    try {
      final result = await _api.reportDuaPost(
        expectedUid: uid,
        postId: postId,
        reason: reason,
      );

      if (!_sameOwner(uid, epoch)) return;

      if (result['duplicate'] == true) {
        _message(appText.youAlreadyReportedThisPrayer);
      } else {
        _message(appText.reportReceived);
      }

      if (result['hidden'] == true) {
        await _loadPosts();
      }
    } catch (error) {
      if (!_sameOwner(uid, epoch)) return;
      _message(appText.couldNotSubmitReport);
      debugPrint('Huzur dua şikâyeti: ${error.runtimeType}');
    } finally {
      if (mounted) setState(() => _busyPosts.remove(postId));
    }
  }

  Future<void> _blockUser(String publicId) async {
    if (!_signedIn) {
      _message(appText.signInWithAppleToBlock);
      return;
    }

    final uid = widget.uid!;
    final epoch = AppStartupService.epoch;
    if (!_sameOwner(uid, epoch)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(appText.blockThisUser),
        content: Text(
          appText.theirPrayersWillBeHiddenFrom,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(appText.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(appText.block),
          ),
        ],
      ),
    );
    if (confirmed != true || !_sameOwner(uid, epoch)) return;

    try {
      await _api.blockDuaUser(publicId, expectedUid: uid);
      if (!_sameOwner(uid, epoch)) return;
      setState(() { _posts.clear(); _pinned.clear(); });
      _message(appText.userBlocked);
      await _loadPosts();
    } catch (error) {
      if (!_sameOwner(uid, epoch)) return;
      _message(appText.couldNotBlockUserTryAgain);
      debugPrint('Huzur kullanıcı engelleme: ${error.runtimeType}');
    }
  }

  Future<void> _deleteOwnPost(String postId) async {
    if (!_signedIn) return;

    final uid = widget.uid!;
    final epoch = AppStartupService.epoch;
    if (!_sameOwner(uid, epoch)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(appText.deleteYourPrayer),
        content: Text(
          appText.thisPermanentlyRemovesYourPrayerFrom,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(appText.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(appText.deletePrayer),
          ),
        ],
      ),
    );
    if (confirmed != true || !_sameOwner(uid, epoch)) return;

    try {
      await _api.deleteDuaPost(postId, expectedUid: uid);
      if (!_sameOwner(uid, epoch)) return;
      _message(appText.prayerDeleted);
      await _loadPosts();
    } catch (error) {
      if (!_sameOwner(uid, epoch)) return;
      _message(appText.couldNotDeleteYourPrayerTry);
      debugPrint('Huzur dua silme: ${error.runtimeType}');
    }
  }

  Future<void> _manageBlockedUsers() async {
    if (!_signedIn) return;

    final uid = widget.uid!;
    final epoch = AppStartupService.epoch;
    if (!_sameOwner(uid, epoch)) return;
    final pending = <String>{};
    try {
      final response = await _api.getBlockedDuaUsers(expectedUid: uid);
      final blocked = (response['blocked_users'] as List? ?? [])
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
      if (!mounted || !_sameOwner(uid, epoch)) return;
      if (blocked.isEmpty) {
        _message(appText.youHaveNoBlockedUsers);
        return;
      }

      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: CrystalInk.slate,
        builder: (sheetContext) => StatefulBuilder(
          builder: (context, setSheetState) => SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.55,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Text(
                    appText.blockedUsers,
                    style: const TextStyle(
                      color: _gold,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: blocked.length,
                    itemBuilder: (context, index) {
                      final publicId =
                          blocked[index]['public_id']?.toString() ?? '';
                      final shortId = publicId.length > 8
                          ? publicId.substring(0, 8)
                          : publicId;
                      return ListTile(
                        title: Text(
                          appText.huzurUser,
                          style: const TextStyle(color: Colors.white),
                        ),
                        subtitle: Text(
                          appText.userCode(shortId),
                          style: const TextStyle(color: Colors.white54),
                        ),
                        trailing: TextButton(
                          onPressed: publicId.isEmpty
                              ? null
                              : () async {
                                  if (!_sameOwner(uid, epoch) || !pending.add(publicId)) return;
                                  try {
                                    await _api.unblockDuaUser(publicId, expectedUid: uid);
                                    if (!_sameOwner(uid, epoch) || !sheetContext.mounted ||
                                        ModalRoute.of(sheetContext)?.isCurrent != true) {
                                      return;
                                    }
                                    setSheetState(() => blocked.removeWhere(
                                        (e) => e['public_id'] == publicId));
                                    if (mounted) await _loadPosts();
                                    if (!_sameOwner(uid, epoch)) return;
                                    if (blocked.isEmpty && sheetContext.mounted &&
                                        ModalRoute.of(sheetContext)?.isCurrent == true) {
                                      Navigator.of(sheetContext).pop();
                                    }
                                    _message(appText.userUnblocked);
                                  } catch (error) {
                                    if (!_sameOwner(uid, epoch)) return;
                                    _message(appText.couldNotUnblockUser);
                                    debugPrint(
                                        'Huzur engel kaldırma: ${error.runtimeType}');
                                  } finally {
                                    pending.remove(publicId);
                                  }
                                },
                          child: Text(appText.unblock),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (error) {
      _message(appText.couldNotLoadBlockedUsers);
      debugPrint('Huzur engellenen kullanıcılar: ${error.runtimeType}');
    }
  }

  String _restrictionExpiryLabel(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    if (date == null) return context.l10n.endTimeUnavailable;

    final local = date.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    final year = local.year.toString();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return context.l10n.restrictionEnds(day, month, year, hour, minute);
  }

  Widget _buildCommunityRestrictionNotice() {
    final reason = _communityRestriction?['reason']?.toString().trim() ?? '';
    final endsAt = _communityRestriction?['ends_at'];

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: _gold.withValues(alpha: 0.075),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: _gold.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline_rounded,
                  color: _gold.withValues(alpha: 0.88), size: 17),
              const SizedBox(width: 7),
              Expanded(
                  child: Text(
                context.l10n.communityAccessRestricted,
                style: TextStyle(
                  color: _gold.withValues(alpha: 0.9),
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.9,
                ),
              )),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            reason.isEmpty
                ? context.l10n.reasonUnavailable
                : context.l10n.reason(reason),
            style: TextStyle(
              color: _gold.withValues(alpha: 0.82),
              fontSize: 11,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            _restrictionExpiryLabel(endsAt),
            style: TextStyle(
              color: _gold.withValues(alpha: 0.78),
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            context.l10n.appealContact,
            style: TextStyle(
              color: _gold.withValues(alpha: 0.68),
              fontSize: 9,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  String _timeLabel(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    if (date == null) return '';
    final ago = DateTime.now().difference(date);
    if (ago.inMinutes < 1) return context.l10n.justNow;
    if (ago.inHours < 1) return context.l10n.minutesAgo(ago.inMinutes);
    if (ago.inDays < 1) return context.l10n.hoursAgo(ago.inHours);
    return context.l10n.daysAgo(ago.inDays);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick.dispose();
    _poll?.cancel();
    _pinTick?.cancel();
    // A session change disposes this panel while its modal can still be open.
    final discussion = _commentsRoute;
    if(discussion!=null) {WidgetsBinding.instance.addPostFrameCallback((_){
      if(discussion.isActive) discussion.navigator?.removeRoute(discussion);
    });}
    final route = _composerRoute;
    if (route != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    }
    final pinRoute = _pinRoute;
    if (pinRoute != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (pinRoute.isActive) pinRoute.navigator?.removeRoute(pinRoute);
      });
    }
    if (widget.api == null) _api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A draft is local. A slow or unreachable moderation API must not lock it.
    final allowed = _communityRestriction == null;
    final pinnedIds = {for (final pin in _pinned) pin['id']};
    return RefreshIndicator(
        onRefresh: _refreshCommunityData,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            if(widget.notificationId==null) GlassContainer(
                emeraldGlow: true,
                goldAccentBorder: true,
                padding: const EdgeInsets.all(18),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(Icons.volunteer_activism_rounded,
                          color: _gold, size: 32),
                      const SizedBox(height: 10),
                      Text(context.l10n.shareAPrayerFromYourHeart,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 10),
                      Text(
                          _signedIn
                              ? context.l10n.ameenIsFreePostingRequiresHuzur
                              : context.l10n.readFreelySignInForAmeen,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white70)),
                      if (_communityRestriction != null)
                        _buildCommunityRestrictionNotice(),
                      if (_accessFailed)
                        TextButton(
                            onPressed: _loadCommunityRestriction,
                            child:
                                Text(context.l10n.couldNotVerifyAccessRetry)),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                          style: FilledButton.styleFrom(
                              backgroundColor: _gold,
                              foregroundColor: const Color(0xff142220)),
                          onPressed: allowed && !_openingComposer && !_sending
                              ? _openDuaComposer
                              : null,
                          icon: const Icon(Icons.edit_outlined),
                          label: Text(_openingComposer
                              ? context.l10n.checkingShort
                              : _signedIn
                                  ? context.l10n.writeAPrayer
                                  : context.l10n.signInWithAppleToPost)),
                    ])),
            const SizedBox(height: 18),
            Row(children: [
              Expanded(
                  child: Text(context.l10n.communityPrayers,
                      style: const TextStyle(
                          fontSize: 19, fontWeight: FontWeight.bold))),
              if (_signedIn)
                IconButton(
                    tooltip: context.l10n.blockedUsers,
                    onPressed: _manageBlockedUsers,
                    icon: const Icon(Icons.person_off_outlined)),
              IconButton(
                  tooltip: context.l10n.refresh,
                  onPressed: _loading ? null : _refreshCommunityData,
                  icon: const Icon(Icons.refresh_rounded, color: _turquoise)),
            ]),
            const SizedBox(height: 10),
            if (_loading)
              const LinearProgressIndicator(color: _gold)
            else if (_loadFailed) ...[
              Text(context.l10n.couldNotLoadPrayers,
                  textAlign: TextAlign.center),
              TextButton(
                  onPressed: _refreshCommunityData,
                  child: Text(context.l10n.tryAgain)),
            ] else if (_posts.isEmpty && _pinned.isEmpty)
              Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(widget.notificationId==null?context.l10n.noPrayersSharedYet:context.l10n.commentGone,
                      textAlign: TextAlign.center)),
            if (_pinReadFailed && !_loading && !_loadFailed)
              TextButton.icon(
                onPressed: _refreshCommunityData,
                icon: const Icon(Icons.refresh),
                label: Text(context.l10n.pinReadRetry),
              ),
            if (_pinned.isNotEmpty) ...[
              Text(context.l10n.pinnedPrayers,
                  style: const TextStyle(color: _gold)),
              ..._pinned.map(_buildPostCard),
              const Divider()
            ],
            ..._posts
                .where((post) => !pinnedIds.contains(post['id']))
                .map(_buildPostCard),
          ],
        ));
  }

  Future<void> _pinPost(String id) async {
    final uid = widget.uid;
    if (!_canPin ||
        _presentingPin ||
        _pinRoute != null ||
        !_posts.any((post) =>
            post['id'] == id && post['is_mine'] == true && _enoughTime(post)) ||
        _pinned.any((p) => p['id'] == id) ||
        uid == null ||
        _communityRestriction != null ||
        _restrictionLoading ||
        _accessFailed ||
        _busyPosts.contains(id)) {
      return;
    }
    _presentingPin = true;
    setState(() => _busyPosts.add(id));
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        enableDrag:
            false, // Route dismissal must respect the ticket handoff lock.
        backgroundColor: Colors.transparent,
        builder: (ctx) {
          _pinRoute = ModalRoute.of<void>(ctx);
          return DuaPinPanel(
              key: ValueKey(uid), api: _api, uid: uid, postId: id);
        },
      );
      if (mounted) await _loadPosts(background: true);
    } finally {
      _pinRoute = null;
      _presentingPin = false;
      if (mounted) setState(() => _busyPosts.remove(id));
    }
  }

  Widget _buildPostCard(Map<String, dynamic> post) {
    final id = post['id']?.toString() ?? '';
    final country = post['country_name']?.toString() ?? context.l10n.worldShort;
    final code = post['country_code']?.toString() ?? '';
    final body = post['body']?.toString() ?? '';
    final count = (post['amin_count'] as num?)?.toInt() ?? 0;
    final author = safePrayerMask(post['author_mask']);
    final time = _timeLabel(post['created_at']);
    final own = _signedIn && post['is_mine'] == true;
    final pinned = _pinEnabled && post['pinned_until'] is int;
    final eligible = own &&
        _canPin &&
        !pinned &&
        !_accessFailed &&
        !_restrictionLoading &&
        _communityRestriction == null &&
        _enoughTime(post);
    final pinLabel = context.l10n.pinPrayer;
    final pin = pinned
        ? ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.push_pin_rounded, color: _gold, size: 17),
              const SizedBox(width: 6),
              Flexible(
                  child: ValueListenableBuilder<int>(
                valueListenable: _tick,
                builder: (context, _, child) => Text(
                  '${context.l10n.pinSuccess}  \u2066${_countdown(post["pinned_until"])}\u2069',
                  style: const TextStyle(
                      color: _gold, fontSize: 13, fontWeight: FontWeight.w600),
                ),
              )),
            ]))
        : TextButton.icon(
            key: ValueKey('pin-action-$id'),
            style: TextButton.styleFrom(
              minimumSize: const Size(44, 44),
              foregroundColor: const Color(0xFFDEC49C),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              textStyle: Theme.of(context)
                  .textTheme
                  .labelLarge
                  ?.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            onPressed: _busyPosts.contains(id) ? null : () => _pinPost(id),
            icon: const Icon(Icons.push_pin_outlined, size: 17),
            label: Text(pinLabel),
          );

    return GlassContainer(
      key: ValueKey(id),
      margin: const EdgeInsets.only(bottom: 11),
      padding: const EdgeInsets.all(14),
      borderRadius: 28,
      goldAccentBorder: pinned,
      gradientColors: pinned
          ? const [Color(0xdb514435), Color(0xde2c2a31), Color(0xe6151c2a)]
          : const [Color(0xdb36425a), Color(0xdd1b202c), Color(0xe312151d)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.public_rounded,
                color: _turquoise,
                size: 16,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  code.isEmpty
                      ? country
                      : '${regionName(code, country)} ($code)',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (time.isNotEmpty)
                Flexible(
                    child: Text(
                  time,
                  style: const TextStyle(
                    color: Colors.white38,
                    fontSize: 10,
                  ),
                )),
              PopupMenuButton<String>(
                  tooltip: context.l10n.reportOrBlock,
                  icon: const Icon(
                    Icons.more_horiz_rounded,
                    color: Colors.white54,
                  ),
                  color: const Color(0xFF202532),
                  onSelected: (action) {
                    if (!_signedIn) { _openSignIn(); return; }
                    if (action == 'block') {
                      _blockUser(id);
                    } else if (action == 'pin') {
                      _pinPost(id);
                    } else if (action == 'delete') {
                      _deleteOwnPost(id);
                    } else {
                      _report(id, action);
                    }
                  },
                  itemBuilder: (_) => [
                    if (post['is_mine'] != true) ...[
                      if (!_signedIn)
                        PopupMenuItem(
                          value: 'report',
                          child: Text(context.l10n.prayerReport),
                        ),
                      PopupMenuItem(
                        value: 'spam',
                        child: Text(context.l10n.spam),
                      ),
                      PopupMenuItem(
                        value: 'inappropriate',
                        child: Text(context.l10n.inappropriateContent),
                      ),
                      PopupMenuItem(
                        value: 'personal_information',
                        child: Text(context.l10n.personalInformation),
                      ),
                      PopupMenuItem(
                        value: 'harassment',
                        child: Text(context.l10n.harassmentOrTargeting),
                      ),
                      PopupMenuItem(
                        value: 'other',
                        child: Text(context.l10n.otherLabel),
                      ),
                    ],
                    if (post['is_mine'] != true)
                      PopupMenuItem(
                        value: 'block',
                        child: Text(context.l10n.blockUser),
                      ),
                    if (eligible)
                      PopupMenuItem(
                        value: 'pin',
                        child: Text(context.l10n.pinPrayer),
                      ),
                    if (_signedIn && post['is_mine'] == true)
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(context.l10n.deleteMyPrayer),
                      ),
                  ],
                ),
            ],
          ),
          Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 6),
              child: PrayerAuthor(post:post,mask:author)),
          LayoutBuilder(builder: (context, bounds) {
            final text = Text(body,
                style: const TextStyle(
                    color: Color(0xfff7f3eb), fontSize: 16, height: 1.55));
            if (!pinned && !eligible) return text;
            if (bounds.maxWidth < 340 ||
                MediaQuery.textScalerOf(context).scale(14) > 17) {
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    text,
                    const SizedBox(height: 3),
                    pin,
                  ]);
            }
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: text),
              const SizedBox(width: 10),
              ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: bounds.maxWidth * .45),
                  child: pin),
            ]);
          }),
          const SizedBox(height: 9),
          Wrap(spacing:10,runSpacing:4,crossAxisAlignment:WrapCrossAlignment.center,children:[
          if(post['comment_count'] is int)
            TextButton.icon(onPressed:()=>_comments(id),icon:const Icon(Icons.mode_comment_outlined,size:19),
              style:TextButton.styleFrom(foregroundColor:const Color(0xffe8dcc7)),
              label:Text('${context.l10n.commentsTitle} · ${post["comment_count"]}')),
          if (post['is_mine'] == true)
            OutlinedButton.icon(
              onPressed: null,
              icon: const Icon(
                Icons.favorite_rounded,
                color: _gold,
                size: 17,
              ),
              label: Text(context.l10n.yourPrayer(count)),
              style: OutlinedButton.styleFrom(
                disabledForegroundColor: _gold,
                side: BorderSide(color: _gold.withValues(alpha: 0.25)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
            )
          else
            OutlinedButton.icon(
              onPressed: _communityRestriction != null ||
                      _restrictionLoading ||
                      _accessFailed ||
                      _busyPosts.contains(id) ||
                      _supported.contains(id)
                  ? null
                  : () => _amen(id),
              icon: const Icon(
                Icons.favorite_rounded,
                color: _gold,
                size: 17,
              ),
              label: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 280),
                  transitionBuilder: (child, a) => ScaleTransition(
                      scale:
                          CurvedAnimation(parent: a, curve: Curves.easeOutBack),
                      child: child),
                  child: Text(context.l10n.ameen(count), key: ValueKey(count))),
              style: OutlinedButton.styleFrom(
                foregroundColor: _gold,
                side: BorderSide(color: _gold.withValues(alpha: 0.35)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
            ),
          ]),
        ],
      ),
    );
  }
}
