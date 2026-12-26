import 'package:flutter/foundation.dart';
import '../../l10n/language.dart';
import '../../l10n/readings.dart';
import 'dart:async';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/v42_models.dart';
import 'pricing_and_premium_service.dart';
import 'app_startup_service.dart';
import 'offline_sacred_repository.dart';

enum RecitationMode { surah, ayah }

enum QuranRepeatMode { off, ayah, surah }

class QuranAudioPlaybackState {
  final List<LiveAyahItem> playlist;
  final int currentIndex;
  final RecitationMode mode;
  final bool isPlaying;
  final bool isLoading;
  final Duration position;
  final Duration duration;
  final String? errorMessage;
  final int completedSurahCount;
  final QuranRepeatMode repeatMode;
  final double playbackSpeed;
  final int? sleepTimerMinutes;

  const QuranAudioPlaybackState({
    this.playlist = const [],
    this.currentIndex = -1,
    this.mode = RecitationMode.surah,
    this.isPlaying = false,
    this.isLoading = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.errorMessage,
    this.completedSurahCount = 0,
    this.repeatMode = QuranRepeatMode.off,
    this.playbackSpeed = 1.0,
    this.sleepTimerMinutes,
  });

  LiveAyahItem? get track {
    if (currentIndex < 0 || currentIndex >= playlist.length) return null;
    return playlist[currentIndex];
  }

  bool get fullSurah => mode == RecitationMode.surah;
  // The first row is metadata only. These recordings have no verified cue sheet.
  LiveAyahItem? get activeAyah => fullSurah ? null : track;
  bool get hasActiveSession => track != null;
  bool get failed => hasActiveSession && errorMessage != null;
  Duration get remaining =>
      duration > position ? duration - position : Duration.zero;

  QuranAudioPlaybackState copyWith({
    List<LiveAyahItem>? playlist,
    int? currentIndex,
    bool clearError = false,
    bool? isPlaying,
    bool? isLoading,
    Duration? position,
    Duration? duration,
    String? errorMessage,
    int? completedSurahCount,
    QuranRepeatMode? repeatMode,
    double? playbackSpeed,
    int? sleepTimerMinutes,
    bool clearSleepTimer = false,
  }) {
    return QuranAudioPlaybackState(
      mode: mode,
      playlist: playlist ?? this.playlist,
      currentIndex: currentIndex ?? this.currentIndex,
      isPlaying: isPlaying ?? this.isPlaying,
      isLoading: isLoading ?? this.isLoading,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
      completedSurahCount: completedSurahCount ?? this.completedSurahCount,
      repeatMode: repeatMode ?? this.repeatMode,
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      sleepTimerMinutes: clearSleepTimer
          ? null
          : (sleepTimerMinutes ?? this.sleepTimerMinutes),
    );
  }
}

final quranAudioProvider = StateNotifierProvider<QuranBackgroundAudioNotifier,
    QuranAudioPlaybackState>((ref) {
  final premiumNotifier = ref.read(premiumServiceProvider.notifier);
  final notifier = QuranBackgroundAudioNotifier(
    uid: ref.read(premiumServiceProvider).accountUid,
    isPremium: premiumNotifier.ensurePremiumAccess,
  );
  ref.listen(premiumServiceProvider.select((s) => s.accountUid),
      (_, uid) => notifier.switchAccount(uid));
  return notifier;
});

