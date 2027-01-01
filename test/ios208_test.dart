import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/huzur_api_service.dart';
import 'package:ilahi_tefekkur/core/services/pricing_and_premium_service.dart';
import 'package:ilahi_tefekkur/core/theme/special_badge.dart';
import 'package:ilahi_tefekkur/features/world/comments_sheet.dart';
import 'package:ilahi_tefekkur/features/world/prayer_identity.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';

class _API extends HuzurApiService {
  bool deleted = false;
  final writes = <String>[];
  @override
  Future<Map<String, dynamic>> comments(String post, String? uid,
          {String? parent, String? cursor}) async =>
      {
        'comments': <Map<String, dynamic>>[
          if (parent == null)
            {
              'id': 'root',
              'deleted': deleted,
              'author_username': 'gold_user',
              'is_premium': true,
              'body': 'Hello',
              'reply_count': 1
            }
          else
            {
              'id': 'answer',
              'parent_comment_id': 'root',
              'reply_username': 'gold_user',
              'body': 'A reply',
              'author_mask': null,
              'is_premium': false
            }
        ]
      };
  @override
  Future<Map<String, dynamic>> duaAuthorPreview(String owner) async =>
      {'username': 'reader', 'username_confirmation': 'a' * 64};
  @override
  Future<Map<String, dynamic>> writeComment(
      String post, String uid, String body, String operation,
      {String? target, String? preview}) async {
    writes.add(operation);
    if (writes.length == 1) throw const HuzurApiException('offline');
    return {'id': 'added', 'created': true};
  }
}

