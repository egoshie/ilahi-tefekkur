import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilahi_tefekkur/core/services/huzur_api_service.dart';
import 'package:ilahi_tefekkur/core/services/quran_rewarded_ad_service.dart';
import 'package:ilahi_tefekkur/features/world/dua_pin_panel.dart';
import 'package:ilahi_tefekkur/features/world/dua_share_actions.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';
import 'package:shared_preferences/shared_preferences.dart';

const placement = 'BP_Rewarded_iOS';

class _Host {
  String uid = 'pilot';
  String phase = 'off';
  bool offline = false;
  String? independentPins;
  int starts = 0, shares = 0, pins = 0, probes = 0, membershipChecks = 0;
  bool quota = false;
  bool explicitPilotDenial = false;
  Object? response;
  Completer<void>? hold;

  Future<http.Response> serve(http.Request request) async {
    http.Response json(Object body, [int code = 200]) =>
        http.Response(jsonEncode(body), code,
            headers: {'content-type': 'application/json'});
    final path = request.url.path;
    if (path == '/v1/dua/pins/readiness') {
      probes++;
      if (offline) throw const FormatException();
      final mode = independentPins ?? phase;
      final snapshot = response ?? {
        'capability': 's2s-v2', 'build': '199.99.99',
        'game_id': '800527360', 'placement': placement,
        'phase': mode, 'verified_pair': mode == 'live',
      };
      await hold?.future;
      return json(snapshot);
    }
    if (path == '/v1/dua/sharing/readiness') {
      probes++;
      if (offline) throw const FormatException();
      final snapshot = response ??
          {
            'platform': 'ios',
            'purpose': 'share-v1',
            'phase': phase,
            'ready': phase != 'off'
          };
      await hold?.future;
      return json(snapshot);
    }
    if (path.startsWith('/v1/dua/sharing/')) {
      if (defaultTargetPlatform==TargetPlatform.iOS) expectSync(request.headers['X-Huzur-Share-Policy'], 'ios207');
      membershipChecks++;
      if (phase == 'off' || (phase == 'pilot' && uid != 'pilot')) {
        if (explicitPilotDenial) return json({'detail':'share_pilot_required'},403);
        return json({'detail': 'share_unavailable'}, 503);
      }
      if (quota) return json({'detail': 'hourly_limit'}, 429);
      if (path.endsWith('/ad')) {
        shares++;
        return json({
          'purpose': 'share-v1',
          'state': 'reserved',
          'policy': 'ios207',
          'placement': placement,
          'sid': 'a' * 48
        });
      }
      return json({'purpose': 'share-v1', 'policy':'ios207', 'state': 'available'});
    }
    throw StateError('unexpected request');
  }
}

class _Api extends HuzurApiService {
  final _Host host;
  _Api(this.host)
      : super(
            client: MockClient(host.serve), baseUrl: 'https://fixture.invalid');
  @override
  Future<Map<String, String>> postingHeaders(String uid) async {
    if (uid != host.uid) throw StateError('changed account');
    return {};
  }

  Map<String, dynamic> pin() => {
        'post_id': 'p',
        'id': 'c' * 48,
        'ads': 0,
        'remaining': 2,
        'waiting': false,
        'slots': 4,
        'server_ms': 1000,
        'expires_at': 80000000,
        'resets_at': 80000000
      };
  @override
  Future<Map<String, dynamic>> beginDuaPin(String postId, String uid) async {
    host.starts++;
    return pin();
  }

  @override
  Future<Map<String, dynamic>> duaPinStatus(String intent, String uid) async =>
      pin();
  @override
  Future<Map<String, dynamic>> issueDuaPinAd(
      String intent, String uid, int step) async {
    host.pins++;
    return {
      'id': intent,
      'step': step,
      'placement': placement,
      'sid': 'b' * 48
    };
  }
}

