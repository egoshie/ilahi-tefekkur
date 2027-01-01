import 'dart:async';
import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/app_startup_service.dart';
import '../../core/services/huzur_api_service.dart';
import '../../core/services/prayer_service.dart';
import '../../core/theme/glass_accessibility.dart';
import '../../l10n/language.dart';

class Campaign {
  Campaign._(this.id, this.title, this.message, this.options, this.multiple,
      this.url, this.button, this.key);
  final String id, title, message, key;
  final List<String> options;
  final bool multiple;
  final String? url, button;
  bool get poll => options.isNotEmpty;
  static const origin = 'https://egoshie.github.io/ilahi-tefekkur/';
  static Campaign? parse(Object? raw, {required bool signedIn}) {
    if (raw is! Map<String, dynamic>) return null;
    try {
      final id = raw['id'] as String;
      final title = (raw['title'] as String).trim();
      final msg = (raw['message'] as String).trim();
      final choices = List<String>.from(raw['options'] as List);
      final many = raw['multiple'] as bool;
      final poll = raw['kind'] == 'poll';
      final url = raw['url'] as String?;
      final button = raw['button'] as String?;
      final seen = poll ? raw['dismissal'] as String : id;
      if (!RegExp(r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$')
              .hasMatch(id) ||
          title.isEmpty ||
          title.runes.length > 100 ||
          msg.runes.length > 800) {
        return null;
      }
      if (poll) {
        if (!signedIn ||
            !RegExp(r'^[a-f0-9]{64}$').hasMatch(seen) ||
            choices.length < 2 ||
            choices.length > 8 ||
            choices.toSet().length != choices.length ||
            choices.any((x) => x.trim().isEmpty || x.runes.length > 80) ||
            url != null ||
            button != null) {
          return null;
        }
      } else {
        if (raw['kind'] != 'announcement' ||
            choices.isNotEmpty ||
            many ||
            msg.isEmpty ||
            (url == null) != (button == null)) {
          return null;
        }
        if (url != null &&
            (!['', 'support.html', 'privacy.html', 'eula.html', 'index.html']
                    .any((s) => url == origin + s) ||
                button!.trim().isEmpty ||
                button.runes.length > 40)) {
          return null;
        }
      }
      return Campaign._(
          id, title, msg, choices, many, url, button, 'campaign208.$seen');
    } catch (_) {
      return null;
    }
  }

  static Campaign? next(List<dynamic> items, SharedPreferences prefs,
      {required bool signedIn}) {
    for (final raw in items) {
      final c = parse(raw, signedIn: signedIn);
      if (c != null && prefs.getBool(c.key) != true) return c;
    }
    return null;
  }
}

class CampaignHost extends StatefulWidget {
  const CampaignHost({required this.child, super.key});
  final Widget child;
  @override
  State<CampaignHost> createState() => _Host();
}

class _Host extends State<CampaignHost> with WidgetsBindingObserver {
  Timer? retry;
  int retries = 0;
  void later(String? uid, int ticket) {
    if (!mounted || ticket != session || shown || retries >= 4) return;
    retry?.cancel();
    retry = Timer(Duration(seconds: 2 << retries++), () {
      if (mounted && ticket == session && !shown) unawaited(check(uid, ticket));
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || shown || subscription == null) {
      return;
    }
    retry?.cancel();
    retries = 0;
    unawaited(check(AppStartupService.currentUid, ++session));
  }

  final api = HuzurApiService();
  StreamSubscription<String?>? subscription;
  DialogRoute<bool>? opened;
  int session = 0;
  bool shown = false;
  String? language;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final code = Localizations.localeOf(context).languageCode;
    if (language != code) {
      language = code;
      unawaited(syncWidget208('widget208Language', code));
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(start());
    });
  }

