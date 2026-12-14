import 'package:ilahi_tefekkur/features/ai_huzur/assistant_service.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase_storekit/store_kit_2_wrappers.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ilahi_tefekkur/core/models/v42_models.dart';
import 'package:ilahi_tefekkur/core/services/pricing_and_premium_service.dart';
import 'package:ilahi_tefekkur/core/services/quran_background_audio_service.dart';
import 'package:ilahi_tefekkur/features/profile/developer_story.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/ai_privacy_consent.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/chat_memory.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/ai_huzur_screen.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';

class _History extends ChatMemory {
  _History() : super(null);
  bool cleared = false;
  @override
  Future<List<ChatThread>> read() async => [
        ChatThread.start(const ChatTurn('First question', 'First answer')),
        ChatThread('2', DateTime(2025),
            [const ChatTurn('Older question', 'Older answer')])
      ];
  @override
  Future<void> clear() async {
    cleared = true;
  }
}

class _Player extends Fake implements AudioPlayer {
  final events = StreamController<PlayerState>.broadcast();
  final positions = StreamController<Duration>.broadcast(sync: true);
  final urls = <String>[];
  Completer<void>? playbackEnd;
  @override
  ProcessingState get processingState => ProcessingState.ready;
  @override
  Stream<PlayerState> get playerStateStream => events.stream;
  @override
  Stream<Duration> get positionStream => positions.stream;
  @override
  Stream<Duration?> get durationStream => const Stream.empty();
  @override
  bool playing = false;
  @override
  bool get hasNext => false;
  @override
  Future<Duration?> setUrl(String url,
      {Map<String, String>? headers,
      Duration? initialPosition,
      bool preload = true,
      dynamic tag}) async {
    urls.add(url);
    return const Duration(seconds: 3);
  }

  @override
  Future<void> setSpeed(double speed) async {}
  @override
  Future<void> play() async {
    playing = true;
    await playbackEnd?.future;
  }

  @override
  Future<void> stop() async {
    playing = false;
  }

  @override
  Future<void> pause() async {
    playing = false;
  }

  @override
  Future<void> dispose() async {
    await events.close();
    await positions.close();
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    if (position != null) positions.add(position);
  }

  Future<void> end() async {
    positions.add(const Duration(seconds: 3));
    events.add(PlayerState(true, ProcessingState.completed));
    await Future<void>.delayed(Duration.zero);
  }
}

class _SignedSession extends AssistantService {
  @override
  bool current(String? uid) => uid == 'owner';
}

