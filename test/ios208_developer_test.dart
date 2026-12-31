import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/theme/special_badge.dart';
import 'package:ilahi_tefekkur/features/world/prayer_identity.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';

void main() {
  for (final lang in ['tr', 'en', 'ar']) {
    testWidgets('208 $lang developer badge and independent membership',
        (t) async {
      final locale = Locale(lang);
      final labels = lookupAppLocalizations(locale);
      t.view.physicalSize = const Size(320, 568);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      Future<void> show(Map<String, dynamic> data,
          {String? mask, bool comment = false}) async {
        await t.pumpWidget(MaterialApp(
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
                body: PrayerAuthor(post: data, mask: mask, comment: comment))));
        await t.pumpAndSettle();
      }

      for (final data in [
        {'author_username': 'developer'},
        {'author_username': 'developer', 'is_developer': 'true'},
        {'author_username': 'developer', 'is_developer': 1},
        {'is_developer': true, 'is_premium': true},
        {'author_username': '!', 'is_developer': true}
      ]) {
        await show(data, comment: true);
        expect(find.byType(DeveloperBadge), findsNothing);
        expect(find.byType(SpecialBadge), findsNothing);
      }
      for (final comment in [false, true]) {
        for (final member in [true, false]) {
          await show({
            'author_username': 'example',
            'is_developer': true,
            'is_premium': member
          }, comment: comment);
          expect(find.byType(DeveloperBadge), findsOneWidget);
          expect(find.byType(SpecialBadge), findsNothing);
          expect(find.byTooltip(labels.developerBadge), findsOneWidget);
          if (comment) {
            expect(t.widget<Text>(find.text('@example')).style!.color,
                const Color(0xffe5b84b));
          }
          await t.tap(find.byType(DeveloperBadge));
          await t.pumpAndSettle();
          expect(find.text(labels.developerBadgeMessage), findsOneWidget);
          expect(find.text(labels.iosBadgeJoin), findsNothing);
          expect(find.text(labels.iosBadgeMessage), findsNothing);
          expect(
              Directionality.of(
                  t.element(find.text(labels.developerBadgeMessage))),
              lang == 'ar' ? TextDirection.rtl : TextDirection.ltr);
          await t.tap(find.byType(CloseButton));
          await t.pumpAndSettle();
        }
      }
      await show({'is_developer': true, 'pinned': true}, mask: 'Ha****');
      expect(find.byType(DeveloperBadge), findsOneWidget);
      await show({'is_premium': true}, mask: 'Ha****');
      expect(find.byType(DeveloperBadge), findsNothing);
      expect(find.byType(SpecialBadge), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
