import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/models/v42_models.dart';
import 'package:ilahi_tefekkur/core/services/quran_background_audio_service.dart';
import 'package:ilahi_tefekkur/features/sacred_texts/quran_audio_player_sheet.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

const length = Duration(hours: 2, minutes: 6, seconds: 12);

class _Deck extends Fake implements AudioPlayer {
  final events = StreamController<PlayerState>.broadcast(sync: true);
  final positions = StreamController<Duration>.broadcast(sync: true);
  final failures = StreamController<PlaybackEvent>.broadcast(sync: true);
  final urls = <String>[];
  final seeks = <Duration?>[];
  final starts = Completer<void>();
  final Completer<Duration?>? pendingLoad;
  final ended = Completer<void>();
  int plays = 0;
  double rate = 1;
  bool released = false;
  Duration? initial;
  _Deck([this.pendingLoad]);
  @override
  bool playing = false;
  @override
  ProcessingState processingState = ProcessingState.ready;
  @override
  Stream<PlayerState> get playerStateStream => events.stream;
  @override
  Stream<Duration> get positionStream => positions.stream;
  @override
  Stream<Duration?> get durationStream => const Stream.empty();
  @override
  Stream<PlaybackEvent> get playbackEventStream => failures.stream;
  @override
  Future<Duration?> setUrl(String url,
      {Map<String, String>? headers,
      Duration? initialPosition,
      bool preload = true,
      dynamic tag}) async {
    initial = initialPosition;
    urls.add(url);
    starts.complete();
    return pendingLoad == null ? length : await pendingLoad!.future;
  }

  @override
  Future<void> setSpeed(double speed) async {
    rate = speed;
  }

  @override
  Future<void> play() {
    plays++;
    playing = true;
    events.add(PlayerState(true, ProcessingState.ready));
    return ended.future;
  }

  @override
  Future<void> stop() async {
    playing = false;
  }

  @override
  Future<void> pause() async {
    playing = false;
    events.add(PlayerState(false, ProcessingState.ready));
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    seeks.add(position);
    if (position != null) positions.add(position);
  }

  void complete({bool duplicate = false}) {
    positions.add(length);
    events.add(PlayerState(true, ProcessingState.completed));
    if (duplicate) events.add(PlayerState(true, ProcessingState.completed));
  }

  @override
  Future<void> dispose() async {
    released = true;
    playing = false;
    if (!ended.isCompleted) ended.complete();
    await events.close();
    await positions.close();
    await failures.close();
  }
}