Widget _shell(String code, Widget child, _History history) => ProviderScope(
        overrides: [
          assistantProvider.overrideWithValue(_SignedSession()),
          chatMemoryProvider.overrideWith((_, uid) => history)
        ],
        child: MaterialApp(
            theme: ThemeData.dark(),
            locale: Locale(code),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: MediaQuery(
                data: const MediaQueryData(
                    size: Size(320, 568), textScaler: TextScaler.linear(1.4)),
                child: child)));
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
      'Premium starts false even with legacy flags, and sign-out clears the grant',
      () async {
    SharedPreferences.setMockInitialValues(
        {'v50_verified_premium': true, 'v50_active_plan_id': 'annual'});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final initial = container.read(premiumServiceProvider);
    expect(initial.isPremium, isFalse);
    expect(initial.activePlanId, 'free');
    expect(initial.accountUid, isNull);
    expect(initial.copyWith(isPremium: true).isPremium, isFalse);
    final active = initial.copyWith(accountUid: 'A', isPremium: true);
    expect(active.copyWith(clearAccount: true).isPremium, isFalse);
    expect(active.copyWith(accountUid: 'B').isPremium, isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(premiumServiceProvider).isPremium, isFalse);
  });

  test('Only verified active products bound to the account can open Premium',
      () {
    final now = DateTime.utc(2026, 12, 13);
    final end = now.add(const Duration(seconds: 42));
    final record = <String, dynamic>{
      'is_premium': true,
      'verified': true,
      'uid': 'A',
      'product_id': PremiumServiceNotifier.kAnnualId,
      'expires_at': end.toIso8601String()
    };
    const check = PremiumServiceNotifier.entitlement;
    expect(check(record, uid: 'A', now: now)?.until, end);
    expect(check(record, uid: 'B', now: now), isNull);
    expect(check(record, uid: 'A', now: end), isNull);
    expect(check({'is_premium': true}, uid: 'A', now: now), isNull);
    for (final invalid in [
      {'verified': false},
      {'is_premium': false},
      {'expires_at': null},
      {'expires_at': 'broken'},
      {'product_id': 'other'},
      {'product_id': null},
      {'is_active': false},
      {'revoked_at': 1},
      {'status': 'expired'},
      {'preview_only': true},
      {'revoked': true},
      {'uid': 'B'}
    ]) {
      expect(check({...record, ...invalid}, uid: 'A', now: now), isNull,
          reason: invalid.toString());
    }
    final lifetime = {
      ...record,
      'product_id': PremiumServiceNotifier.kLifetimeId,
      'expires_at': null
    };
    expect(check(lifetime, uid: 'A', now: now), isNotNull);
    SK2Transaction receipt(String product, DateTime date) => SK2Transaction(
        id: '1',
        originalId: '1',
        productId: product,
        purchaseDate: '1',
        receiptData: 'signed',
        expirationDate: '${date.millisecondsSinceEpoch}',
        appAccountToken: null);
    final withoutExpiry = {...record}..remove('expires_at');
    expect(
        check(withoutExpiry,
            uid: 'A',
            now: now,
            transaction: receipt(PremiumServiceNotifier.kAnnualId, end)),
        isNotNull);
    expect(
        check(record,
            uid: 'A',
            now: now,
            transaction: receipt(PremiumServiceNotifier.kMonthlyId, end)),
        isNull);
    expect(
        check(record,
            uid: 'A',
            now: now,
            transaction: receipt(PremiumServiceNotifier.kAnnualId, now)),
        isNull);
  });

  group('Listening gate', () {
    late _Player player;
    late QuranBackgroundAudioNotifier audio;
    String? uid;
    bool premium = false;
    final tracks = List.generate(
        2,
        (i) => LiveAyahItem(
            globalNumber: i + 1,
            numberInSurah: i + 1,
            surahNumber: 1,
            surahName: 'Fatiha',
            arabicText: '',
            turkishText: '',
            audioUrl: 'test-$i'));
    const channel = MethodChannel('com.ilahi.tefekkur/media');
    setUp(() {
      uid = null;
      premium = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => true);
      player = _Player();
      audio = QuranBackgroundAudioNotifier(
          player: player,
          currentUid: () => uid,
          isPremium: () async => premium);
    });
    tearDown(() {
      audio.dispose();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });
    test(
        'No guest allowance. Only an earned reward opens one session. No automatic replay',
        () async {
      expect(await audio.startSurahPlaylist(tracks), isFalse);
      expect(
          await audio.startSurahPlaylist(tracks,
              requestReward: () async => false),
          isFalse);
      expect(player.urls, isEmpty);
      expect(
          await audio.startSurahPlaylist(tracks,
              requestReward: () async => true),
          isTrue);
      audio.cycleRepeatMode();
      expect(audio.state.repeatMode, QuranRepeatMode.surah);
      await player.end();
      await player.end();
      expect(player.urls, [
        'https://cdn.islamic.network/quran/audio-surah/128/ar.alafasy/1.mp3'
      ]);
      expect(audio.state.hasActiveSession, isFalse);
      expect(await audio.startSurahPlaylist(tracks), isFalse);
    });
    test('An explicit verse still uses the original per-ayah recordings',
        () async {
      expect(
          await audio.startSurahPlaylist(tracks,
              startIndex: 0, requestReward: () async => true),
          isTrue);
      await audio.skipToNext();
      expect(player.urls, ['test-0', 'test-1']);
      expect(await audio.startSurahPlaylist(tracks), isFalse);
    });
    test('A remote resume acknowledges playback before the track ends',
        () async {
      expect(
          await audio.startSurahPlaylist(tracks,
              requestReward: () async => true),
          isTrue);
      await audio.pause();
      player.playbackEnd = Completer<void>();
      try {
        await audio.resume().timeout(const Duration(seconds: 1));
        expect(player.playing, isTrue);
        expect(audio.state.isPlaying, isTrue);
      } finally {
        player.playbackEnd!.complete();
      }
    });
    test(
        'Only complete free plays count. A and B have separate budgets, Premium never requests a reward',
        () async {
      final prefs = await SharedPreferences.getInstance();
      audio.switchAccount(uid = 'A');
      await audio.startSurahPlaylist(tracks, startIndex: 1);
      await player.end();
      await audio.startSurahPlaylist(tracks);
      await audio.skipToNext();
      await player.end();
      expect(
          prefs.getInt(QuranBackgroundAudioNotifier.counterKey('A')), isNull);
      for (var n = 1; n <= 3; n++) {
        expect(await audio.startSurahPlaylist(tracks), isTrue);
        await player.end();
        await player.end();
        expect(prefs.getInt(QuranBackgroundAudioNotifier.counterKey('A')), n);
      }
      expect(await audio.startSurahPlaylist(tracks), isFalse);
      audio.switchAccount(uid = 'B');
      expect(await audio.startSurahPlaylist(tracks), isTrue);
      await audio.stop();
      audio.switchAccount(uid = 'A');
      expect(await audio.startSurahPlaylist(tracks), isFalse);
      premium = true;
      var calls = 0;
      expect(
          await audio.startSurahPlaylist(tracks, requestReward: () async {
            calls++;
            return false;
          }),
          isTrue);
      expect(calls, 0);
    });
    test('An ad earned after sign-in cannot unlock an earlier guest request',
        () async {
      final started =
          await audio.startSurahPlaylist(tracks, requestReward: () async {
        audio.switchAccount(uid = 'A');
        return true;
      });
      expect(started, isFalse);
      expect(player.urls, isEmpty);
    });
  });
  test(
      'Guest questions need one reward each, fail without a reward, block at three and refund empty replies',
      () async {
    var ads = 0;
    Future<bool> earned() async {
      ads++;
      return true;
    }

    expect(await GuestQuestions.reserve(() async => false), isFalse);
    expect(await GuestQuestions.used(), 0);
    expect(await GuestQuestions.reserve(earned), isTrue);
    await GuestQuestions.release();
    expect(await GuestQuestions.used(), 0);
    for (int n = 1; n <= 3; n++) {
      expect(await GuestQuestions.reserve(earned), isTrue);
      expect(await GuestQuestions.used(), n - 1);
      expect((await GuestQuestions.read()).earned, isTrue);
      await GuestQuestions.complete();
      expect(await GuestQuestions.used(), n);
    }
    expect(await GuestQuestions.reserve(earned), isFalse);
    expect(ads, 3);
  });
  test('A second tap cannot start a second reward for the same question',
      () async {
    final reward = Completer<bool>();
    final first = GuestQuestions.reserve(() => reward.future);
    expect(await GuestQuestions.reserve(() async => true), isFalse);
    reward.complete(true);
    expect(await first, isTrue);
    expect(await GuestQuestions.reserve(() async => true), isFalse);
    expect(await GuestQuestions.used(), 0);
    await GuestQuestions.complete();
    await GuestQuestions.complete();
    expect(await GuestQuestions.used(), 1);
  });
  test(
      'History survives restart, selects old introductions and isolates guest, A and B. Erasing does not reset quota',
      () async {
    final root = await Directory.systemTemp.createTemp('huzur184');
    addTearDown(() => root.delete(recursive: true));
    ChatMemory open(String? uid) => ChatMemory(uid, root: root);
    final intro =
        ChatThread.start(const ChatTurn('Benim adım Elif', 'Merhaba'));
    final thread = ChatThread('10', DateTime.now(),
        List.generate(120, (i) => ChatTurn('question $i', 'answer $i')));
    await open(null).save(intro);
    await open(null).save(thread);
    await open('A').save(ChatThread.start(const ChatTurn('private A', 'ok')));
    expect(await open('B').read(), isEmpty);
    final threads = await open(null).read();
    expect(threads, hasLength(2));
    final context = ChatMemory.contextFor(threads, '10', 'Adım neydi?');
    expect(context, contains('Elif'));
    expect(context, contains('question 119'));
    expect(context, isNot(contains('private A')));
    await GuestQuestions.reserve(() async => true);
    await GuestQuestions.complete();
    await open(null).clear();
    expect(await open(null).read(), isEmpty);
    expect(await open('A').read(), hasLength(1));
    expect(await GuestQuestions.used(), 1);
  });
  test('Updated consent is scoped and not inherited from older statements',
      () async {
    SharedPreferences.setMockInitialValues(
        {'huzur_ai_gemini_consent_v1_A': true});
    expect(await AiPrivacyConsent.hasConsent('A'), isFalse);
    await AiPrivacyConsent.setConsent('A', true);
    expect(await AiPrivacyConsent.hasConsent(AiPrivacyConsent.guest), isFalse);
    await AiPrivacyConsent.clearForAccount('A');
    expect(await AiPrivacyConsent.hasConsent('A'), isFalse);
  });
  testWidgets('Chat composer stays visible in landscape with software keyboard',
      (w) async {
    w.view.devicePixelRatio = 1;
    w.view.physicalSize = const Size(667, 320);
    addTearDown(w.view.resetDevicePixelRatio);
    addTearDown(w.view.resetPhysicalSize);
    await w.pumpWidget(ProviderScope(
        overrides: [
          assistantProvider.overrideWithValue(_SignedSession()),
          chatMemoryProvider.overrideWith((_, uid) => _History())
        ],
        child: const MaterialApp(
            locale: Locale('ar'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: MediaQuery(
                data: MediaQueryData(
                    size: Size(667, 320),
                    viewInsets: EdgeInsets.only(bottom: 180)),
                child: AiHuzurScreen(uid: 'owner')))));
    await w.pumpAndSettle();
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
    expect(w.takeException(), isNull);
  });
  for (final code in ['tr', 'en', 'ar']) {
    final t = lookupAppLocalizations(Locale(code));
    testWidgets(
        '$code signed-in drawer opens saved chat, starts new chat and requires confirmation before erasure',
        (w) async {
      w.view.devicePixelRatio = 1;
      w.view.physicalSize = const Size(320, 568);
      addTearDown(w.view.resetPhysicalSize);
      addTearDown(w.view.resetDevicePixelRatio);
      final memory = _History();
      await w
          .pumpWidget(_shell(code, const AiHuzurScreen(uid: 'owner'), memory));
      await w.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      Future<void> choose(String label) async {
        await w.tap(find.byIcon(Icons.menu));
        await w.pumpAndSettle();
        final tile = find.descendant(
            of: find.byType(Drawer), matching: find.text(label));
        await w.scrollUntilVisible(tile, 180,
            scrollable: find
                .descendant(
                    of: find.byType(Drawer), matching: find.byType(Scrollable))
                .first);
        await w.ensureVisible(tile);
        await w.pumpAndSettle();
        await w.tap(tile);
        await w.pumpAndSettle();
      }

      await choose('Older question');
      expect(find.text('Older answer'), findsOneWidget);
      await choose(t.newChat);
      expect(find.text(t.welcomeToHuzur), findsOneWidget);
      await choose(t.eraseMemory);
      await w.tap(find.text(t.cancel));
      await w.pumpAndSettle();
      expect(memory.cleared, isFalse);
      await choose(t.eraseMemory);
      await w.tap(find.text(t.eraseMemory).last);
      await w.pumpAndSettle();
      expect(memory.cleared, isTrue);
      expect(w.takeException(), isNull);
    });
    testWidgets('$code guest immediately sees Apple sign-in without a composer',
        (w) async {
      await w
          .pumpWidget(_shell(code, const AiHuzurScreen(uid: null), _History()));
      await w.pumpAndSettle();
      expect(find.text(t.continueWithApple), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    });
    testWidgets('$code developer letter opens without Apple or Premium',
        (w) async {
      await w.pumpWidget(
          _shell(code, const Scaffold(body: DeveloperStoryCard()), _History()));
      await w.tap(find.text(t.developerStory));
      await w.pumpAndSettle();
      expect(find.byType(DeveloperLetter), findsOneWidget);
      expect(t.developerLetter.split('\n\n').length, greaterThanOrEqualTo(16));
      expect(find.text(t.developerLetter.split('\n\n').first), findsOneWidget);
      expect(w.takeException(), isNull);
    });
  }
}