  Future<void> start() async {
    try {
      await AppStartupService.ensureFirebaseReady()
          .timeout(const Duration(seconds: 20));
      if (!mounted) return;
      subscription = AppStartupService.authChanges()
          .map((_) => AppStartupService.currentUid)
          .distinct()
          .listen((uid) {
        if (!mounted) return;
        retry?.cancel();
        retries = 0;
        final ticket = ++session;
        shown = false;
        final active = opened;
        if (active != null && active.isActive) {
          active.navigator?.removeRoute(active);
        }
        if (!shown) unawaited(check(uid, ticket));
      }, onError: (_) {});
    } catch (_) {/* optional content cannot block startup */}
  }

  Future<void> check(String? uid, int ticket) async {
    final epoch = AppStartupService.epoch;
    bool valid() =>
        mounted &&
        session == ticket &&
        AppStartupService.currentUid == uid &&
        AppStartupService.epoch == epoch;
    try {
      final data = await api
          .iosCampaignRequest(uid)
          .timeout(const Duration(seconds: 15));
      final prefs = await SharedPreferences.getInstance();
      final c =
          Campaign.next(data['items'] as List, prefs, signedIn: uid != null);
      if (!mounted || !valid() || shown || c == null) return;
      if (ModalRoute.of(context)?.isCurrent != true ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        later(uid, ticket);
        return;
      }
      final route = DialogRoute<bool>(
          context: context,
          barrierColor: const Color(0x98000409),
          builder: (_) => CampaignCard(
              campaign: c,
              onVote: (choices) async {
                if (!valid() || uid == null) throw StateError('Session ended');
                final response = await api.iosCampaignRequest(uid,
                    poll: c.id, choices: choices);
                if (!valid() || response['recorded'] != true) {
                  throw StateError('No receipt');
                }
              }));
      shown = true;
      opened = route;
      final voted = await Navigator.of(context).push(route);
      if (opened == route) opened = null;
      if (!valid()) return;
      await prefs.setBool(c.key, true);
      if (mounted && valid() && voted == true) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(content: Text(context.l10n.campaignThanks)));
      }
    } catch (_) {
      if (valid()) later(uid, ticket);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    retry?.cancel();
    session++;
    subscription?.cancel();
    api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class CampaignCard extends StatefulWidget {
  const CampaignCard({super.key, required this.campaign, required this.onVote});
  final Campaign campaign;
  final Future<void> Function(List<int>) onVote;
  @override
  State<CampaignCard> createState() => _Card();
}

class _Card extends State<CampaignCard> {
  final selected = <int>{};
  bool busy = false, failed = false, closed = false;
  int? failureCode;
  static const gold = Color(0xFFF0D5A2);
  static const paper = Color(0xFFFAF6ED);
  Future<void> submit() async {
    if (busy || closed) return;
    final c = widget.campaign;
    if (c.poll && selected.isEmpty) return;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      if (c.poll) {
        await widget.onVote(selected.toList()..sort());
      } else if (c.url != null) {
        final ok = await const MethodChannel('com.ilahi.tefekkur/native_bridge')
            .invokeMethod<bool>('openExternalUrl', {'url': c.url}).timeout(
                const Duration(seconds: 8));
        if (ok != true) throw StateError('Link unavailable');
      }
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(c.poll);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          failed = true;
          failureCode = e is HuzurApiException ? e.statusCode : null;
          closed = const {404, 409, 410}.contains(failureCode);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = widget.campaign;
    final solid = GlassSettings.opaque(context);
    final card = Container(
        decoration: BoxDecoration(
            gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: solid
                    ? const [Color(0xff233245), Color(0xff0d131e)]
                    : const [
                        Color(0xef263346),
                        Color(0xf50c131e),
                        Color(0xe61e2028)
                      ]),
            border: Border.all(color: const Color(0x4DF5DBB5)),
            borderRadius: BorderRadius.circular(30)),
        child: DefaultTextStyle(
            style: const TextStyle(fontSize: 16, height: 1.38, color: paper),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(22, 10, 10, 0),
                  child: Row(children: [
                    Icon(
                        c.poll
                            ? Icons.bar_chart_rounded
                            : Icons.campaign_outlined,
                        color: gold),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(c.poll ? l.campaignPoll : l.campaignNotice,
                            style: const TextStyle(color: gold, fontSize: 14))),
                    IconButton(
                        tooltip: l.campaignClose,
                        color: paper,
                        onPressed: () => Navigator.of(context).pop(false),
                        icon: const Icon(Icons.close))
                  ])),
              Flexible(
                  child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(22, 6, 22, 22),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(c.title,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 23,
                                    height: 1.15)),
                            if (c.message.isNotEmpty)
                              Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Text(c.message)),
                            if (c.poll) ...[
                              Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 14),
                                  child: Text(
                                      c.multiple
                                          ? l.campaignMany
                                          : l.campaignSingle,
                                      style: const TextStyle(
                                          color: gold, fontSize: 14))),
                              for (var i = 0; i < c.options.length; i++)
                                Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Semantics(
                                        selected: selected.contains(i),
                                        button: true,
                                        child: Material(
                                            color: selected.contains(i)
                                                ? const Color(0x4239BBA0)
                                                : const Color(0x15FFFFFF),
                                            borderRadius:
                                                BorderRadius.circular(16),
                                            clipBehavior: Clip.antiAlias,
                                            child: InkWell(
                                                onTap: busy || closed
                                                    ? null
                                                    : () => setState(() {
                                                          if (!c.multiple) {
                                                            selected.clear();
                                                          }
                                                          if (!selected
                                                              .add(i)) {
                                                            selected.remove(i);
                                                          }
                                                        }),
                                                child: Padding(
                                                    padding:
                                                        const EdgeInsets.all(
                                                            14),
                                                    child: Row(children: [
                                                      Icon(
                                                          selected.contains(i)
                                                              ? (c.multiple
                                                                  ? Icons
                                                                      .check_box
                                                                  : Icons
                                                                      .radio_button_checked)
                                                              : (c.multiple
                                                                  ? Icons
                                                                      .check_box_outline_blank
                                                                  : Icons
                                                                      .radio_button_unchecked),
                                                          color: gold,
                                                          size: 21),
                                                      const SizedBox(width: 12),
                                                      Expanded(
                                                          child: Text(
                                                              c.options[i],
                                                              style:
                                                                  const TextStyle(
                                                                      color:
                                                                          paper,
                                                                      fontSize:
                                                                          16)))
                                                    ])))))),
                            ],
                            if (failed)
                              Text(
                                  switch (failureCode) {
                                    409 => l.campaignRecorded,
                                    404 || 410 => l.campaignClosed,
                                    401 || 403 => l.campaignAuth,
                                    429 => l.campaignBusy,
                                    _ => l.campaignError
                                  },
                                  style: const TextStyle(color: gold)),
                            const SizedBox(height: 16),
                            FilledButton(
                                style: FilledButton.styleFrom(
                                    backgroundColor: gold,
                                    foregroundColor: const Color(0xff0B1522),
                                    disabledBackgroundColor:
                                        const Color(0x28FFFFFF),
                                    disabledForegroundColor:
                                        const Color(0xffddd9d4),
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 14, horizontal: 12)),
                                onPressed: busy ||
                                        closed ||
                                        (c.poll && selected.isEmpty)
                                    ? null
                                    : submit,
                                child: busy
                                    ? const SizedBox.square(
                                        dimension: 20,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2))
                                    : Text(
                                        c.poll
                                            ? l.campaignVote
                                            : c.button ?? l.campaignOK,
                                        textAlign: TextAlign.center)),
                            if (c.url != null)
                              TextButton(
                                  onPressed: () =>
                                      Navigator.of(context).pop(false),
                                  child: Text(l.campaignOK,
                                      style: const TextStyle(color: paper)))
                          ])))
            ])));
    return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: ClipRRect(
                borderRadius: BorderRadius.circular(30),
                child: solid
                    ? card
                    : BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                        child: card))));
  }
}
