import 'dart:async';
import 'package:ilahi_tefekkur/core/services/huzur_api_service.dart';
import 'package:ilahi_tefekkur/features/world/comments_sheet.dart';
import 'package:ilahi_tefekkur/features/world/prayer_identity.dart';
import 'package:ilahi_tefekkur/features/profile/ios_email_change.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/features/profile/ios_accounts.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';

class _PendingUser extends Fake implements User {
  @override
  String get uid => 'pending-user';
  @override
  String? get email => 'preview@example.invalid';
}

Widget _app(Widget child) => MaterialApp(
    locale: const Locale('tr'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: Scaffold(body: child));

void main() {
  final tr = lookupAppLocalizations(const Locale('tr'));
  for (final method in ['cancel', 'back', 'barrier']) {
    testWidgets('208 pending deletion password close by $method twice',
        (t) async {
      int cancellations = 0;
      await t.pumpWidget(_app(Builder(
          builder: (ctx) => TextButton(
              onPressed: () async {
                final result =
                    await confirmPassword(ctx, _PendingUser(), pending: true);
                if (result == null) cancellations++;
              },
              child: Text(tr.deleteMyAccount)))));
      for (int i = 0; i < 2; i++) {
        await t.tap(find.text(tr.deleteMyAccount));
        await t.pumpAndSettle();
        final input = find.byType(TextField);
        expect(t.widget<TextField>(input).controller!.text, isEmpty);
        await t.enterText(input, 'sample');
        if (method == 'cancel') {
          await t.tap(find.text(tr.cancel));
        } else if (method == 'barrier') {
          await t.tapAt(const Offset(4, 4));
        } else {
          await t.binding.handlePopRoute();
        }
        await t.pump();
        await t.pump(const Duration(milliseconds: 40));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(cancellations, i + 1);
        expect(input, findsNothing);
      }
    });
  }
  testWidgets('closing email change during reauthentication cannot send a link',
      (t) async {
    final auth = Completer<bool>();
    int sent = 0;
    final session = EmailChangeSession(
        'old@example.invalid', () => true, (_) => auth.future, (_) async {
      sent++;
    }, () async => null);
    await t.pumpWidget(_app(ChangeEmailPage(session: session)));
    await t.enterText(find.byType(TextField).first, 'next@example.invalid');
    await t.enterText(find.byType(TextField).last, 'fixture');
    await t.tap(find.byType(FilledButton));
    await t.pump();
    await t.pumpWidget(const SizedBox.shrink());
    auth.complete(true);
    await t.pumpAndSettle();
    expect(sent, 0);
    expect(t.takeException(), isNull);
  });
  for (final modal in ['identity', 'block', 'draft', 'report', 'write']) {
    testWidgets(
        'comment owner change removes $modal and ignores old completion',
        (t) async {
      final api = _ThreadApi();
      addTearDown(api.close);
      await t.pumpWidget(_app(api.sheet('first')));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'private draft');
      if (modal == 'identity') {
        await t.tap(find.textContaining(tr.commentIdentity));
        await t.pumpAndSettle();
        expect(find.byType(AuthorOptions), findsOneWidget);
      } else if (modal == 'block' || modal == 'report') {
        await t.tap(find.byTooltip(tr.reportOrBlock));
        await t.pumpAndSettle();
        await t.tap(find.text(modal == 'block' ? tr.blockUser : tr.spam));
        await t.pump();
        if (modal == 'block') {
          await t.pumpAndSettle();
          expect(find.text(tr.blockThisUser), findsOneWidget);
        }
      } else if (modal == 'write') {
        await t.tap(find.byTooltip(tr.commentSend));
        await t.pump();
      }
      await t.pumpWidget(_app(api.sheet('second')));
      api.moderated.complete({});
      api.write.complete({'created': true, 'id': 'added'});
      await t.pumpAndSettle();
      expect(
          find.text('comment by second', findRichText: true), findsOneWidget);
      expect(find.text('private draft'), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(AuthorOptions), findsNothing);
      expect(api.changes, 0);
      expect(t.takeException(), isNull);
    });
  }
  testWidgets(
      'reply collapse and reopen do not let stale reads replace a new reply',
      (t) async {
    final api = _ThreadApi();
    addTearDown(api.close);
    await t.pumpWidget(_app(api.sheet('first')));
    await t.pumpAndSettle();
    await t.tap(find.textContaining(tr.commentReplies));
    await t.pump();
    await t.tap(find.text(tr.commentCollapse));
    await t.pumpAndSettle();
    await t.tap(find.text(tr.commentReply));
    await t.enterText(find.byType(TextField), 'latest reply');
    await t.tap(find.byTooltip(tr.commentSend));
    api.write.complete({
      'created': true,
      'id': 'new',
      'parent_comment_id': 'root',
      'reply_count': 2
    });
    await t.pumpAndSettle();
    api.parent.complete({'comments': []});
    await t.pumpAndSettle();
    expect(find.text('latest reply', findRichText: true), findsOneWidget);
    expect(api.changes, 1);
    expect(t.takeException(), isNull);
  });
}

class _ThreadApi extends HuzurApiService {
  final parent = Completer<Map<String, dynamic>>();
  final write = Completer<Map<String, dynamic>>();
  final moderated = Completer<Map<String, dynamic>>();
  int reads = 0;
  int changes = 0;
  @override
  Future<Map<String, dynamic>> comments(String post, String? uid,
      {String? parent, String? cursor}) async {
    if (parent != null) {
      if (reads++ == 0) return this.parent.future;
      return {
        'comments': [
          {'id': 'new', 'body': 'latest reply', 'parent_comment_id': 'root'}
        ]
      };
    }
    return {
      'comments': [
        {
          'id': 'root',
          'author_username': 'reader',
          'body': 'comment by $uid',
          'reply_count': 1
        }
      ]
    };
  }

  @override
  Future<Map<String, dynamic>> duaAuthorPreview(String owner) async =>
      {'username': 'example', 'username_confirmation': 'f' * 64};
  @override
  Future<Map<String, dynamic>> writeComment(
          String post, String uid, String body, String operation,
          {String? target, String? preview}) =>
      write.future;
  @override
  Future<Map<String, dynamic>> moderateComment(
          String id, String uid, String action,
          {String? reason}) =>
      moderated.future;
  Widget sheet(String uid) => CommentsSheet(
      api: this,
      post: 'example',
      uid: uid,
      current: () => true,
      login: () {},
      changed: (_) => changes++);
}