void main() {
  const bridge = MethodChannel('com.ilahi.tefekkur/native_bridge');
  const unity = MethodChannel('com.rebeloid.unity_ads');
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);
  late _Host host;
  late _Api api;
  late List<MethodCall> shown;
  late int loads;
  void Function()? whenLoaded;

  setUp(() {
    host = _Host();
    api = _Api(host);
    shown = [];
    loads = 0;
    whenLoaded = null;
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(unity, (call) async => true);
    messenger.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'loadRewarded') {
        loads++;
        whenLoaded?.call();
        return 'loaded';
      }
      if (call.method.startsWith('showRewarded')) {
        shown.add(call);
        return 'earned';
      }
      return true;
    });
  });
  tearDown(() {
    api.close();
    messenger.setMockMethodCallHandler(bridge, null);
    messenger.setMockMethodCallHandler(unity, null);
  });
  Future<void> open(WidgetTester t, bool pin) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final uid = host.uid;
    await t.pumpWidget(ProviderScope(
        overrides: [pinSessionProvider.overrideWithValue(() => host.uid)],
        child: MaterialApp(
            locale: const Locale('tr'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
                body: pin
                    ? DuaPinPanel(api: api, uid: uid, postId: 'p')
                    : DuaShareActions(
                        uid: uid,
                        api: api,
                        current: () => uid == host.uid,
                        draft: () => 'Sağlık diliyorum',
                        confirm: (_) async => fail('no auto publish'),
                        cancel: () {},
                        sending: false)))));
    await t.pumpAndSettle();
  }

  testWidgets('206 explicit pilot restriction explains access without loading an ad', (t) async {
    host..phase='pilot'..uid='new'..explicitPilotDenial=true;
    await open(t,false);
    await t.pumpAndSettle();
    expect(find.text(appText.iosPilotOnly),findsOneWidget);
    expect(host.shares+loads,0);
  });

  Future<void> resume(WidgetTester t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
  }

  for (final pin in [false, true]) {
    final kind = pin ? 'pin' : 'share';
    Finder stopped() => find.text(pin ? appText.duaAdsCheckFailed : appText.duaAdsPaused);
    Finder watch() => pin
        ? find.byIcon(Icons.play_circle_outline)
        : find.text(appText.shareOne);
    testWidgets(
        '$kind: off → unauthorised pilot → live, independent ordinary ads',
        (t) async {
      host.uid = 'other';
      await open(t, pin);
      expect(stopped(), findsOneWidget);
      expect(host.membershipChecks, 0);
      expect(host.starts + host.shares + host.pins + loads, 0);
      expect(watch(), findsNothing);
      host.phase = 'pilot';
      await resume(t);
      expect(stopped(), findsOneWidget);
      expect(watch(), findsNothing);
      expect(host.starts + host.pins + host.shares + loads, 0);
      final checks = host.membershipChecks;
      host.phase = 'live';
      await resume(t);
      expect(watch(), findsOneWidget);
      if (pin) expect(host.membershipChecks, checks);
      host.offline = true;
      await t.tap(watch());
      await t.pumpAndSettle();
      expect(find.text(appText.duaAdsCheckFailed), findsOneWidget);
      expect(host.pins + host.shares + loads, 0);
      final probes = host.probes;
      expect(
          (await QuranRewardedAdService.showReward(stillEligible: () => true))
              .result,
          RewardedAdResult.earned);
      expect(host.probes, probes);
      expect(shown.single.method, 'showRewarded');
      expect(shown.single.arguments, placement);
    }, variant: ios);
    testWidgets(
        '$kind: eligible session gets a single SID, normal ad has none',
        (t) async {
      host.phase = 'pilot';
      if (pin) host.independentPins = 'live';
      host.quota = pin;
      await open(t, pin);
      expect(host.membershipChecks, pin ? equals(0) : greaterThan(0));
      await t.tap(watch());
      await t.pumpAndSettle();
      expect(host.pins, pin ? 1 : 0);
      expect(host.shares, pin ? 0 : 1);
      expect(shown.single.method, 'showRewardedPin');
      expect(shown.single.arguments,
          {'placement': placement, 'token': (pin ? 'b' : 'a') * 48});
      host.independentPins = null;
      host.phase = 'off';
      await resume(t);
      expect(stopped(), findsOneWidget);
      final before = host.probes;
      await QuranRewardedAdService.showReward(stillEligible: () => true);
      expect(host.probes, before);
      expect(shown.last.method, 'showRewarded');
      expect(shown.last.arguments, placement);
    }, variant: ios);
    for (final change in ['phase', 'account']) {
      testWidgets('$kind: recheck $change between load and ticket', (t) async {
        host.phase = pin ? 'live' : 'pilot';
        await open(t, pin);
        whenLoaded = () {
          if (change == 'phase') {
            host.phase = 'off';
          } else {
            host.uid = 'next';
          }
        };
        await t.tap(watch());
        await t.pumpAndSettle();
        expect(loads, 1);
        expect(host.shares + host.pins, 0);
        expect(shown, isEmpty);
      }, variant: ios);
    }
  }
  for (final phase in ['off','pilot','live']) {
    testWidgets('205 live pins independent of sharing in $phase', (t) async {
      host.uid = 'other';
      host.phase = phase;
      host.independentPins = 'live';
      await open(t,true);
      await t.tap(find.byIcon(Icons.play_circle_outline));
      await t.pumpAndSettle();
      expect(host.pins,1);
      expect(host.membershipChecks + host.shares,0);
      expect(shown.single.method,'showRewardedPin');
    }, variant: ios);
  }
  testWidgets(
      'iOS: malformed, stale and mismatched phase never permits a reservation',
      (t) async {
    for (final bad in [
      {},
      {
        'purpose': 'share-v1',
        'phase': 'live',
        'platform': 'ios',
        'ready': 'true'
      },
      {'purpose': 'share-v1', 'phase': 'off', 'platform': 'ios', 'ready': true},
      {
        'purpose': 'share-v1',
        'phase': 'live',
        'platform': 'ios',
        'ready': false
      },
      {'purpose': 'pin', 'phase': 'live', 'platform': 'ios', 'ready': true},
      {
        'purpose': 'share-v1',
        'phase': 'live',
        'platform': 'other',
        'ready': true
      },
    ]) {
      host.response = bad;
      await expectLater(api.requireDuaAds('pilot', pin: false),
          throwsA(DuaAdsBlocked.unavailable));
      await expectLater(api.requireDuaAds('pilot', pin: true),
          throwsA(DuaAdsBlocked.unavailable));
    }
    host.response = null;
    host.phase = 'live';
    await open(t, true);
    host.hold = Completer<void>();
    await t.tap(find.byIcon(Icons.play_circle_outline));
    await t.pump();
    host.phase = 'off';
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    host.hold!.complete();
    await t.pumpAndSettle();
    expect(host.pins + loads, 0);
    expect(find.text(appText.duaAdsCheckFailed), findsOneWidget);
  }, variant: ios);
}
