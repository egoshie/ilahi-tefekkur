import 'dart:async';
import 'package:adhan/adhan.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/huzur_api_service.dart';
import 'package:ilahi_tefekkur/core/services/prayer_service.dart';
import 'package:ilahi_tefekkur/features/campaigns/ios_campaign.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';
import 'package:shared_preferences/shared_preferences.dart';

final poll = <String, dynamic>{
  'id': 'bcecb206-3dd1-465b-bfee-0232992f41bf',
  'kind': 'poll',
  'title': 'Anket 208',
  'message': 'Bir yenilik seçin',
  'multiple': true,
  'options': ['A', 'B', 'C'],
  'dismissal': 'a' * 64,
};
final notice = {
  ...poll,
  'multiple': false,
  'options': <String>[],
  'kind': 'announcement'
};

Future<void> present(WidgetTester t, Map<String, dynamic> raw,
    Future<void> Function(List<int>) vote,
    {String lang = 'tr', double scale = 1}) async {
  await t.pumpWidget(MaterialApp(
      locale: Locale(lang),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!),
      home: Scaffold(
          body: Builder(
              builder: (context) => TextButton(
                  onPressed: () {
                    showDialog<bool>(
                        context: context,
                        builder: (_) => CampaignCard(
                            campaign: Campaign.parse(raw, signedIn: true)!,
                            onVote: vote));
                  },
                  child: const Text('open'))))));
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
}

void main() {
  test('Thirty local dates across year and no location sent to extension', () {
    final map = widgetSchedule(
        DateTime(2026, 12, 31),
        (n) => PrayerTimes(
            Coordinates(41, 29),
            DateComponents.from(DateTime(2026, 12, 31 + n)),
            CalculationMethod.turkey.getParameters()));
    expect(map.length, 30);
    expect(map['20270101'], hasLength(6));
    expect(
        map.values.expand((x) => x), everyElement(inInclusiveRange(0, 1439)));
  });
  test('only exact approved HTTPS destinations, guest notices only', () {
    final link = {
      ...notice,
      'url': '${Campaign.origin}privacy.html',
      'button': 'Privacy'
    };
    expect(Campaign.parse(link, signedIn: false), isNotNull);
    for (final url in [
      'javascript:x',
      'https://other.org/',
      '${Campaign.origin}../x',
      '${Campaign.origin}?t=1'
    ]) {
      expect(Campaign.parse({...link, 'url': url}, signedIn: true), isNull);
    }
    expect(Campaign.parse(poll, signedIn: false), isNull);
    expect(
        Campaign.parse({
          ...poll,
          'options': ['x', 'x']
        }, signedIn: true),
        isNull);
  });
  test('local dismissal survives relaunch, poll key belongs to just one viewer',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    for (final row in [notice, poll]) {
      final c = Campaign.next([row], prefs, signedIn: true)!;
      await prefs.setBool(c.key, true);
      await prefs.reload();
      expect(Campaign.next([row], prefs, signedIn: true), isNull);
    }
    expect(
        Campaign.next([
          {...poll, 'dismissal': 'b' * 64}
        ], prefs, signedIn: true),
        isNotNull);
  });
  testWidgets('lost vote receipt never prompts a second vote', (t) async {
    await present(
        t,
        poll,
        (_) async =>
            throw const HuzurApiException('recorded', statusCode: 409));
    await t.tap(find.text('A'));
    await t.pump();
    await t.tap(find.text('Oyumu gönder'));
    await t.pumpAndSettle();
    expect(find.text('Oyun zaten kaydedildi.'), findsOneWidget);
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
  });
  for (final many in [false, true]) {
    testWidgets('explicit vote multiple=$many, double tap and dispose',
        (t) async {
      final received = <List<int>>[];
      final done = Completer<void>();
      await present(t, {...poll, 'multiple': many}, (choices) async {
        received.add(choices);
        await done.future;
      });
      await t.tap(find.text('B'));
      await t.pump();
      await t.tap(find.text('A'));
      await t.pump();
      expect(received, isEmpty);
      await t.tap(find.text('Oyumu gönder'));
      await t.tap(find.text('Oyumu gönder'));
      expect(received, [
        many ? [0, 1] : [0]
      ]);
      await t.tap(find.byIcon(Icons.close));
      await t.pumpAndSettle();
      done.complete();
      await t.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
  testWidgets('closed poll cannot be submitted again', (t) async {
    await present(t, poll,
        (_) async => throw const HuzurApiException('gone', statusCode: 410));
    await t.tap(find.text('A'));
    await t.pump();
    await t.tap(find.text('Oyumu gönder'));
    await t.pumpAndSettle();
    expect(find.text('Anket artık açık değil.'), findsOneWidget);
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
  });
  for (final lang in ['tr', 'en', 'ar']) {
    testWidgets('narrow, large dynamic type and dismissal $lang', (t) async {
      await t.binding.setSurfaceSize(const Size(320, 480));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await present(
          t,
          {...poll, 'title': 'عنوان طويل ' * 6, 'message': 'نص ' * 130},
          (_) async => fail('no vote'),
          lang: lang,
          scale: 2);
      expect(Directionality.of(t.element(find.byType(CampaignCard))),
          lang == 'ar' ? TextDirection.rtl : TextDirection.ltr);
      await t.tap(find.byIcon(Icons.close));
      await t.pumpAndSettle();
      expect(find.byType(CampaignCard), findsNothing);
      expect(t.takeException(), isNull);
    });
  }
}
