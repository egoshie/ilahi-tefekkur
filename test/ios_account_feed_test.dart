import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/huzur_api_service.dart';
import 'package:ilahi_tefekkur/core/services/pricing_and_premium_service.dart';
import 'package:ilahi_tefekkur/features/world/dua_community_panel.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';

class _Feed extends HuzurApiService {
  _Feed(this.viewer, {this.fail = false});
  final String? viewer;
  final bool fail;
  @override
  Future<Map<String, dynamic>> getCurrentUser() async => {};
  @override
  Future<Map<String, dynamic>> getDuaPosts({int limit = 30}) async {
    final older = <String, dynamic>{
      'id': 'older', 'body': 'A pinned prayer', 'amin_count': 0,
      'is_mine': viewer == 'a', 'country_code': 'TR',
      'created_at': '2026-01-01T00:00:00Z',
    };
    return {
      'posts': [
        {...older, 'id': 'newer', 'body': 'Latest prayer', 'is_mine': false},
        older,
      ],
      'pins': fail ? null : {
        'phase': 'live', 'capability': 's2s-v2', 'verified_pair': true,
        'game_id': '800527360', 'placement': 'BP_Rewarded_iOS',
        'server_ms': 1000, 'can_pin': viewer == 'a',
        'posts': [{...older, 'pinned_until': 18000000}],
      },
    };
  }
}

void main() {
  test('Only the exact owner can use a currently verified StoreKit row', () {
    final now = DateTime.utc(2026);
    const local = <Object?, Object?>{
      'productId': PremiumServiceNotifier.kLifetimeId,
      'originalId': '777', 'transactionId': '779',
      'verified': true, 'storeEnvironment': 'Sandbox'
    };
    const remote = <String, dynamic>{
      'uid': 'a', 'is_premium': true, 'verified': true, 'status': 'active',
      'product_id': PremiumServiceNotifier.kLifetimeId,
      'original_transaction_id': '777', 'transaction_id': '779',
      'environment': 'Sandbox'
    };
    List<Object?> match(String uid, Map<String, dynamic> delta) =>
        PremiumServiceNotifier.ownedStoreRows([local], {
          'uid': uid, 'environment': 'Sandbox',
          'entitlements': [<String, dynamic>{...remote, ...delta}],
        }, uid, now);
    expect(match('a', {}), hasLength(1));
    expect(match('b', {}), isEmpty);
    expect(match('a', {}), hasLength(1));
    for (final change in <Map<String,Object?>>[
      {'storeEnvironment':null}, {'storeEnvironment':'Production'},
      {'verified':false}, {'revoked':true},
    ]) {
      expect(PremiumServiceNotifier.ownedStoreRows([{...local, ...change}], {
        'uid':'a', 'environment':'Sandbox', 'entitlements':[remote],
      },'a',now),isEmpty);
    }
    for (final delta in <Map<String, dynamic>>[
      {'uid': 'b'}, {'status': 'revoked'}, {'transaction_id': '777'},
      {'is_premium': false}, {'environment': 'Production'},
      {'original_transaction_id': '1'}, {'verified': false},
    ]) {
      expect(match('a', delta), isEmpty);
    }
    expect(() => PremiumServiceNotifier.ownedStoreRows([local], {
      'uid': 'a', 'environment': 'Sandbox', 'entitlements': [remote],
    }, 'b', now), throwsFormatException);
  });

  testWidgets('A, B and guest see one pinned card above newer posts',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.binding.setSurfaceSize(const Size(450, 1500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final viewer in <String?>['a', 'b', null, 'retry']) {
      final api = _Feed(viewer, fail: viewer == 'retry');
      addTearDown(api.close);
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          locale: const Locale('tr'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(body: DuaCommunityPanel(
              key: ValueKey(viewer), uid: viewer, api: api)),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final older = find.text('A pinned prayer');
      expect(older, findsOneWidget);
      if (viewer != 'retry') {
        expect(find.text(appText.pinnedPrayers), findsOneWidget);
        expect(tester.getTopLeft(older).dy,
            lessThan(tester.getTopLeft(find.text('Latest prayer')).dy));
      } else {
        expect(find.text(appText.pinReadRetry), findsOneWidget);
        expect(find.text(appText.pinnedPrayers), findsNothing);
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = null;
  });
}
