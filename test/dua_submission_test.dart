import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/dua_submission.dart';
import 'package:ilahi_tefekkur/core/services/huzur_api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Api extends HuzurApiService {
  String? preview;
  bool refuse = false;
  final operations = <String?>[];
  bool fail = true, legacy = false, found = false;
  static const ack = {
    'created': true,
    'post': {'id': 'd1331fc1-1c44-474c-9f07-c119be1ee034'}
  };
  @override
  Future<Map<String, dynamic>> createDuaPost(
      {required String body,
      required String countryCode,
      required String expectedUid,
      String? creditId, String? authorPreview,
      String? operationId}) async {
    preview = authorPreview;
    operations.add(operationId);
    if (refuse) throw const HuzurApiException('invalid', statusCode: 422);
    return fail ? {'created': true} : ack;
  }

  @override
  Future<Map<String, dynamic>> submissionStatus(
      String owner, String operation) async {
    expect(operation, operations.first);
    if (legacy) throw const HuzurApiException('unsupported', statusCode: 404);
    return found ? ack : {'created': false, 'idempotency': 'v1'};
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final consent in [false, true]) {
    test('Uncertain receipt preserves original author choice $consent',
        () async {
      final api = Api();
      addTearDown(api.close);
      final intent = DuaSubmission('owner');
      final token = consent ? 'a' * 64 : null;
      await expectLater(
          intent.send(api, 'Test draft', 'TR',
              current: () => true, authorPreview: token),
          throwsA(isA<HuzurApiException>()));
      expect(await DuaSubmission('other').read(), isNull);
      api.fail = false;
      await intent.send(api, 'Test draft', 'TR',
          current: () => true, authorPreview: 'b' * 64);
      expect(api.preview, token);
      expect(api.operations.toSet(), hasLength(1));
    });
  }
  test(
      'A definite refusal keeps an editable draft without reusing the receipt key',
      () async {
    final api = Api()..refuse = true;
    addTearDown(api.close);
    final draft = DuaSubmission('A');
    await expectLater(draft.send(api, 'first draft', 'TR', current: () => true),
        throwsA(isA<HuzurApiException>()));
    expect((await DuaSubmission('A').read())?['rejected'], isTrue);
    expect((await draft.read())?['body'], 'first draft');
    api
      ..refuse = false
      ..fail = false;
    await draft.send(api, 'edited version', 'TR', current: () => true);
    expect(api.operations.toSet(), hasLength(2));
    expect(await draft.read(), isNull);
  });
  for (final mode in ['legacy', 'found', 'retry']) {
    test('Incomplete POST survives restart / $mode', () async {
      final api = Api()
        ..legacy = mode == 'legacy'
        ..found = mode == 'found';
      addTearDown(api.close);
      Future<void> send() =>
          DuaSubmission('A').send(api, 'draft', 'TR', current: () => true);
      await expectLater(send(), throwsA(DuaSubmission.uncertain));
      expect(await DuaSubmission('B').read(), isNull);
      api.fail = false;
      if (api.legacy) {
        await expectLater(send(), throwsA(DuaSubmission.uncertain));
        expect(api.operations.length, 1);
        expect((await DuaSubmission('A').read())?['body'], 'draft');
      } else {
        await send();
        expect(api.operations.length, api.found ? 1 : 2);
        expect(api.operations.first, api.operations.last);
        expect(await DuaSubmission('A').read(), isNull);
        await send();
        expect(api.operations.first, isNot(api.operations.last));
      }
    });
  }
  test('No parallel publishing or cross-account retry', () async {
    final api = Api()..fail = false;
    addTearDown(api.close);
    final a = DuaSubmission('A');
    final result = a.send(api, 'draft', 'TR', current: () => true);
    await expectLater(a.send(api, 'draft', 'TR', current: () => true),
        throwsA(isA<HuzurApiException>()));
    await result;
    await expectLater(a.send(api, 'draft', 'TR', current: () => false),
        throwsA(isA<HuzurApiException>()));
    expect(api.operations.length, 1);
  });
}
