import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilahi_tefekkur/core/services/dhikr_sync_service.dart';
import 'package:ilahi_tefekkur/core/services/huzur_api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Deletion clears only the matching account sync queue', () async {
    final a = DhikrSyncService.queueKey('a');
    final b = DhikrSyncService.queueKey('b');
    expect(a, isNot(b));
    SharedPreferences.setMockInitialValues({a: 'queue A', b: 'queue B'});
    await DhikrSyncService.clearForAccount('a');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(a), isNull);
    expect(prefs.getString(b), 'queue B');
  });
  test('World responses stay UTF-8 without a Content-Type header', () async {
    final api = HuzurApiService(
        baseUrl: 'https://api.example.org',
        client: MockClient((request) async =>
            http.Response.bytes(utf8.encode('{"name":"Türkiye • مكة"}'), 200)));
    addTearDown(api.close);
    expect((await api.getCountries())['name'], 'Türkiye • مكة');
  });
}
