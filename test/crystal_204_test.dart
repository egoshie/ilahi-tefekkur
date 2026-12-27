import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/dua_submission.dart';
import 'package:ilahi_tefekkur/core/services/huzur_api_service.dart';
import 'package:ilahi_tefekkur/core/services/quran_rewarded_ad_service.dart';
import 'package:ilahi_tefekkur/features/world/dua_share_actions.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _id = '646863de-4d0d-488b-90b9-f44e34977b61';

class _Api extends HuzurApiService {
  String state = 'available';
  int calls = 0;
  @override
  Future<Map<String, dynamic>> shareStatus(String uid) async {
    if (state == 'old') {
      throw const HuzurApiException('missing', statusCode: 404);
    }
    return {
      'purpose': 'share-v1',
      'state': state,
      if (state == 'ready') 'credit': _id
    };
  }

  @override
  Future<Map<String, dynamic>> checkShare(
      String uid, String body, String country,
      {bool reserve = false}) async {
    if (!reserve) return shareStatus(uid);
    calls++;
    state = 'pending';
    return {
      'purpose': 'share-v1',
      'state': 'reserved',
      'sid': 'f' * 48,
      'placement': QuranRewardedAdService.activePlacementId
    };
  }
}

void main() {
  for (final locale in ['tr', 'en', 'ar']) {
    testWidgets(
        '$locale delayed callback, restart and explicit single confirmation',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final api = _Api();
      var count = 0;
      bool current = true;
      final t = lookupAppLocalizations(Locale(locale));
      Future<void> open() async {
        await tester.pumpWidget(ProviderScope(
            overrides: [
              shareVideoProvider.overrideWithValue((valid, reserve) async {
                expect(valid(), isTrue);
                expect(await reserve(), 'f' * 48);
                return const RewardedAdOutcome(RewardedAdResult.earned);
              })
            ],
            child: MaterialApp(
                locale: Locale(locale),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                home: Scaffold(
                    body: DuaShareActions(
                        uid: 'one',
                        api: api,
                        current: () => current,
                        draft: () => 'Example text',
                        sending: false,
                        confirm: (id) async {
                          expect(id, _id);
                          count++;
                        },
                        cancel: () {})))));
        await tester.pumpAndSettle();
      }

      await open();
      await tester.tap(find.text(t.shareOne));
      await tester.tap(find.text(t.shareOne));
      await tester.pumpAndSettle();
      expect(find.text(t.sharePending), findsOneWidget);
      expect(api.calls, 1);
      expect(count, 0);
      expect((await DuaSubmission('one').read())?['body'], 'Example text');
      expect(await DuaSubmission('two').read(), isNull);
      await tester.pumpWidget(const SizedBox());
      api.state = 'ready';
      await open();
      expect(find.text(t.shareReady), findsOneWidget);
      expect(count, 0);
      current = false;
      await tester.tap(find.text(t.postPrayer));
      expect(count, 0);
      current = true;
      await tester.tap(find.text(t.postPrayer));
      await tester.pumpAndSettle();
      expect(count, 1);
      expect(api.calls, 1);
    });
  }
  for (final state in ['old', 'available', 'pending']) {
    testWidgets('no launch when unavailable, opted out or pending: $state',
        (tester) async {
      SharedPreferences.setMockInitialValues(
          {'huzur_test_ads_allowed_v1': false});
      final api = _Api()..state = state;
      await tester.pumpWidget(ProviderScope(
          child: MaterialApp(
              home: Scaffold(
                  body: DuaShareActions(
                      uid: 'one',
                      api: api,
                      current: () => true,
                      draft: () => 'Example text',
                      sending: false,
                      confirm: (_) async => fail('auto submit'),
                      cancel: () {})))));
      await tester.pumpAndSettle();
      expect(find.text(appText.shareOne), findsNothing);
      expect(
          find.text(state == 'old'
              ? appText.shareUnavailable
              : state == 'pending'
                  ? appText.sharePending
                  : appText.enableAds),
          findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      expect(api.calls, 0);
    });
  }
}
