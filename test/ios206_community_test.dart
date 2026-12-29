import 'dart:async';
import 'package:ilahi_tefekkur/features/profile/account_legal_links.dart';
import 'package:ilahi_tefekkur/features/paywall/legal_document.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/theme/special_badge.dart';
import 'package:ilahi_tefekkur/features/profile/ios_email_change.dart';
import 'package:ilahi_tefekkur/features/world/prayer_identity.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';

void main() {
  const before = 'first@example.test', after = 'next@example.test';
  test('206 changing Firebase slot after reauth cannot send to a new account',
      () async {
    var active = true;
    final session = EmailChangeSession(before, () => active, (_) async {
      active = false;
      return true;
    }, (_) async => fail('sent after switch'),
        () async => fail('read after switch'));
    await expectLater(session.send(after, 'fixture'), throwsStateError);
    await expectLater(session.confirmed(after), throwsStateError);
  });
  test('206 binding stays unchanged until verified email reload', () async {
    String? verified = before;
    final events = <String>[];
    final session = EmailChangeSession(before, () => true, (_) async {
      events.add('auth');
      return true;
    }, (address) async {
      expect(address, after);
      events.add('link');
    }, () async => verified);
    for (final addr in [before, before.toUpperCase(), 'bad', '']) {
      await expectLater(session.send(addr, 'fixture'), throwsFormatException);
    }
    expect(events, isEmpty);
    await session.send(after, 'fixture');
    expect(events, ['auth', 'link']);
    expect(await session.confirmed(after), false);
    verified = after;
    expect(await session.confirmed(after), true);
  });
  test('206 failed reauth sends no link', () async {
    final s = EmailChangeSession(before, () => true, (_) async => false,
        (_) async => fail('link'), () async => null);
    await expectLater(s.send(after, 'fixture'), throwsStateError);
  });
  test('206 public authors are strictly scoped', () {
    for (final bad in [
      'ab',
      '@foo',
      'a@x.org',
      '\u202eabc',
      'An Ad',
      'a' * 25,
      null,
      1
    ]) {
      expect(publicHandle(bad), isNull);
    }
    expect(publicHandle('egex_4'), '@egex_4');
    expect(previewToken('a' * 63), isNull);
    expect(previewToken('a' * 64), 'a' * 64);
  });
  testWidgets('206 login legal controls open the bundled policies', (t) async {
    await t.pumpWidget(
        const MaterialApp(home: Scaffold(body: AccountLegalLinks())));
    for (final privacy in [true, false]) {
      await t
          .tap(find.text(privacy ? appText.privacyPolicy : appText.termsOfUse));
      await t.pumpAndSettle();
      expect(
          t.widget<LegalDocument>(find.byType(LegalDocument)).privacy, privacy);
      await t.pageBack();
      await t.pumpAndSettle();
    }
  });
  testWidgets('206 mask stays available to accounts without usernames',
      (t) async {
    String? key;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: AuthorOptions(
                data: {'confirmation': 'c' * 64},
                mask: 'Ha****',
                selected: null,
                onSelect: (v) => key = v))));
    await t.tap(find.byKey(const ValueKey('prayer-mask')));
    expect(key, 'c' * 64);
  });

  for (final offer in [true, false]) {
    testWidgets('206 badge membership card offer=$offer', (t) async {
      await t.pumpWidget(
          MaterialApp(home: Scaffold(body: MemberCard(offer: offer))));
      expect(find.text(appText.iosBadgeMessage), findsOneWidget);
      expect(find.text(appText.iosBadgeJoin),
          offer ? findsOneWidget : findsNothing);
    });
  }
  for (final lang in ['tr', 'en', 'ar']) {
    Widget host(Widget body) => MaterialApp(
        locale: Locale(lang),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.45)),
            child: child!),
        home: body);
    testWidgets(
        '206 $lang private by default, explicit username, mask or anonymous',
        (t) async {
      String? value;
      final u = 'a' * 64, m = 'b' * 64;
      await t.pumpWidget(host(Scaffold(
          body: SingleChildScrollView(
              child: SizedBox(
                  width: 280,
                  child: StatefulBuilder(
                      builder: (ctx, set) => AuthorOptions(
                              data: {
                                'username': 'example_206',
                                'username_confirmation': u,
                                'mask_confirmation': m
                              },
                              mask: 'Ha****',
                              selected: value,
                              onSelect: (v) => set(() => value = v))))))));
      await t.pumpAndSettle();
      expect(value, null);
      expect(find.byKey(const ValueKey('prayer-mask')), findsNothing);
      expect(Directionality.of(t.element(find.byType(AuthorOptions))),
          lang == 'ar' ? TextDirection.rtl : TextDirection.ltr);
      for (final pair in [('handle', u), ('anonymous', null)]) {
        await t.tap(find.byKey(ValueKey('prayer-${pair.$1}')));
        await t.pumpAndSettle();
        expect(value, pair.$2);
      }
      expect(t.takeException(), null);
    });
    testWidgets('206 $lang no forged badges, username independent of viewer',
        (t) async {
      for (final pin in [true, false]) {
        for (final name in ['example_206', null]) {
          await t.pumpWidget(host(Scaffold(
              body: PrayerAuthor(post: {
            'author_username': name,
            'is_premium': true,
            'pinned': pin
          }, mask: null))));
          await t.pumpAndSettle();
          expect(find.byType(SpecialBadge),
              name == null ? findsNothing : findsOneWidget);
          expect(find.text('@example_206'),
              name == null ? findsNothing : findsOneWidget);
        }
      }
      await t.pumpWidget(host(const Scaffold(
          body: PrayerAuthor(
              post: {'author_username': 'example_206', 'is_premium': 'true'},
              mask: null))));
      expect(find.byType(SpecialBadge), findsNothing);
      expect(t.takeException(), null);
    });
    testWidgets('206 $lang change email, keyboard, double tap, pending link',
        (t) async {
      t.view.physicalSize = const Size(320, 568);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final gate = Completer<bool>();
      int links = 0;
      await t.pumpWidget(host(ChangeEmailPage(
          session: EmailChangeSession(before, () => true, (_) => gate.future,
              (_) async {
        links++;
      }, () async => before))));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, after);
      await t.enterText(find.byType(TextField).last, 'fixture');
      t.view.viewInsets = const FakeViewPadding(bottom: 230);
      addTearDown(t.view.resetViewInsets);
      await t.pumpAndSettle();
      await t.ensureVisible(find.byType(FilledButton));
      await t.pumpAndSettle();
      final btn = t.widget<FilledButton>(find.byType(FilledButton)).onPressed!;
      btn();
      btn();
      gate.complete(true);
      await t.pumpAndSettle();
      expect(links, 1);
      expect(find.byType(TextField), findsOneWidget);
      t.widget<FilledButton>(find.byType(FilledButton)).onPressed!();
      await t.pumpAndSettle();
      expect(find.text(lookupAppLocalizations(Locale(lang)).iosLinkPending),
          findsOneWidget);
      expect(t.takeException(), null);
    });
  }
}