List<LiveAyahItem> surah(int n, int count) => List.generate(
    count,
    (i) => LiveAyahItem(
        globalNumber: i + 1,
        numberInSurah: i + 1,
        surahNumber: n,
        surahName: n == 1 ? 'Fâtiha' : 'Bakara',
        arabicText: 'verse text ${i + 1}',
        turkishText: '',
        audioUrl: 'https://example.invalid/ayah/${i + 1}.mp3'));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.ilahi.tefekkur/media');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final media = <MethodCall>[];
  final decks = <_Deck>[];
  final fatiha = surah(1, 7), baqara = surah(2, 286);
  String? uid;
  bool premium = false;
  int ads = 0;
  Future<bool> earned() async {
    ads++;
    return true;
  }

  String key(String id) => QuranBackgroundAudioNotifier.counterKey(id);
  setUp(() {
    uid = 'A';
    premium = false;
    ads = 0;
    decks.clear();
    media.clear();
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(channel, (call) async {
      media.add(call);
      return true;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  QuranBackgroundAudioNotifier make(
      {List<_Deck>? sequence, int? limit, bool manual = false}) {
    final instance = QuranBackgroundAudioNotifier(
        uid: uid,
        currentUid: () => uid,
        isPremium: () async => premium,
        loadTimeout: limit == null
            ? const Duration(seconds: 5)
            : Duration(milliseconds: limit),
        stallTimeout: limit == null
            ? const Duration(seconds: 18)
            : Duration(milliseconds: limit),
        playerFactory: () {
          final deck = sequence?.removeAt(0) ?? _Deck();
          decks.add(deck);
          return deck;
        });
    if (!manual) addTearDown(instance.dispose);
    return instance;
  }

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 5));

  test(
      'Yusuf 86–92 plays seven sources and never starts 93, even with duplicate events',
      () async {
    final audio = make();
    await audio.startSurahPlaylist(surah(12, 111).sublist(85, 92),
        startIndex: 0, advanceVerseRange: true);
    for (int i = 0; i < 7; i++) {
      expect(audio.state.currentIndex, i);
      decks.last.complete(duplicate: true);
      await settle();
    }
    expect(decks.length, 7);
    expect(audio.state.completedSurahCount, 0);
    expect(
        await audio.startSurahPlaylist([baqara[254]],
            startIndex: 0, advanceVerseRange: true),
        isTrue);
    decks.last.complete();
    await settle();
    expect(decks.length, 8);
  });
  test('Selected verse range advances only inside its bounds', () async {
    final audio = make();
    final selected = fatiha.sublist(1, 3);
    expect(
        await audio.startSurahPlaylist(selected,
            startIndex: 0, advanceVerseRange: true),
        isTrue);
    expect(audio.state.currentIndex, 0);
    decks.last.complete(duplicate: true);
    await settle();
    expect(audio.state.currentIndex, 1);
    expect(decks.length, 2);
    decks.last.complete();
    await settle();
    expect(audio.state.currentIndex, 1);
    expect(audio.state.completedSurahCount, 0);
    expect(decks.length, 2);
  });

  test('All 114 full recordings stay on the Alafasy surah endpoints', () {
    for (int n = 1; n <= 114; n++) {
      expect(QuranBackgroundAudioNotifier.surahSources(n), [
        'https://cdn.islamic.network/quran/audio-surah/128/ar.alafasy/$n.mp3',
        'https://cdn.islamic.network/quran/audio-surah/128/ar.misharyrashidalafasy/$n.mp3'
      ]);
    }
    for (final n in [0, 115]) {
      expect(
          () => QuranBackgroundAudioNotifier.surahSources(n), throwsRangeError);
    }
  });
  for (final rows in [fatiha, baqara]) {
    test(
        'Surah ${rows.first.surahNumber}: one URL, no verse highlights, only one completion',
        () async {
      final audio = make();
      expect(await audio.startSurahPlaylist(rows), isTrue);
      final deck = decks.single;
      for (var i = 1; i <= rows.length; i++) {
        deck.positions.add(Duration(seconds: i * 10));
        expect(audio.state.activeAyah, isNull);
      }
      expect(audio.state.playlist, hasLength(1));
      expect(audio.state.duration, length);
      expect(deck.urls, [
        'https://cdn.islamic.network/quran/audio-surah/128/ar.alafasy/${rows.first.surahNumber}.mp3'
      ]);
      expect(deck.plays, 1);
      expect(media.where((c) => c.method == 'updateNowPlaying').length,
          lessThan(5));
      deck.complete(duplicate: true);
      await settle();
      expect(audio.state.completedSurahCount, 1);
      expect((await SharedPreferences.getInstance()).getInt(key('A')), 1);
      expect(deck.released, true);
      expect(audio.state.hasActiveSession, false);
      await audio.resume();
      expect(decks, hasLength(1));
    });
  }

  test(
      'An explicit first verse ends in place, navigation and repeat stay in verse mode',
      () async {
    final audio = make();
    await audio.startSurahPlaylist(fatiha, startIndex: 0);
    expect(decks.last.urls.single, fatiha.first.audioUrl);
    decks.last.complete();
    await settle();
    expect(decks, hasLength(1));
    expect(audio.state.isPlaying, false);
    await audio.skipToNext();
    expect(audio.state.activeAyah, fatiha[1]);
    audio.cycleRepeatMode();
    decks.last.complete();
    await settle();
    expect(decks.last.plays, 2);
    expect(decks.last.urls, hasLength(1));
    await audio.skipToPrevious();
    expect(audio.state.activeAyah, fatiha.first);
    expect(audio.state.completedSurahCount, 0);
  });

  test(
      'Seek, skip or stop do not count. Speed, pause, resume and remote metadata follow the source',
      () async {
    final audio = make();
    await audio.startSurahPlaylist(baqara);
    final deck = decks.single;
    deck.positions.add(const Duration(seconds: 10));
    await audio.skipToNext();
    await audio.skipToPrevious();
    expect(
        deck.seeks, [const Duration(seconds: 25), const Duration(seconds: 10)]);
    await audio.setPlaybackSpeed(1.25);
    await audio.pause();
    expect(audio.state.isPlaying, isFalse);
    await audio.resume().timeout(const Duration(seconds: 1));
    expect(deck.ended.isCompleted, isFalse);
    expect(deck.rate, 1.25);
    expect(media.last.arguments['rate'], 1.25);
    expect(media.last.arguments['fullSurah'], true);
    expect(media.last.arguments['durationSeconds'], length.inSeconds);
    deck.complete();
    await settle();
    expect(audio.state.completedSurahCount, 0);
    await audio.startSurahPlaylist(fatiha);
    await audio.stop();
    expect(audio.state.completedSurahCount, 0);
    expect(media.last.method, 'clearNowPlaying');
  });

  test(
      'Premium never requests ads even after quota, repeats without changing the free counter',
      () async {
    SharedPreferences.setMockInitialValues({key('A'): 3});
    premium = true;
    final audio = make();
    await audio.startSurahPlaylist(baqara, requestReward: earned);
    audio.cycleRepeatMode();
    decks.last.complete(duplicate: true);
    await settle();
    expect(decks, hasLength(2));
    expect(ads, 0);
    expect(audio.state.completedSurahCount, 3);
  });

  test(
      'Third free completion ends repeat, no background ad or fourth free listen',
      () async {
    SharedPreferences.setMockInitialValues({key('A'): 2});
    final audio = make();
    await audio.startSurahPlaylist(fatiha, requestReward: earned);
    audio.cycleRepeatMode();
    decks.single.complete();
    await settle();
    expect(audio.state.completedSurahCount, 3);
    expect(decks, hasLength(1));
    expect(ads, 0);
    expect(
        await audio.startSurahPlaylist(fatiha,
            requestReward: () async => false),
        false);
    expect(await audio.startSurahPlaylist(fatiha), false);
    expect(await audio.startSurahPlaylist(fatiha, requestReward: earned), true);
    decks.last.complete();
    await settle();
    expect(await audio.startSurahPlaylist(fatiha), false);
    expect(ads, 1);
  });

  test('Timed out sources stop loading, retry preserves the same guest reward',
      () async {
    uid = null;
    final first = Completer<Duration?>(), second = Completer<Duration?>();
    final audio =
        make(limit: 25, sequence: [_Deck(first), _Deck(second), _Deck()]);
    expect(
        await audio.startSurahPlaylist(fatiha, requestReward: earned), false);
    expect(decks, hasLength(2));
    expect(decks.last.urls.single, endsWith('ar.misharyrashidalafasy/1.mp3'));
    expect(audio.state.isLoading, false);
    expect(audio.state.failed, true);
    expect(await audio.startSurahPlaylist(baqara), isFalse);
    expect(await audio.startSurahPlaylist(fatiha, requestReward: earned), true);
    expect(ads, 1);
    first.complete(length);
    second.complete(length);
    decks.last.positions.add(const Duration(seconds: 1));
    await audio.stop();
    expect(await audio.startSurahPlaylist(fatiha), false);
    expect(decks, hasLength(3));
  });

  test(
      'A playback error resumes at the last position once. Further stalls end visibly',
      () async {
    final audio = make(limit: 45);
    await audio.startSurahPlaylist(baqara);
    final player = decks.single;
    player.positions.add(const Duration(seconds: 77));
    player.failures.addError(StateError('network lost'));
    await settle();
    expect(decks, hasLength(2));
    expect(decks.last.initial, const Duration(seconds: 77));
    decks.last.events.add(PlayerState(true, ProcessingState.buffering));
    await Future<void>.delayed(const Duration(milliseconds: 115));
    expect(decks, hasLength(2));
    expect(audio.state.failed, true);
    expect(audio.state.isLoading, false);
    expect(audio.state.completedSurahCount, 0);
  });

  test(
      'A slow Fatiha result cannot replace a newer Baqara or reopen on account change',
      () async {
    final pending = Completer<Duration?>();
    final slow = _Deck(pending);
    final audio = make(sequence: [slow, _Deck()]);
    final old = audio.startSurahPlaylist(fatiha);
    await slow.starts.future;
    expect(await audio.startSurahPlaylist(baqara), true);
    pending.complete(length);
    expect(await old, false);
    expect(slow.released, true);
    expect(slow.plays, 0);
    expect(audio.state.track!.surahNumber, 2);
    audio.switchAccount(uid = 'B');
    await settle();
    expect(decks.last.released, true);
    expect(audio.state.hasActiveSession, false);
    expect(audio.state.completedSurahCount, 0);
  });

  test(
      'Changing accounts removes a pending earned retry and blocks an in-flight load',
      () async {
    SharedPreferences.setMockInitialValues({key('A'): 3, key('B'): 3});
    final slow = _Deck(Completer<Duration?>());
    final audio = make(sequence: [slow]);
    final pendingLoad = audio.startSurahPlaylist(fatiha, requestReward: earned);
    await slow.starts.future;
    audio.switchAccount(uid = 'B');
    slow.pendingLoad!.complete(length);
    expect(await pendingLoad, false);
    expect(await audio.startSurahPlaylist(fatiha), false);
    expect(slow.plays, 0);
    expect(ads, 1);
  });

  test(
      'Remote commands return promptly and scrubbing is not a completed listen',
      () async {
    final audio = make();
    await audio.startSurahPlaylist(baqara);
    Future<void> send(String name, [Object? value]) async {
      final complete = Completer<bool>();
      await messenger.handlePlatformMessage(
          channel.name, channel.codec.encodeMethodCall(MethodCall(name, value)),
          (data) {
        complete.complete(channel.codec.decodeEnvelope(data!) == true);
      });
      expect(await complete.future.timeout(const Duration(seconds: 1)), isTrue);
    }

    await send('remotePause');
    expect(audio.state.isPlaying, isFalse);
    await send('remotePlay');
    expect(audio.state.isPlaying, isTrue);
    await send('remoteSeek', 45.5);
    await send('remoteNext');
    await send('remotePrev');
    expect(decks.single.seeks.map((d) => d!.inMilliseconds),
        [45500, 60500, 45500]);
    expect(decks.single.plays, 2);
    expect(decks.single.ended.isCompleted, isFalse);
    decks.single.complete();
    await settle();
    expect(audio.state.completedSurahCount, 0);
  });

  test(
      'Pausing during initial buffering cancels autoplay and releases old callbacks',
      () async {
    final gate = Completer<Duration?>();
    final slow = _Deck(gate);
    final audio = make(sequence: [slow]);
    final start = audio.startSurahPlaylist(fatiha);
    await slow.starts.future;
    await audio.pause();
    gate.complete(length);
    expect(await start, true);
    expect(slow.plays, 0);
    expect(audio.state.isPlaying, isFalse);
    await audio.resume();
    expect(slow.plays, 1);
    await audio.stop();
    expect(slow.events.hasListener, false);
    expect(slow.positions.hasListener, false);
    expect(slow.failures.hasListener, false);
  });

  test('Dispose during setUrl cannot start a player or request a fallback',
      () async {
    final gate = Completer<Duration?>();
    final slow = _Deck(gate);
    final audio = make(sequence: [slow], manual: true);
    final start = audio.startSurahPlaylist(fatiha);
    await slow.starts.future;
    audio.dispose();
    gate.completeError(StateError('cancelled source'));
    expect(await start, false);
    await settle();
    expect(decks, hasLength(1));
    expect(slow.released, true);
    expect(slow.plays, 0);
  });

  test('A bad counter does not grant new free listens', () async {
    SharedPreferences.setMockInitialValues({key('A'): -1});
    final audio = make();
    expect(await audio.startSurahPlaylist(fatiha), false);
    expect(decks, isEmpty);
  });

  for (final language in ['tr', 'en', 'ar']) {
    testWidgets(
        'Active mini and full player, small iPhone large text $language',
        (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final audio = make(manual: true);
      await audio.startSurahPlaylist(baqara);
      final locale = Locale(language);
      final t = lookupAppLocalizations(locale);
      await tester.pumpWidget(ProviderScope(
          overrides: [quranAudioProvider.overrideWith((_) => audio)],
          child: MaterialApp(
              locale: locale,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: const MediaQuery(
                  data: MediaQueryData(
                      size: Size(320, 568), textScaler: TextScaler.linear(2)),
                  child: Scaffold(
                      body: Column(children: [
                    Expanded(child: QuranAudioPlayerSheet()),
                    QuranMiniPlayer()
                  ]))))));
      await tester.pump();
      expect(find.text(t.fullSurahAudio), findsWidgets);
      expect(find.text('2:06:12'), findsWidgets);
      expect(find.textContaining('verse text'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  }
}
