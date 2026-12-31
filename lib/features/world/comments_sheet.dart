import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/services/dua_submission.dart';
import '../../core/services/huzur_api_service.dart';
import '../../l10n/language.dart';
import 'dua_community_panel.dart' show safePrayerMask;
import 'prayer_identity.dart';

typedef _Row = Map<String, dynamic>;

class CommentsSheet extends StatefulWidget {
  const CommentsSheet(
      {super.key,
      required this.api,
      required this.post,
      required this.uid,
      required this.current,
      required this.changed,
      required this.login});
  final HuzurApiService api;
  final String post;
  final String? uid;
  final bool Function() current;
  final ValueChanged<String?> changed;
  final VoidCallback login;
  @override
  State<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<CommentsSheet> {
  final input = TextEditingController();
  final focus = FocusNode();
  final pages = <String?, List<_Row>>{};
  final cursors = <String?, String?>{};
  final loading = <String?>{};
  final expanded = <String>{};
  final failures = <String?>{};
  final scroll = ScrollController();
  _Row identity = {};
  String? preview;
  _Row? replying;
  int revision = 0;
  String? message, operation;
  (String, String?, String?)? attempt;
  bool writing = false;
  bool get valid => mounted && widget.current();
  static const gold = Color(0xffebce98);

  @override
  void initState() {
    super.initState();
    unawaited(load());
    if (widget.uid != null) unawaited(author());
  }

  Future<void> author() async {
    try {
      final data = await widget.api.duaAuthorPreview(widget.uid!);
      if (valid) setState(() => identity = data);
    } catch (_) {/* No preview means anonymous only. */}
  }

  @override
  void dispose() {
    input.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> load({String? root, bool reset = false}) async {
    if (!valid) return;
    if (reset) {
      revision++;
      pages.clear();
      cursors.clear();
      loading.clear();
      expanded.clear();
      failures.clear();
    }
    if (!loading.add(root)) return;
    final request = revision;
    setState(() => failures.remove(root));
    try {
      final result = await widget.api.comments(widget.post, widget.uid,
          parent: root, cursor: cursors[root]);
      if (!valid || revision != request) return;
      final rows = (result['comments'] as List).cast<_Row>();
      final merged = {
        for (final row in [...?pages[root], ...rows]) row['id'] as String: row
      };
      pages[root] = merged.values.toList();
      cursors[root] = result['next'] as String?;
    } catch (e) {
      if (valid && revision == request) {
        failures.add(root);
        message = reason(e);
      }
    } finally {
      if (valid && revision == request) setState(() => loading.remove(root));
    }
  }

  String reason(Object e) {
    final t = context.l10n;
    if (e is HuzurApiException) {
      if (e.apiCode == 'preview_changed') return t.iosAuthorChanged;
      return switch (e.statusCode) {
        401 => t.commentSignIn,
        403 => t.commentBlocked,
        404 || 410 => t.commentGone,
        422 => t.commentInvalid,
        429 => t.commentLimit,
        _ => t.commentFailed
      };
    }
    return t.commentFailed;
  }

  String label(_Row row) =>
      publicHandle(row['author_username']) ??
      safePrayerMask(row['author_mask']) ??
      context.l10n.prayerAuthorAnonymous;

  Future<void> send() async {
    if (!valid || writing || widget.uid == null) return;
    final body = input.text.trim();
    if (body.runes.length < 2 || body.runes.length > 300) {
      setState(() => message = context.l10n.commentInvalid);
      return;
    }
    final args = (body, replying?['id'] as String?, preview);
    if (attempt != args) {
      attempt = args;
      operation = DuaSubmission.newOperationId();
    }
    focus.unfocus();
    setState(() {
      writing = true;
      message = null;
    });
    try {
      final result = await widget.api.writeComment(
          widget.post, widget.uid!, body, operation!,
          target: args.$2, preview: preview);
      if (!valid) return;
      if (result['id'] is! String || result['created'] != true) {
        throw const FormatException();
      }
      final root = result['parent_comment_id'] as String?;
      input.clear();
      replying = null;
      preview = null;
      attempt = null;
      widget.changed(null);
      if (root == null) {
        if (scroll.hasClients) scroll.jumpTo(0);
        await load(reset: true);
      } else {
        final previous = pages[null]?.where((r) => r['id'] == root).firstOrNull;
        if (previous != null && result['reply_count'] is int) {
          previous['reply_count'] = result['reply_count'];
        }
        expanded.add(root);
        if (!loading.contains(root) && cursors[root] == null) {
          pages.remove(root);
          await load(root: root);
        }
      }
    } catch (e) {
      if (valid) {
        message = reason(e);
        if (e is HuzurApiException && e.apiCode == 'preview_changed') {
          preview = null;
          unawaited(author());
        }
      }
    } finally {
      if (valid) setState(() => writing = false);
    }
  }

  Future<void> action(_Row row, String choice) async {
    if (!valid || writing) return;
    if (widget.uid == null) {
      widget.login();
      return;
    }
    focus.unfocus();
    final t = context.l10n;
    final action = choice == 'delete' || choice == 'block' ? choice : 'report';
    if (action != 'report') {
      final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: Text(
                      action == 'delete' ? t.commentConfirm : t.blockThisUser),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: Text(t.cancel)),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: Text(
                            action == 'delete' ? t.commentDelete : t.block))
                  ]));
      if (confirmed != true || !valid || writing) return;
    }
    setState(() {
      writing = true;
      message = null;
    });
    try {
      final data = await widget.api.moderateComment(
          row['id'], widget.uid!, action,
          reason: action == 'report' ? choice : null);
      if (!valid) return;
      replying = null;
      if (action == 'report') message = t.reportReceived;
      widget.changed(action == 'block' ? data['public_id'] as String? : null);
      if (action == 'block' && data['post_blocked'] == true) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.pop(context);
        }
        return;
      }
      await load(reset: true);
    } catch (e) {
      if (valid) message = reason(e);
    } finally {
      if (valid) setState(() => writing = false);
    }
  }

  Future<void> choose() async {
    focus.unfocus();
    final value = await showModalBottomSheet<(String?,)>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
            child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.l10n.commentRules),
                      const SizedBox(height: 14),
                      AuthorOptions(
                          data: identity,
                          mask: safePrayerMask(identity['mask']),
                          selected: preview,
                          allowBoth: true,
                          onSelect: (v) => Navigator.pop(ctx, (v,))),
                    ]))));
    if (valid && value != null) setState(() => preview = value.$1);
  }

  Widget pageEnd(String? id) {
    final t = context.l10n;
    if (loading.contains(id)) {
      return const Center(
          child: Padding(
              padding: EdgeInsets.all(14),
              child: CircularProgressIndicator(strokeWidth: 2)));
    }
    if (failures.contains(id) || cursors[id] != null) {
      return TextButton(
          onPressed: () => load(root: id),
          child: Text(failures.contains(id) ? t.retry : t.commentMore));
    }
    if (id == null && pages[null]?.isEmpty == true) {
      return Padding(
          padding: const EdgeInsets.all(24),
          child: Text(t.commentEmpty, textAlign: TextAlign.center));
    }
    return const SizedBox.shrink();
  }

  Widget row(_Row item) {
    final t = context.l10n;
    final id = item['id'] as String;
    final root = item['parent_comment_id'] == null;
    final n = item['reply_count'] as int? ?? 0;
    final mention = publicHandle(item['reply_username']) ??
        safePrayerMask(item['reply_mask']);
    return Padding(
        key: ValueKey(id),
        padding:
            EdgeInsetsDirectional.only(start: root ? 0 : 22, top: 8, bottom: 4),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
                child: PrayerAuthor(
                    post: item,
                    mask: safePrayerMask(item['author_mask']),
                    comment: true)),
            PopupMenuButton<String>(
                tooltip:
                    item['is_mine'] == true ? t.commentDelete : t.reportOrBlock,
                enabled: !writing,
                onSelected: (v) => action(item, v),
                itemBuilder: (_) => [
                      if (item['is_mine'] == true)
                        PopupMenuItem(
                            value: 'delete', child: Text(t.commentDelete))
                      else ...[
                        PopupMenuItem(
                            enabled: widget.uid == null,
                            value: 'report',
                            child: Text(t.commentReport)),
                        for (final reason in {
                          'spam': t.spam,
                          'inappropriate': t.inappropriateContent,
                          'personal_information': t.personalInformation,
                          'harassment': t.harassmentOrTargeting,
                          'other': t.otherLabel
                        }.entries)
                          PopupMenuItem(
                              value: reason.key, child: Text(reason.value)),
                        PopupMenuItem(value: 'block', child: Text(t.blockUser))
                      ]
                    ])
          ]),
          Text.rich(
              TextSpan(children: [
                if (!root && mention != null)
                  TextSpan(
                      text: '\u2068$mention\u2069  ',
                      style: const TextStyle(
                          color: gold, fontWeight: FontWeight.w500)),
                TextSpan(text: item['body'] as String)
              ]),
              style: const TextStyle(
                  color: Color(0xfff8f4ee), fontSize: 16, height: 1.45)),
          Wrap(spacing: 6, children: [
            TextButton(
                onPressed: writing
                    ? null
                    : () {
                        if (widget.uid == null) {
                          widget.login();
                          return;
                        }
                        setState(() {
                          replying = item;
                          message = null;
                        });
                        focus.requestFocus();
                      },
                child: Text(t.commentReply)),
            if (root && n > 0)
              TextButton(
                  onPressed: () {
                    if (!expanded.remove(id)) {
                      expanded.add(id);
                      if (!pages.containsKey(id)) unawaited(load(root: id));
                    }
                    setState(() {});
                  },
                  child: Text(
                      expanded.contains(id)
                          ? t.commentCollapse
                          : '— $n · ${t.commentReplies}',
                      style: const TextStyle(color: gold)))
          ])
        ]));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final view = MediaQuery.of(context);
    final known = preview == null
        ? t.prayerAuthorAnonymous
        : preview == identity['username_confirmation']
            ? publicHandle(identity['username'])
            : safePrayerMask(identity['mask']);
    final items = <_Row?>[];
    for (final root in pages[null] ?? const <_Row>[]) {
      items.add(root);
      if (expanded.contains(root['id'])) {
        items.addAll(pages[root['id']] ?? const []);
        items.add({'end': root['id']});
      }
    }
    return Padding(
        padding: EdgeInsets.only(bottom: view.viewInsets.bottom),
        child: FractionallySizedBox(
            heightFactor: .96,
            child: Material(
                color: const Color(0xff111925),
                clipBehavior: Clip.antiAlias,
                shape: const RoundedRectangleBorder(
                    side: BorderSide(color: Color(0x40eddabb)),
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(28))),
                child: SafeArea(
                    top: false,
                    child: LayoutBuilder(builder: (ctx, bounds) {
                      final tiny = bounds.maxHeight < 335;
                      return Column(children: [
                        Row(children: [
                          IconButton(
                              onPressed: () => Navigator.maybePop(context),
                              tooltip: t.closeLabel,
                              icon: const Icon(Icons.close)),
                          Expanded(
                              child: Text(t.commentsTitle,
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w600))),
                          IconButton(
                              onPressed: writing
                                  ? null
                                  : () {
                                      message = null;
                                      replying = null;
                                      load(reset: true);
                                    },
                              tooltip: t.retry,
                              icon: const Icon(Icons.refresh))
                        ]),
                        const Divider(height: 1),
                        Expanded(
                            child: ListView.builder(
                                controller: scroll,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 16),
                                keyboardDismissBehavior:
                                    ScrollViewKeyboardDismissBehavior.onDrag,
                                itemCount: items.length + 1,
                                itemBuilder: (_, i) {
                                  if (i == items.length) return pageEnd(null);
                                  final current = items[i]!;
                                  return current.containsKey('end')
                                      ? pageEnd(current['end'])
                                      : row(current);
                                })),
                        ConstrainedBox(
                            constraints: BoxConstraints(
                                maxHeight:
                                    bounds.maxHeight * (tiny ? 0.7 : 0.49)),
                            child: SingleChildScrollView(
                                reverse: true,
                                padding:
                                    const EdgeInsets.fromLTRB(12, 3, 12, 9),
                                child: Column(children: [
                                  if (message != null)
                                    Semantics(
                                        liveRegion: true,
                                        child: Text(message!,
                                            style:
                                                const TextStyle(color: gold))),
                                  if (widget.uid == null)
                                    TextButton(
                                        onPressed: widget.login,
                                        child: Text(t.commentSignIn))
                                  else ...[
                                    if (replying != null)
                                      Row(children: [
                                        Expanded(
                                            child: Text(
                                                '${t.commentTarget} · \u2068${label(replying!)}\u2069',
                                                maxLines: 1,
                                                overflow:
                                                    TextOverflow.ellipsis)),
                                        IconButton(
                                            onPressed: writing
                                                ? null
                                                : () => setState(
                                                    () => replying = null),
                                            icon: const Icon(Icons.close,
                                                size: 18),
                                            tooltip: t.cancel)
                                      ]),
                                    Align(
                                        alignment:
                                            AlignmentDirectional.centerStart,
                                        child: TextButton.icon(
                                            onPressed: writing ? null : choose,
                                            icon: const Icon(
                                                Icons.visibility_outlined,
                                                size: 16),
                                            label: Text(
                                                '${t.commentIdentity} · \u2068${known ?? t.prayerAuthorAnonymous}\u2069',
                                                maxLines: 1,
                                                overflow:
                                                    TextOverflow.ellipsis))),
                                    Row(children: [
                                      Expanded(
                                          child: TextField(
                                              controller: input,
                                              focusNode: focus,
                                              readOnly: writing,
                                              onTapOutside: (_) =>
                                                  focus.unfocus(),
                                              maxLength: 300,
                                              minLines: 1,
                                              maxLines: tiny ? 1 : 3,
                                              decoration: InputDecoration(
                                                  counterText: '',
                                                  hintText: t.commentWrite,
                                                  filled: true,
                                                  border: OutlineInputBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              25))))),
                                      const SizedBox(width: 6),
                                      IconButton.filled(
                                          tooltip: t.commentSend,
                                          onPressed: writing ? null : send,
                                          style: IconButton.styleFrom(
                                              backgroundColor: gold,
                                              foregroundColor: Colors.black),
                                          icon: writing
                                              ? const SizedBox.square(
                                                  dimension: 18,
                                                  child:
                                                      CircularProgressIndicator(
                                                          strokeWidth: 2))
                                              : const Icon(Icons.arrow_upward))
                                    ])
                                  ]
                                ])))
                      ]);
                    })))));
  }
}
