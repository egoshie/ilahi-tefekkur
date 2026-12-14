import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:ilahi_tefekkur/core/services/huzur_api_service.dart';
import 'package:ilahi_tefekkur/core/services/pricing_and_premium_service.dart';

typedef Row = Map<String, Object?>;

void main() {
  const owner = 'signed-in-owner';
  const lifeId = PremiumServiceNotifier.kLifetimeId;
  const monthId = PremiumServiceNotifier.kMonthlyId;
  const annualId = PremiumServiceNotifier.kAnnualId;
  final now = DateTime.now().toUtc();
  final future = now.add(const Duration(days: 2));
  final past = now.subtract(const Duration(days: 1));
  Row apple(String product, String id) => {
        'productId': product,
        'originalId': id,
        'transactionId': '9$id',
        'storeEnvironment': 'Sandbox',
        'hasAppAccountToken': product != lifeId,
        'purchasedAt': past.millisecondsSinceEpoch,
        if (product != lifeId) 'expiresAt': future.millisecondsSinceEpoch,
        'signedTransaction': 'header.$id.${'x' * 100}',
      };
  final life = apple(lifeId, '700');
  final month = apple(monthId, '701');
  final annual = apple(annualId, '702');
  Map<String, dynamic> accepted(Row row) => {
        'uid': owner,
        'verified': true,
        'is_premium': true,
        'status': 'active',
        'product_id': row['productId'],
        'original_transaction_id': row['originalId'],
        'environment': 'Sandbox',
        'expires_at': row == life ? null : future.toIso8601String(),
      };
  http.Response reject(int status, String code) =>
      http.Response(jsonEncode({'detail': code}), status);
  http.Response reply(Map<String, dynamic> result) =>
      http.Response(jsonEncode(result), 200);
  final conflict = reject(409, 'purchase_already_bound');
  final calls = <String>[];
  var posts = 0;
  String? session;
  setUp(() {
    posts = 0;
    calls.clear();
    session = owner;
  });
  Future<Map<String, dynamic>> submit(
          List<Row> rows, http.Response Function(Row) remote,
          {Object? postError}) =>
      HuzurApiService.publishWithCommunityProof(
        rows: rows,
        expectedUid: owner,
        currentUid: () => session,
        verify: (proof) async {
          final row = rows.firstWhere((r) => r['signedTransaction'] == proof);
          calls.add(row['originalId'] as String);
          return HuzurApiService.decodePremiumVerification(remote(row));
        },
        publish: () async {
          posts++;
          if (postError != null) throw postError;
          return {'created': true};
        },
      );
  final denied = throwsA(isA<HuzurApiException>());

  test(
      'Lifetime 409 falls back to the same user’s verified Sandbox monthly transaction',
      () async {
    final rows = [month, life];
    expect(PremiumServiceNotifier.activeRow(rows, now), same(life));
    final result = await submit(
        rows, (row) => row == life ? conflict : reply(accepted(month)));
    expect(result['created'], true);
    expect(calls, ['700', '701']);
    expect(posts, 1);
    expect(PremiumServiceNotifier.activeRow(rows, now), same(life));
  });

  test(
      'Multiple active plans stop at the first match, without duplicate submissions',
      () async {
    await submit([annual, month, life, life], (row) => reply(accepted(row)));
    expect(calls, ['700']);
    expect(posts, 1);
  });

  test(
      'Try each distinct verified transaction once and never transfer another account’s purchase',
      () async {
    await expectLater(
        submit([life, life, month, annual, month], (_) => conflict),
        throwsA(isA<HuzurApiException>()
            .having((e) => e.apiCode, 'code', 'purchase_already_bound')));
    expect(calls, ['700', '701', '702']);
    expect(posts, 0);
  });

  test(
      '30.0 token mismatch and unowned legacy receipt cannot block a separately verified plan',
      () async {
    for (final message in [
      'Apple purchase account token does not match this Huzur account.',
      'purchase_account_mismatch',
      'legacy_claim_requires_review'
    ]) {
      await submit([life, month],
          (row) => row == life ? reject(403, message) : reply(accepted(month)));
    }
    expect(calls, ['700', '701', '700', '701', '700', '701']);
    expect(posts, 3);
  });

  test(
      'Never mix signed environments, use Xcode, or accept a different server scope',
      () async {
    await expectLater(
        submit([
          life,
          {...month, 'storeEnvironment': 'Production'}
        ], (r) => reply(accepted(r))),
        denied);
    await expectLater(
        submit([
          {...life, 'storeEnvironment': 'Xcode'}
        ], (r) => reply(accepted(r))),
        denied);
    expect(calls, isEmpty);
    await expectLater(
        submit([life, month],
            (r) => reply({...accepted(r), 'environment': 'Production'})),
        denied);
    expect(calls, ['700']);
    expect(posts, 0);
  });

  test(
      'Server must attest the same UID, product, original ID and scope even with an account token',
      () async {
    for (final patch in <Row>[
      {'uid': null},
      {'uid': 'other'},
      {'firebase_uid': 'other'},
      {'environment': null},
      {'original_transaction_id': null},
      {'original_transaction_id': '999'},
      {'product_id': annualId},
      {'verified': false},
      {'revoked': true},
      {'status': 'expired'},
      {'expires_at': past.toIso8601String()},
    ]) {
      await expectLater(
          submit([month], (r) => reply({...accepted(r), ...patch})), denied);
    }
    expect(posts, 0);
  });

  test('iOS 15 proof without native environment still requires a server scope',
      () async {
    final old = {...month}..remove('storeEnvironment');
    await expectLater(
        submit([old], (_) => reply({...accepted(month), 'environment': null})),
        denied);
    await submit([old], (_) => reply(accepted(month)));
    expect(posts, 1);
  });

  test(
      'Expired, revoked, upgraded, unverified or malformed purchases are never sent',
      () async {
    await expectLater(
        submit([
          {...month, 'expiresAt': past.millisecondsSinceEpoch},
          {...life, 'revocationDate': past.millisecondsSinceEpoch},
          {...annual, 'isUpgraded': true},
          {...life, 'verified': false},
          {...month, 'signedTransaction': 'bad'},
          {...life, 'originalId': ''},
        ], (r) => reply(accepted(r))),
        denied);
    expect(calls, isEmpty);
    expect(posts, 0);
  });

  test(
      'Apple-side inactive transaction does not authorize via active_entitlements',
      () async {
    http.Response stale(Row r) => reply({
          ...accepted(r),
          'is_premium': false,
          'status': 'inactive',
          'active_entitlements': [accepted(month)]
        });
    await expectLater(submit([life], stale), denied);
    expect(posts, 0);
    await submit(
        [life, month], (r) => r == life ? stale(r) : reply(accepted(r)));
    expect(calls, ['700', '700', '701']);
    expect(posts, 1);
  });

  test(
      'Abort the entire attempt for auth, signature, environment, unknown conflict or network errors',
      () async {
    for (final error in [
      reject(401, 'unauthenticated'),
      reject(403, 'apple_environment_mismatch'),
      reject(403, 'app_check_failed'),
      reject(400, 'invalid_signature'),
      reject(409, 'unknown_conflict'),
      reject(429, 'rate_limited'),
      reject(503, 'unavailable')
    ]) {
      calls.clear();
      await expectLater(submit([life, month], (_) => error), denied);
      expect(calls, ['700']);
    }
    calls.clear();
    await expectLater(
        submit([life, month], (_) => throw TimeoutException('offline')),
        throwsA(isA<TimeoutException>()));
    expect(calls, ['700']);
    expect(posts, 0);
  });

  test(
      'Account change during denial or success prevents fallback and publishing',
      () async {
    for (final response in [conflict, reply(accepted(life))]) {
      session = owner;
      calls.clear();
      await expectLater(
          submit([life, month], (_) {
            session = 'new-account';
            return response;
          }),
          throwsA(isA<HuzurApiException>()
              .having((e) => e.statusCode, 'status', 401)));
      expect(calls, ['700']);
      expect(posts, 0);
    }
  });

  test('A post failure is never retried with another receipt', () async {
    await expectLater(
        submit([life, month], (r) => reply(accepted(r)),
            postError: const HuzurApiException('post',
                statusCode: 409, apiCode: 'purchase_already_bound')),
        denied);
    expect(calls, ['700']);
    expect(posts, 1);
  });
}
