import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ilahi_tefekkur/core/services/pricing_and_premium_service.dart';
import 'package:ilahi_tefekkur/core/services/reward_access.dart';
import 'package:ilahi_tefekkur/core/services/quran_rewarded_ad_service.dart';
import 'package:ilahi_tefekkur/core/services/scripture_library.dart';
import 'package:ilahi_tefekkur/core/theme/story_share_sheet.dart';
import 'package:ilahi_tefekkur/features/rewards/huzur_rewards.dart';
import 'package:ilahi_tefekkur/features/rewards/reward_experiences.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';

class _Access extends StateNotifier<PremiumState>
    implements PremiumServiceNotifier {
  _Access({bool paid = false, String? owner = 'a'})
      : super(PremiumState(
            isPremium: paid,
            accountUid: owner,
            activePlanId: paid ? 'annual' : 'free',
            regionalOffer: const RegionalOffer(
                localeCode: 'tr',
                regionLabel: 'TR',
                currencySymbol: 'TL',
                monthlyPrice: '',
                annualPrice: '',
                lifetimePrice: '')));
  @override
  Future<bool> ensurePremiumAccess() async => state.isPremium;
  void switchUser(String owner) => state = state.copyWith(accountUid: owner);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var ads = 0;
  var result = RewardedAdResult.earned;
  late _Access store;
  late AppLocalizations t;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ads = 0;
    result = RewardedAdResult.earned;
  });

  test('Failed feature can retry once, isolated by owner and feature',
      () async {
    Future<bool> earn() async {
      ads++;
      return true;
    }

    final first =
        (await RewardLedger.reserve('a', RewardFeature.studio, earn))!;
    expect(await RewardLedger.reserve('a', RewardFeature.studio, earn), isNull);
    expect(await RewardLedger.earned('b', RewardFeature.studio), isFalse);
    expect(await RewardLedger.earned('a', RewardFeature.hifz), isFalse);
    expect(await RewardLedger.earned('a', RewardFeature.question), isFalse);
    first.release();
    final retry =
        (await RewardLedger.reserve('a', RewardFeature.studio, earn))!;
    first.release();
    final write = retry.complete();
    await expectLater(retry.complete(), throwsStateError);
    await write;
    expect(ads, 1);
    expect(await RewardLedger.earned('a', RewardFeature.studio), isFalse);
    expect(
        await RewardLedger.reserve(
            'a', RewardFeature.studio, () async => false),
        isNull);
  });
  test('Deletion clears pending and saved rewards but preserves other accounts',
      () async {
    final pending = Completer<bool>();
    final opening =
        RewardLedger.reserve('a', RewardFeature.hifz, () => pending.future);
    for (final uid in ['a', 'b']) {
      (await RewardLedger.reserve(uid, RewardFeature.dhikr, () async => true))!
          .release();
    }
    await RewardLedger.clearForAccount('a');
    pending.complete(true);
    expect(await opening, isNull);
    expect(await RewardLedger.earned('a', RewardFeature.hifz), isFalse);
    expect(await RewardLedger.earned('a', RewardFeature.dhikr), isFalse);
    expect(await RewardLedger.earned('b', RewardFeature.dhikr), isTrue);
  });

  Future<void> open(WidgetTester w,
      {String language = 'tr',
      bool paid = false,
      String? owner = 'a',
      double scale = 1}) async {
    store = _Access(paid: paid, owner: owner);
    // The reading catalogs follow the saved app language as well as the
    // Flutter localization delegates.
    final languageState = LanguageNotifier();
    addTearDown(languageState.dispose);
    expect(await languageState.select(language), isTrue);
    t = lookupAppLocalizations(Locale(language));
    await w.pumpWidget(ProviderScope(
        overrides: [
          premiumServiceProvider.overrideWith((_) => store),
          requestVideoProvider
              .overrideWithValue(({required stillEligible}) async {
            ads++;
            return RewardedAdOutcome(
                stillEligible() ? result : RewardedAdResult.unavailable);
          }),
        ],
        child: MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            locale: Locale(language),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: const HuzurRewards()))));
    await w.pumpAndSettle();
  }

  Future<void> tap(WidgetTester w, RewardFeature feature,
      {bool confirm = true}) async {
    final item = find.byKey(ValueKey('open-${feature.name}'));
    await w.scrollUntilVisible(item, 180,
        scrollable: find.byType(Scrollable).first);
    await w.ensureVisible(item);
    await w.pumpAndSettle();
    await w.tap(item);
    await w.pumpAndSettle();
    if (confirm) {
      expect(find.byType(AlertDialog), findsOneWidget);
      await w.tap(find.text(t.watchAd));
      await w.pumpAndSettle();
    }
  }

  for (final code in ['tr', 'en', 'ar']) {
    testWidgets(
        '$code compact RTL and large text, standard preview opens only on consent',
        (w) async {
      w.view.physicalSize = const Size(320, 568);
      w.view.devicePixelRatio = 1;
      addTearDown(w.view.reset);
      await open(w, language: code, scale: 2);
      expect(ads, 0);
      expect(find.text(t.rewardTitle), findsOneWidget);
      final topic = switch (code) {
        'ar' => 'الخلق والأمر الإلهي',
        'en' => 'Creation and the divine command',
        _ => 'Yoktan Yaratılış',
      };
      await w.scrollUntilVisible(find.textContaining(topic), 180,
          scrollable: find.byType(Scrollable).first);
      expect(find.textContaining(topic), findsOneWidget);
      await w.scrollUntilVisible(find.byKey(const ValueKey('open-dhikr')), -180,
          scrollable: find.byType(Scrollable).first);
      await tap(w, RewardFeature.dhikr);
      expect(ads, 1);
      expect(find.byType(DhikrPreview), findsOneWidget);
      expect(await RewardLedger.earned('a', RewardFeature.dhikr), isFalse);
      expect(w.takeException(), isNull);
    });
  }
  testWidgets('Guest has no new advertising gates and can see how to report',
      (w) async {
    await open(w, owner: null);
    expect(find.text(t.rewardGuest), findsOneWidget);
    expect(find.text(t.rewardWatch), findsNothing);
    await w.tap(find.text(t.adInfoAndReport));
    await w.pumpAndSettle();
    expect(find.text(t.reportAd), findsOneWidget);
    expect(find.text(t.adTargeting), findsOneWidget);
    expect(ads, 0);
  });

  testWidgets('Account change during confirmation invalidates the selection',
      (w) async {
    await open(w);
    await tap(w, RewardFeature.dhikr, confirm: false);
    store.switchUser('b');
    store.switchUser('a');
    await w.pump();
    await w.tap(find.text(t.watchAd));
    await w.pumpAndSettle();
    expect(ads, 0);
    expect(find.byType(DhikrPreview), findsNothing);
  });

  for (final denied in [
    RewardedAdResult.dismissed,
    RewardedAdResult.unavailable,
    RewardedAdResult.disabled
  ]) {
    testWidgets('$denied grants nothing and releases the button', (w) async {
      result = denied;
      await open(w);
      await tap(w, RewardFeature.comparison);
      expect(find.byType(ReflectionPreview), findsNothing);
      expect(await RewardLedger.earned('a', RewardFeature.comparison), isFalse);
      result = RewardedAdResult.earned;
      await tap(w, RewardFeature.comparison);
      expect(find.byType(ReflectionPreview), findsOneWidget);
      expect(ads, 2);
      store.switchUser('b');
      await w.pumpAndSettle();
      expect(find.byType(ReflectionPreview), findsNothing);
    });
  }
  testWidgets(
      'A cancelled garden design keeps its one-use credit and no ad repeats',
      (w) async {
    await open(w);
    await tap(w, RewardFeature.studio);
    expect(w.widget<StudioPrint>(find.byType(StudioPrint)).theme,
        StudioTheme.garden);
    await w.tap(find.byType(CloseButton));
    await w.pumpAndSettle();
    expect(await RewardLedger.earned('a', RewardFeature.studio), isTrue);
    await tap(w, RewardFeature.studio, confirm: false);
    expect(find.byType(StudioPrint), findsOneWidget);
    expect(ads, 1);
    // Destroy the whole navigator without a route pop, then reopen it.
    await w.pumpWidget(const SizedBox.shrink());
    await w.pumpAndSettle();
    await open(w);
    await tap(w, RewardFeature.studio, confirm: false);
    expect(find.byType(StudioPrint), findsOneWidget);
    expect(ads, 1);
    await w.tap(find.byType(CloseButton));
    await w.pumpAndSettle();
  });

  testWidgets('Premium opens all four experiences without any ad request',
      (w) async {
    await w.runAsync(ScriptureLibrary.quran);
    await open(w, paid: true);
    for (final (feature, view) in [
      (RewardFeature.hifz, RecallSession),
      (RewardFeature.dhikr, DhikrPreview),
      (RewardFeature.comparison, ReflectionPreview),
      (RewardFeature.studio, StoryShareSheet)
    ]) {
      await tap(w, feature, confirm: false);
      if (feature == RewardFeature.hifz) {
        // The preloaded Quran Future is owned by the actual asset-isolate
        // zone, so advance that zone as well as the widget clock.
        await w.runAsync(() => Future<void>.delayed(Duration.zero));
        await w.pumpAndSettle();
      }
      expect(find.byType(view), findsOneWidget);
      expect(ads, 0);
      if (feature == RewardFeature.hifz) {
        await w.tap(find.text(t.recallHint));
        await w.pump();
        await w.tap(find.text(t.recallReveal));
        await w.pumpAndSettle();
        expect(find.text(t.recallNext), findsOneWidget);
      }
      await w.tap(find.byType(CloseButton));
      await w.pumpAndSettle();
    }
  });
  testWidgets('Report passes no private arguments and offers a copy fallback',
      (w) async {
    const native = MethodChannel('com.ilahi.tefekkur/native_bridge');
    final calls = <MethodCall>[];
    String? copied;
    w.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = call.arguments['text'] as String;
      }
      return null;
    });
    w.binding.defaultBinaryMessenger.setMockMethodCallHandler(native,
        (call) async {
      calls.add(call);
      return false;
    });
    await open(w);
    await w.tap(find.text(t.adInfoAndReport));
    await w.pumpAndSettle();
    await w.tap(find.text(t.reportAd));
    await w.pumpAndSettle();
    expect(calls.single.method, 'reportRewarded');
    expect(calls.single.arguments, isNull);
    expect(copied, 'huzurapp@outlook.com');
    expect(find.text(t.reportCopied), findsOneWidget);
  });

  testWidgets(
      'Garden save failure keeps the credit, successful 3x retry spends it once',
      (w) async {
    await open(w);
    await tap(w, RewardFeature.studio);
    const channel = MethodChannel('com.ilahi.tefekkur/media');
    final images = <Uint8List>[];
    w.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      if (call.method != 'saveImageToGallery') throw StateError(call.method);
      images.add(call.arguments['bytes'] as Uint8List);
      return images.length > 1;
    });
    for (int n = 1; n <= 2; n++) {
      final save = find.byIcon(Icons.download_rounded);
      await w.ensureVisible(save);
      await w.pumpAndSettle();
      await w.tap(save);
      await w.tap(save);
      await w.pump();
      // Flutter's rasterizer completes on a real thread outside fake time.
      for (var tick = 0; tick < 150 && images.length < n; tick++) {
        await w.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)));
        await w.pump(const Duration(milliseconds: 10));
      }
      expect(images.length, n);
      await w.pumpAndSettle();
      final bytes = ByteData.sublistView(images.last);
      expect(bytes.getUint32(16), 1080);
      expect(bytes.getUint32(20), 1920);
      expect(ads, 1);
      expect(await RewardLedger.earned('a', RewardFeature.studio), n == 1);
      expect(find.byType(StudioPrint), n == 1 ? findsOneWidget : findsNothing);
      expect(w.takeException(), isNull);
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