void main() {
  test('uncertain comment retries survive sheet close and are account scoped',
      () async {
    SharedPreferences.setMockInitialValues({});
    const retry = HuzurApiService.commentAttempt;
    const intent = ['post', 'private body', null, null];
    expect(await retry('first', intent, 'op1'), 'op1');
    expect(await retry('first', intent, 'other'), 'op1');
    expect(await retry('second', intent, 'op2'), 'op2');
    expect(await retry('first', [...intent, 'parent'], 'op3'), 'op3');
    final prefs = await SharedPreferences.getInstance();
    expect(
        prefs
            .getKeys()
            .any((k) => k.contains('private body') || k.contains('first')),
        false);
    await HuzurApiService.clearCommentRetries('first');
    expect(await retry('first', intent, 'new'), 'new');
    expect(await retry('second', intent, 'another'), 'op2');
  });
  test('Recovery needs verified same account and environment', () {
    const token = 'abcdef12-1234-1234-1234-123456789abc';
    final row = {
      'accountToken': token.toUpperCase(),
      'hasAppAccountToken': true,
      'storeEnvironment': 'Production',
      'verified': true
    };
    const can = PremiumServiceNotifier.recoverable;
    expect(can(row, token, 'Production'), true);
    expect(can(row, token, 'Sandbox'), false);
    expect(
        can(row, 'bbcdef12-1234-1234-1234-123456789abc', 'Production'), false);
    for (final key in row.keys) {
      expect(can({...row, key: null}, token, 'Production'), false);
    }
  });
  test('linked monthly does not hide an unfinished lifetime upgrade', () {
    final now = DateTime.utc(2026, 12, 30);
    final end = now.add(const Duration(days: 2)).millisecondsSinceEpoch;
    const plan = 'com.ilahi.tefekkur.monthly';
    final monthly = <Object?, Object?>{
      'productId': plan,
      'transactionId': '123',
      'originalId': '123',
      'storeEnvironment': 'Sandbox',
      'verified': true,
      'expiresAt': end
    };
    final lifetime = <Object?, Object?>{
      'productId': 'com.ilahi.tefekkur.lifetime_access',
      'transactionId': '321',
      'originalId': '321',
      'storeEnvironment': 'Sandbox',
      'verified': true
    };
    final server = <String, dynamic>{
      'uid': 'test',
      'environment': 'Sandbox',
      'entitlements': [
        <String, dynamic>{
          'uid': 'test',
          'environment': 'Sandbox',
          'transaction_id': '123',
          'original_transaction_id': '123',
          'product_id': plan,
          'status': 'active',
          'verified': true,
          'is_premium': true,
          'expires_at_ms': end
        }
      ]
    };
    const pending = PremiumServiceNotifier.missingTransactions;
    expect(pending([monthly, lifetime], server, 'test', now), {'321'});
    expect(pending([monthly], server, 'test', now), isEmpty);
    for (final field in [
      {'revoked': true},
      {'storeEnvironment': 'Production'},
      {'verified': false}
    ]) {
      expect(
          pending([
            monthly,
            {...lifetime, ...field}
          ], server, 'test', now),
          isEmpty);
    }
    expect(
        () => pending([monthly], server, 'other', now), throwsFormatException);
  });
  for (final l in ['tr', 'en', 'ar']) {
    final t = lookupAppLocalizations(Locale(l));
    Widget app(Widget child) => MaterialApp(
        locale: Locale(l),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(resizeToAvoidBottomInset: false, body: child));
    testWidgets('208 $l anonymous hides premium, gold for verified name',
        (tester) async {
      await tester.pumpWidget(app(const Column(children: [
        PrayerAuthor(post: {'is_premium': true}, mask: null, comment: true),
        PrayerAuthor(
            post: {'author_username': 'gold_user', 'is_premium': true},
            mask: null,
            comment: true),
        PrayerAuthor(
            post: {'author_username': 'plain', 'is_premium': false},
            mask: null,
            comment: true)
      ])));
      expect(find.byType(SpecialBadge), findsOneWidget);
      expect(tester.widget<Text>(find.text('@gold_user')).style?.color,
          const Color(0xffe5b84b));
      expect(tester.widget<Text>(find.text('@plain')).style?.color,
          isNot(const Color(0xffe5b84b)));
      expect(find.text(t.prayerAuthorAnonymous), findsOneWidget);
    });
    testWidgets('deleted thread preserves replies but no identity $l',
        (tester) async {
      final api = _API()..deleted = true;
      addTearDown(api.close);
      await tester.pumpWidget(app(CommentsSheet(
          api: api,
          post: 'p',
          uid: 'one',
          current: () => true,
          changed: (_) {},
          login: () {})));
      await tester.pumpAndSettle();
      expect(find.text(t.commentDeleted), findsOneWidget);
      expect(find.text('@gold_user'), findsNothing);
      expect(find.text(t.commentReply), findsNothing);
      await tester.tap(find.textContaining(t.commentReplies));
      await tester.pumpAndSettle();
      expect(
          find.textContaining('A reply', findRichText: true), findsOneWidget);
    });
    testWidgets(
        '208 $l thread, cancel reply, keyboard, failed retry keeps operation',
        (tester) async {
      final api = _API();
      addTearDown(api.close);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(CommentsSheet(
          api: api,
          post: 'post',
          uid: 'one',
          current: () => true,
          changed: (_) {},
          login: () {})));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining(t.commentReplies));
      await tester.pumpAndSettle();
      expect(
          find.textContaining('A reply', findRichText: true), findsOneWidget);
      await tester.tap(find.text(t.commentReply).first);
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 250);
      await tester.pumpAndSettle();
      expect(find.textContaining(t.commentTarget), findsOneWidget);
      await tester.tap(find.byTooltip(t.cancel));
      await tester.pumpAndSettle();
      expect(find.textContaining(t.commentTarget), findsNothing);
      await tester.enterText(find.byType(TextField), 'My comment');
      await tester.tap(find.byTooltip(t.commentSend));
      await tester.pumpAndSettle();
      expect(find.text('My comment'), findsOneWidget);
      await tester.tap(find.byTooltip(t.commentSend));
      await tester.pumpAndSettle();
      expect(api.writes.length, 2);
      expect(api.writes.toSet().length, 1);
      expect(tester.takeException(), isNull);
    });
    testWidgets('208 $l guest reporting opens login', (tester) async {
      final api = _API();
      addTearDown(api.close);
      int opens = 0;
      await tester.pumpWidget(app(CommentsSheet(
          api: api,
          post: 'post',
          uid: null,
          current: () => true,
          changed: (_) {},
          login: () => opens++)));
      await tester.pumpAndSettle();
      for (final label in [t.commentReport, t.spam, t.blockUser]) {
        await tester.tap(find.byTooltip(t.reportOrBlock));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }
      expect(opens, 3);
      expect(api.writes, isEmpty);
    });
  }
}