class QuranBackgroundAudioNotifier
    extends StateNotifier<QuranAudioPlaybackState> {
  static const int freeSurahPlaybackLimit = 3;

  static bool canStartPlaylist({
    required String? uid,
    required bool isPremium,
    required int completedSurahCount,
    bool earnedReward = false,
  }) {
    return earnedReward ||
        (uid != null &&
            uid.trim().isNotEmpty &&
            (isPremium ||
                (completedSurahCount >= 0 &&
                    completedSurahCount < freeSurahPlaybackLimit)));
  }

  static const MethodChannel _mediaChannel =
      MethodChannel('com.ilahi.tefekkur/media');

  final Future<bool> Function() _isPremium;
  final String? Function() _currentUid;
  final AudioPlayer Function() _newPlayer;
  final AudioPlayer? _injectedPlayer;
  final bool _nativeAudioSession;
  final Duration _loadTimeout;
  final Duration _stallTimeout;
  static const _controlTimeout = Duration(seconds: 6);
  AudioPlayer? _player;
  Future<void> _retiring = Future.value();
  final _streams = <StreamSubscription<dynamic>>[];
  Timer? _sleepTimer, _stall;
  String? _uid;
  int _generation = 0, _revision = 0;
  bool _playbackCountLoaded = false;
  bool _countThisPlay = false, _completionRecordedForPlaylist = false;
  bool _wantPlay = false, _opening = false, _finishing = false;
  bool _adPending = false;
  int _sourceIndex = 0, _seekRevision = 0;
  // An earned but unplayed start is valid only for this account and selection.
  (int, int?, int?)? _pendingReward;
  bool _advanceVerseRange = false;

  QuranBackgroundAudioNotifier({
    String? uid,
    AudioPlayer? player,
    AudioPlayer Function()? playerFactory,
    String? Function()? currentUid,
    Future<bool> Function()? isPremium,
    Duration loadTimeout = const Duration(seconds: 16),
    Duration stallTimeout = const Duration(seconds: 18),
  })  : _uid = uid,
        _newPlayer = playerFactory ?? _streamingPlayer,
        _injectedPlayer = player,
        _nativeAudioSession = player == null && playerFactory == null,
        _loadTimeout = loadTimeout,
        _stallTimeout = stallTimeout,
        _currentUid = currentUid ?? (() => AppStartupService.currentUid),
        _isPremium = isPremium ?? (() async => false),
        super(const QuranAudioPlaybackState()) {
    unawaited(ensurePlaybackCountLoaded());
    _mediaChannel.setMethodCallHandler(_remote);
  }

  // Native AVPlayer streams the remote file, without a Dart byte cache.
  // just_audio owns audio focus, calls and disconnecting headphones.
  static AudioPlayer _streamingPlayer() => AudioPlayer(
      handleInterruptions: true,
      audioLoadConfiguration: const AudioLoadConfiguration(
          darwinLoadControl: DarwinLoadControl(
              preferredForwardBufferDuration: Duration(seconds: 12))));

  bool _current(int revision) =>
      mounted && _revision == revision && _currentUid() == _uid;

  void switchAccount(String? uid) {
    if (!mounted || uid == _uid) return;
    _generation++;
    _uid = uid;
    _pendingReward = null;
    _playbackCountLoaded = false;
    unawaited(stop());
    state = const QuranAudioPlaybackState();
    unawaited(ensurePlaybackCountLoaded());
  }

  static String counterKey(String uid) => 'huzur.surah.completed.v2.$uid';

  Future<void> ensurePlaybackCountLoaded() async {
    if (_playbackCountLoaded) return;
    final uid = _uid;
    if (uid == null) return;
    final generation = _generation;
    try {
      final prefs = await SharedPreferences.getInstance()
          .timeout(const Duration(seconds: 5));
      if (!mounted || _generation != generation) return;
      final value = prefs.getInt(counterKey(uid)) ?? 0;
      final count = value < 0 ? freeSurahPlaybackLimit : value;
      state = state.copyWith(
          completedSurahCount: count.clamp(0, freeSurahPlaybackLimit));
      _playbackCountLoaded = true;
    } catch (e) {
      debugPrint('Recitation counter: ${e.runtimeType}');
      if (mounted && _generation == generation) {
        state = state.copyWith(completedSurahCount: freeSurahPlaybackLimit);
      }
    }
  }

  Future<void> _recordCompletedSurah() async {
    final uid = _uid;
    if (uid == null ||
        !_countThisPlay ||
        _completionRecordedForPlaylist ||
        !state.hasActiveSession ||
        !state.fullSurah ||
        state.duration <= Duration.zero ||
        state.position <= Duration.zero ||
        state.remaining > const Duration(seconds: 2)) {
      return;
    }
    _completionRecordedForPlaylist = true;
    final generation = _generation;
    final nextCount =
        (state.completedSurahCount + 1).clamp(0, freeSurahPlaybackLimit);
    state = state.copyWith(completedSurahCount: nextCount);
    try {
      final prefs =
          await SharedPreferences.getInstance().timeout(_controlTimeout);
      if (!mounted ||
          _generation != generation ||
          _uid != uid ||
          _currentUid() != uid) {
        return;
      }
      if (!await prefs
          .setInt(counterKey(uid), nextCount)
          .timeout(_controlTimeout)) {
        throw StateError('write');
      }
    } catch (e) {
      debugPrint('Recitation counter save: ${e.runtimeType}');
      if (mounted && generation == _generation && uid == _uid) {
        state =
            state.copyWith(errorMessage: appText.couldNotCompleteThisActionTry);
      }
    }
  }

  Future<bool> _remote(MethodCall call) async {
    if (!mounted || !state.hasActiveSession || _finishing) return false;
    switch (call.method) {
      case 'remotePlay':
        await resume();
      case 'remotePause':
        await pause();
      case 'remoteToggle':
        await togglePlayPause();
      case 'remoteNext':
        await skipToNext();
      case 'remotePrev':
        await skipToPrevious();
      case 'remoteStop':
        await stop();
      case 'remoteSeek':
        final seconds = call.arguments;
        if (seconds is! num || !seconds.isFinite) return false;
        await seekTo(Duration(milliseconds: (seconds * 1000).round()));
      default:
        return false;
    }
    return true;
  }

  static List<String> surahSources(int number) {
    RangeError.checkValueInInterval(number, 1, 114);
    // Both official Alafasy aliases had identical size and ETag for all 114
    // recordings at release. Neither points to the per-verse audio directory.
    return [
      for (final edition in ['ar.alafasy', 'ar.misharyrashidalafasy'])
        'https://cdn.islamic.network/quran/audio-surah/128/$edition/$number.mp3'
    ];
  }

  List<String> _sources() {
    final item = state.track!;
    if (state.fullSurah) return surahSources(item.surahNumber);
    return [
      if (item.audioUrl.isNotEmpty)
        item.audioUrl
      else
        'https://cdn.islamic.network/quran/audio/128/ar.alafasy/${item.globalNumber}.mp3',
      'https://cdn.islamic.network/quran/audio/64/ar.alafasy/${item.globalNumber}.mp3',
    ];
  }

  // Only an explicit verse selection (including index zero) enters verse mode.
  Future<bool> startSurahPlaylist(
    List<LiveAyahItem> ayahs, {
    int? startIndex,
    bool advanceVerseRange = false,
    Future<bool> Function()? requestReward,
  }) async {
    if (!mounted || ayahs.isEmpty || _adPending) return false;
    final number = ayahs.first.surahNumber;
    final index = startIndex ?? 0;
    if (number < 1 ||
        number > 114 ||
        index < 0 ||
        index >= ayahs.length ||
        ayahs.any((a) => a.surahNumber != number)) {
      return false;
    }
    final full = startIndex == null;
    final item = ayahs[index];
    if (advanceVerseRange &&
        (full ||
            item.numberInSurah < 1 ||
            ayahs.last.numberInSurah >
                OfflineSacredRepository.kSurahAyahCounts[number - 1] ||
            index != 0 ||
            ayahs.indexed.any((entry) =>
                entry.$2.numberInSurah != item.numberInSurah + entry.$1))) {
      return false;
    }
    final key = (
      number,
      full ? null : item.numberInSurah,
      advanceVerseRange ? ayahs.last.numberInSurah : null
    );
    final revision = ++_revision;
    final uid = _uid;
    final speed = state.playbackSpeed;
    final repeat = !advanceVerseRange &&
            state.mode == (full ? RecitationMode.surah : RecitationMode.ayah)
        ? state.repeatMode
        : QuranRepeatMode.off;
    _advanceVerseRange = advanceVerseRange;
    _retire();
    if (state.hasActiveSession) unawaited(_media('clearNowPlaying'));
    state = QuranAudioPlaybackState(
        completedSurahCount: state.completedSurahCount,
        playbackSpeed: speed,
        sleepTimerMinutes: state.sleepTimerMinutes);
    try {
      final premium = uid != null &&
          await _isPremium().timeout(const Duration(seconds: 22));
      if (!_current(revision)) return false;
      if (!premium) await ensurePlaybackCountLoaded();
      if (!_current(revision)) return false;
      final free = canStartPlaylist(
          uid: uid,
          isPremium: premium,
          completedSurahCount: state.completedSurahCount);
      if (!free && _pendingReward != key) {
        if (requestReward == null) return false;
        _adPending = true;
        try {
          if (!await requestReward() || !_current(revision)) return false;
          _pendingReward = key;
        } finally {
          _adPending = false;
        }
      }
      if (!_current(revision)) return false;
      _completionRecordedForPlaylist = false;
      _countThisPlay = full && free && !premium;
      state = QuranAudioPlaybackState(
        mode: full ? RecitationMode.surah : RecitationMode.ayah,
        // A full recording needs only one row for the number and title.
        playlist: List.unmodifiable(full ? [item] : ayahs),
        currentIndex: index,
        completedSurahCount: state.completedSurahCount,
        repeatMode: repeat, playbackSpeed: speed,
        sleepTimerMinutes: state.sleepTimerMinutes,
      );
      return await _open();
    } catch (error) {
      if (_current(revision)) _fail(error);
      return false;
    }
  }

  // Detach listeners synchronously. A superseded setUrl, stream or play()
  // completion cannot control the new player, even if it arrives much later.
  void _retire() {
    _stall?.cancel();
    _opening = false;
    _finishing = false;
    _wantPlay = false;
    for (final sub in _streams) {
      unawaited(sub.cancel().catchError(_log));
    }
    _streams.clear();
    final old = _player;
    _player = null;
    if (old == null) return;
    _retiring = _release(old);
  }

  static void _log(Object error) {
    debugPrint('Recitation: ${error.runtimeType}');
  }

  Future<void> _release(AudioPlayer old) async {
    try {
      await old.stop().timeout(_controlTimeout);
    } catch (error) {
      _log(error);
    } finally {
      if (old != _injectedPlayer) {
        await old.dispose().timeout(_controlTimeout).catchError(_log);
      }
    }
  }

  Future<bool> _open(
      {int source = 0,
      Duration position = Duration.zero,
      bool autoplay = true}) async {
    final revision = ++_revision;
    _retire();
    _opening = true;
    _wantPlay = autoplay;
    _sourceIndex = source;
    final url = _sources()[source];
    state = state.copyWith(
        isPlaying: autoplay,
        isLoading: true,
        position: position,
        duration: Duration.zero,
        clearError: true);
    try {
      await _retiring;
      if (!_current(revision)) return false;
      if (_nativeAudioSession &&
          (defaultTargetPlatform == TargetPlatform.iOS ||
              defaultTargetPlatform == TargetPlatform.android)) {
        final session = await AudioSession.instance.timeout(_controlTimeout);
        if (!_current(revision)) return false;
        await session
            .configure(const AudioSessionConfiguration.music())
            .timeout(_controlTimeout);
      }
      if (!_current(revision)) return false;
      final player = _player = _injectedPlayer ?? _newPlayer();
      final duration = await player
          .setUrl(url,
              initialPosition: position == Duration.zero ? null : position)
          .timeout(_loadTimeout);
      if (!_current(revision)) return false;
      final speed = state.playbackSpeed;
      if (speed != 1.0) await player.setSpeed(speed).timeout(_controlTimeout);
      if (!_current(revision)) return false;
      state = state.copyWith(duration: duration, isLoading: false);
      _opening = false;
      _listen(player, revision);
      if (_wantPlay) _beginPlayback(player, revision);
      unawaited(_syncMedia());
      return true;
    } catch (error) {
      return _recover(revision, error);
    }
  }

  Future<bool> _recover(int revision, Object error) async {
    if (!_current(revision) || _finishing) return false;
    if (_sourceIndex == 0) {
      _log(error);
      return _open(source: 1, position: state.position, autoplay: _wantPlay);
    }
    _fail(error);
    return false;
  }

  void _fail(Object error) {
    _log(error);
    _revision++;
    _retire();
    state = state.copyWith(
        isPlaying: false,
        isLoading: false,
        errorMessage: appText.recitationFailed);
    unawaited(_media('clearNowPlaying'));
  }

  void _listen(AudioPlayer player, int revision) {
    bool live() => _current(revision) && !_finishing;
    void error(Object e) {
      if (live()) unawaited(_recover(revision, e));
    }

    // PlaybackEvent also carries AVPlayer transport errors.
    if (player != _injectedPlayer) {
      _streams.add(player.playbackEventStream.listen((_) {}, onError: error));
    }
    _streams.add(player.playerStateStream.listen((event) {
      if (!live()) return;
      final proc = event.processingState;
      if (proc == ProcessingState.completed) {
        unawaited(_completed(revision));
        return;
      }
      final loading =
          proc == ProcessingState.loading || proc == ProcessingState.buffering;
      _wantPlay = event.playing;
      state = state.copyWith(
          isPlaying: event.playing, isLoading: loading && event.playing);
      if (event.playing) {
        _watchProgress(revision);
      } else {
        _stall?.cancel();
      }
      unawaited(_syncMedia());
    }, onError: error));
    _streams.add(player.positionStream.listen((pos) {
      if (!live() || pos < Duration.zero || pos == state.position) return;
      if (pos > Duration.zero && player.playing) _pendingReward = null;
      state = state.copyWith(position: pos);
    }, onError: error));
    _streams.add(player.durationStream.listen((dur) {
      if (!live() ||
          dur == null ||
          dur <= Duration.zero ||
          state.duration == dur) {
        return;
      }
      state = state.copyWith(duration: dur);
      unawaited(_syncMedia());
    }, onError: error));
  }

  void _watchProgress(int revision) {
    if (_stall?.isActive ?? false) return;
    final before = state.position;
    _stall = Timer(_stallTimeout, () {
      if (!_current(revision) || !_wantPlay || _finishing) return;
      if (before == state.position) {
        unawaited(_recover(revision, TimeoutException('Recitation stalled')));
      } else {
        _watchProgress(revision);
      }
    });
  }

  // play() resolves on pause/end. Never await it from the remote command.
  void _beginPlayback(AudioPlayer player, int revision) {
    _wantPlay = true;
    unawaited(player.play().catchError((Object error) {
      if (_current(revision) && !_finishing && _wantPlay) {
        unawaited(_recover(revision, error));
      }
    }));
    if (!_current(revision)) return;
    state = state.copyWith(isPlaying: player.playing);
    _watchProgress(revision);
  }

  Future<void> _completed(int revision) async {
    if (!_current(revision) || _finishing) return;
    _finishing = true;
    _stall?.cancel();
    _pendingReward = null;
    // Leave the completion callback before issuing another command. Some
    // backends emit pause/seek events synchronously on the same stream.
    await Future<void>.value();
    if (!_current(revision)) return;
    final repeat = state.repeatMode;
    final full = state.fullSurah;
    final list = state.playlist;
    state = state.copyWith(isPlaying: false, isLoading: false);
    if (full) {
      await _recordCompletedSurah();
      if (!_current(revision)) return;
      // A repeat is a new full listen. Never show an ad from the background.
      if (repeat == QuranRepeatMode.surah && _uid != null) {
        await startSurahPlaylist(list);
        return;
      }
      await stop();
      return;
    }
    final player = _player;
    if (player == null) return;
    if (_advanceVerseRange &&
        repeat != QuranRepeatMode.ayah &&
        state.currentIndex + 1 < list.length) {
      state = state.copyWith(currentIndex: state.currentIndex + 1);
      await _open();
      return;
    }
    // Keep the verse available for manual previous/next, without advancing.
    try {
      await player.pause().timeout(_controlTimeout);
      if (!_current(revision)) return;
      await player.seek(Duration.zero).timeout(_controlTimeout);
      if (!_current(revision)) return;
      _wantPlay = false;
      state = state.copyWith(position: Duration.zero);
      _finishing = false;
      if (repeat == QuranRepeatMode.ayah) _beginPlayback(player, revision);
      unawaited(_syncMedia());
    } catch (error) {
      if (_current(revision)) _fail(error);
    }
  }

  Future<void> togglePlayPause() => _wantPlay ? pause() : resume();

  Future<void> pause() async {
    final revision = _revision;
    if (!_current(revision) || _finishing) return;
    _wantPlay = false;
    _stall?.cancel();
    final player = _player;
    if (_opening) {
      state = state.copyWith(isPlaying: false);
      return;
    }
    if (player == null) return;
    try {
      await player.pause().timeout(_controlTimeout);
      if (!_current(revision) || _wantPlay) return;
      state = state.copyWith(isPlaying: false, isLoading: false);
      unawaited(_syncMedia());
    } catch (error) {
      if (_current(revision)) _fail(error);
    }
  }

  Future<void> resume() async {
    if (!_current(_revision) || !state.hasActiveSession || _finishing) return;
    if (_opening) {
      state = state.copyWith(isPlaying: true);
      _wantPlay = true;
      return;
    }
    if (state.failed) {
      await _open(position: state.position);
      return;
    }
    final player = _player;
    if (player == null || player.processingState == ProcessingState.completed) {
      return;
    }
    _beginPlayback(player, _revision);
    unawaited(_syncMedia());
  }

  Future<void> skipToNext() => _skip(1);
  Future<void> skipToPrevious() => _skip(-1);

  Future<void> _skip(int direction) async {
    if (!_current(_revision) || !state.hasActiveSession || _finishing) return;
    if (state.fullSurah) {
      await seekTo(state.position + Duration(seconds: 15 * direction));
      return;
    }
    final next = state.currentIndex + direction;
    if (next < 0) return seekTo(Duration.zero);
    if (next >= state.playlist.length) return;
    state = state.copyWith(currentIndex: next);
    await _open();
  }

  Future<void> seekTo(Duration position) async {
    final player = _player;
    final revision = _revision;
    if (player == null ||
        !_current(revision) ||
        _finishing ||
        _opening ||
        state.duration <= Duration.zero) {
      return;
    }
    final seek = ++_seekRevision;
    final target = position < Duration.zero
        ? Duration.zero
        : position > state.duration
            ? state.duration
            : position;
    if (target > state.position) _countThisPlay = false;
    try {
      await player.seek(target).timeout(_controlTimeout);
      if (!_current(revision) || _finishing || seek != _seekRevision) return;
      state = state.copyWith(position: target);
      unawaited(_syncMedia());
    } catch (error) {
      if (seek == _seekRevision) await _recover(revision, error);
    }
  }

  Future<void> setPlaybackSpeed(double speed) async {
    if (!mounted || !speed.isFinite) return;
    final revision = _revision;
    final rate = speed.clamp(0.75, 1.5).toDouble();
    state = state.copyWith(playbackSpeed: rate);
    if (_opening) return;
    try {
      await _player?.setSpeed(rate).timeout(_controlTimeout);
      if (_current(revision)) unawaited(_syncMedia());
    } catch (error) {
      if (_current(revision)) _fail(error);
    }
  }

  void cycleRepeatMode() {
    if (!mounted || !state.hasActiveSession) return;
    state = state.copyWith(
        repeatMode: state.repeatMode != QuranRepeatMode.off
            ? QuranRepeatMode.off
            : state.fullSurah
                ? QuranRepeatMode.surah
                : QuranRepeatMode.ayah);
  }

  void setSleepTimer(int? minutes) {
    if (!mounted) return;
    _sleepTimer?.cancel();
    if (minutes == null || minutes <= 0) {
      state = state.copyWith(clearSleepTimer: true);
      return;
    }
    state = state.copyWith(sleepTimerMinutes: minutes);
    _sleepTimer = Timer(Duration(minutes: minutes), () => unawaited(stop()));
  }

  Future<void> stop() async {
    if (!mounted) return;
    _sleepTimer?.cancel();
    _revision++;
    _retire();
    state =
        QuranAudioPlaybackState(completedSurahCount: state.completedSurahCount);
    unawaited(_media('clearNowPlaying'));
    await _retiring;
  }

  Future<void> _media(String method, [Map<String, Object>? args]) async {
    try {
      await _mediaChannel.invokeMethod(method, args).timeout(_controlTimeout);
    } catch (error) {
      _log(error);
    }
  }

  Future<void> _syncMedia() async {
    if (!mounted || _opening || _finishing) return;
    final item = state.track;
    if (item == null) return;
    final title = surahTitle(item.surahNumber, item.surahName);
    await _media('updateNowPlaying', {
      'title': state.fullSurah
          ? title
          : appText.playerVerse(title, item.numberInSurah),
      'artist': appText.misharyRashidAlAfasy,
      'album': appText.huzurHolyQuran,
      'fullSurah': state.fullSurah,
      'hasNext': state.currentIndex + 1 < state.playlist.length,
      'isPlaying': state.isPlaying && !state.isLoading,
      'rate': state.playbackSpeed,
      'durationSeconds': state.duration.inMilliseconds / 1000,
      'elapsedSeconds': state.position.inMilliseconds / 1000,
    });
  }

  @override
  void dispose() {
    _generation++;
    _revision++;
    _sleepTimer?.cancel();
    _mediaChannel.setMethodCallHandler(null);
    if (state.hasActiveSession) unawaited(_media('clearNowPlaying'));
    _retire();
    final injected = _injectedPlayer;
    if (injected != null) {
      unawaited(_retiring.then((_) => injected.dispose()).catchError(_log));
    }
    super.dispose();
  }
}
