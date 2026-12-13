import 'package:flutter/foundation.dart';
import '../../l10n/language.dart';
import 'dart:async';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/v42_models.dart';
import 'pricing_and_premium_service.dart';
import 'app_startup_service.dart';

enum QuranRepeatMode { off, ayah, surah }

class QuranAudioPlaybackState {
  final List<LiveAyahItem> playlist;
  final int currentIndex;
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

  LiveAyahItem? get activeAyah {
    if (currentIndex < 0 || currentIndex >= playlist.length) return null;
    return playlist[currentIndex];
  }

  bool get hasActiveSession => activeAyah != null;

  QuranAudioPlaybackState copyWith({
    List<LiveAyahItem>? playlist,
    int? currentIndex,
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
      playlist: playlist ?? this.playlist,
      currentIndex: currentIndex ?? this.currentIndex,
      isPlaying: isPlaying ?? this.isPlaying,
      isLoading: isLoading ?? this.isLoading,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      errorMessage: errorMessage,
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
  final AudioPlayer _player;
  final String? Function() _currentUid;
  static const _controlTimeout = Duration(seconds: 6);
  Timer? _sleepTimer;
  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durSub;
  bool _sessionReady = false;
  bool _completionRecordedForPlaylist = false;
  bool _playbackCountLoaded = false;
  bool _startingPlaylist = false;
  int _trackRevision = 0;
  String? _uid;
  int _generation = 0;
  bool _countThisPlay = false;
  bool _finishing = false;

  QuranBackgroundAudioNotifier({
    String? uid,
    AudioPlayer? player,
    String? Function()? currentUid,
    Future<bool> Function()? isPremium,
  })  : _uid = uid,
        _player = player ?? AudioPlayer(),
        _currentUid = currentUid ?? (() => AppStartupService.currentUid),
        _isPremium = isPremium ?? (() async => false),
        super(const QuranAudioPlaybackState()) {
    unawaited(ensurePlaybackCountLoaded());
    _initAudioEngine();
  }

  void switchAccount(String? uid) {
    if (!mounted || uid == _uid) return;
    _generation++;
    _uid = uid;
    _playbackCountLoaded = false;
    _countThisPlay = false;
    if (state.hasActiveSession) unawaited(stop().catchError(_audioError));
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
      final count = prefs.getInt(counterKey(uid)) ?? 0;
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
        state.currentIndex != state.playlist.length - 1) {
      return;
    }
    _completionRecordedForPlaylist = true;
    final nextCount =
        (state.completedSurahCount + 1).clamp(0, freeSurahPlaybackLimit);
    state = state.copyWith(completedSurahCount: nextCount);
    try {
      final prefs =
          await SharedPreferences.getInstance().timeout(_controlTimeout);
      if (!mounted || _uid != uid || _currentUid() != uid) return;
      if (!await prefs
          .setInt(counterKey(uid), nextCount)
          .timeout(_controlTimeout)) {
        throw StateError('write');
      }
    } catch (e) {
      debugPrint('Recitation counter save: ${e.runtimeType}');
      if (mounted && uid == _uid) {
        state =
            state.copyWith(errorMessage: appText.couldNotCompleteThisActionTry);
      }
    }
  }

  Future<void> _initAudioEngine() async {
    _mediaChannel.setMethodCallHandler((call) async {
      if (!mounted) return false;
      switch (call.method) {
        case 'remotePlay':
          await resume();
          break;
        case 'remotePause':
          await pause();
          break;
        case 'remoteNext':
          await skipToNext();
          break;
        case 'remotePrev':
          await skipToPrevious();
          break;
        case 'remoteStop':
          await stop();
          break;
      }
      return true;
    });

    _playerStateSub = _player.playerStateStream.listen((pState) {
      if (!mounted) return;
      final playing = pState.playing;
      final proc = pState.processingState;

      if (proc == ProcessingState.completed) {
        if (state.hasActiveSession) {
          unawaited(_handlePlaybackCompleted().catchError(_audioError));
        }
        return;
      }

      state = state.copyWith(
        isPlaying: playing,
        isLoading: proc == ProcessingState.loading ||
            proc == ProcessingState.buffering,
      );
      _syncIosNowPlayingCenter();
    }, onError: _audioError);

    // Each ayah is a separate setUrl. just_audio reports source index 0 for
    // each URL, not its position in the surah. Only our playlist owns that index.
    _posSub = _player.positionStream.listen((pos) {
      if (mounted) state = state.copyWith(position: pos);
    }, onError: _audioError);

    _durSub = _player.durationStream.listen((dur) {
      if (mounted && dur != null) {
        state = state.copyWith(duration: dur);
        _syncIosNowPlayingCenter();
      }
    }, onError: _audioError);
  }

  void _audioError(Object error) {
    debugPrint('Recitation: ${error.runtimeType}');
    if (mounted) {
      state = state.copyWith(
          isPlaying: false,
          isLoading: false,
          errorMessage: appText.anInternetConnectionIsRequiredFor);
    }
  }

  Future<void> _handlePlaybackCompleted() async {
    if (state.repeatMode == QuranRepeatMode.ayah) {
      final revision = _trackRevision;
      await _player.seek(Duration.zero).timeout(_controlTimeout);
      if (!mounted || revision != _trackRevision) return;
      _beginPlayback(revision);
      return;
    }

    if (state.currentIndex + 1 < state.playlist.length) {
      await playAyahAtIndex(state.currentIndex + 1);
      return;
    }

    if (_finishing) return;
    _finishing = true;
    final revision = _trackRevision;
    final repeat = state.repeatMode == QuranRepeatMode.surah;
    final playlist = state.playlist;
    try {
      await _recordCompletedSurah();
      if (!mounted || revision != _trackRevision) return;
      // Never open a new ad from the background. A replay has to clear the
      // same gate, even when the previous playlist was unlocked by a reward.
      if (repeat && _uid != null && await startSurahPlaylist(playlist)) return;
      if (mounted && revision == _trackRevision) await stop();
    } finally {
      _finishing = false;
    }
  }

  Future<void> _ensureBackgroundSession() async {
    if (_sessionReady) return;
    try {
      final session = await AudioSession.instance.timeout(_controlTimeout);
      await session
          .configure(const AudioSessionConfiguration.music())
          .timeout(_controlTimeout);
      _sessionReady = await session.setActive(true).timeout(_controlTimeout);
    } catch (error) {
      debugPrint('Audio session: ${error.runtimeType}');
    }
  }

  Future<bool> startSurahPlaylist(
    List<LiveAyahItem> ayahs, {
    int startIndex = 0,
    Future<bool> Function()? requestReward,
  }) async {
    if (!mounted || ayahs.isEmpty || _startingPlaylist) return false;
    _startingPlaylist = true;
    final playlist = List<LiveAyahItem>.of(ayahs);
    final index = startIndex.clamp(0, playlist.length - 1);
    try {
      final generation = _generation;
      final uid = _uid;
      final hasPremium = await _isPremium();
      if (!mounted || generation != _generation) return false;
      bool current() =>
          mounted && generation == _generation && _currentUid() == uid;
      await ensurePlaybackCountLoaded();
      if (!current()) return false;
      final free = canStartPlaylist(
        uid: uid,
        isPremium: hasPremium,
        completedSurahCount: state.completedSurahCount,
      );
      if (!free) {
        if (requestReward == null) return false;
        if (_player.playing) await pause();
        if (!current() || !await requestReward() || !current()) return false;
      }
      _countThisPlay = free && !hasPremium && index == 0;
      _completionRecordedForPlaylist = false;
      state = state.copyWith(
        playlist: playlist,
        currentIndex: index,
        errorMessage: null,
      );
      await playAyahAtIndex(index);
      return mounted && state.hasActiveSession && state.errorMessage == null;
    } catch (e) {
      _audioError(e);
      return false;
    } finally {
      _startingPlaylist = false;
    }
  }

  Future<void> playAyahAtIndex(int index) async {
    if (!mounted || index < 0 || index >= state.playlist.length) return;
    final revision = ++_trackRevision;
    await _ensureBackgroundSession();
    if (!mounted || revision != _trackRevision) return;

    final ayah = state.playlist[index];
    state = state.copyWith(
      currentIndex: index,
      isLoading: true,
      errorMessage: null,
    );

    final primaryUrl = ayah.audioUrl.isNotEmpty
        ? ayah.audioUrl
        : 'https://cdn.islamic.network/quran/audio/128/ar.alafasy/${ayah.globalNumber}.mp3';

    // A skip or stop invalidates any pending URL load, including its fallback.
    for (final url in {
      primaryUrl,
      'https://cdn.islamic.network/quran/audio/64/ar.alafasy/${ayah.globalNumber}.mp3'
    }) {
      try {
        await _player.setUrl(url).timeout(const Duration(seconds: 20));
        if (!mounted || revision != _trackRevision) return;
        await _player.setSpeed(state.playbackSpeed).timeout(_controlTimeout);
        if (!mounted || revision != _trackRevision) return;
        // play() completes on pause or end, not when playback starts.
        _beginPlayback(revision);
        if (mounted && revision == _trackRevision) {
          await _syncIosNowPlayingCenter();
        }
        return;
      } catch (error) {
        if (!mounted || revision != _trackRevision) return;
        debugPrint('Audio source: ${error.runtimeType}');
      }
    }
    _audioError(StateError('Audio unavailable'));
  }

  // just_audio completes play() only after a pause or end, not at start.
  // Do not hold a native remote command open for the duration of the track.
  void _beginPlayback(int revision) {
    unawaited(_player.play().catchError((Object error) {
      if (mounted && _trackRevision == revision) _audioError(error);
    }));
  }

  Future<void> togglePlayPause() async {
    if (!state.hasActiveSession) return;
    if (_player.playing) {
      await pause();
    } else {
      await resume();
    }
  }

  Future<void> pause() async {
    await _player.pause();
    if (!mounted) return;
    state = state.copyWith(isPlaying: false);
    await _syncIosNowPlayingCenter();
  }

  Future<void> resume() async {
    await _ensureBackgroundSession();
    if (!mounted ||
        !state.hasActiveSession ||
        _finishing ||
        _player.processingState == ProcessingState.completed) {
      return;
    }
    _beginPlayback(_trackRevision);
    if (!mounted || !_player.playing) return;
    state = state.copyWith(isPlaying: true);
    await _syncIosNowPlayingCenter();
  }

  Future<void> skipToNext() async {
    if (state.currentIndex + 1 < state.playlist.length) {
      _countThisPlay = false;
      if (_player.hasNext) {
        await _player.seekToNext();
        _beginPlayback(_trackRevision);
      } else {
        await playAyahAtIndex(state.currentIndex + 1);
      }
    }
  }

  Future<void> skipToPrevious() async {
    if (state.currentIndex - 1 >= 0) {
      if (_player.hasPrevious) {
        await _player.seekToPrevious();
        _beginPlayback(_trackRevision);
      } else {
        await playAyahAtIndex(state.currentIndex - 1);
      }
    } else if (state.hasActiveSession) {
      await _player.seek(Duration.zero);
    }
  }

  Future<void> seekTo(Duration position) async {
    if (state.duration <= Duration.zero) return;
    final target = position < Duration.zero
        ? Duration.zero
        : (position > state.duration ? state.duration : position);
    if (target > state.position) _countThisPlay = false;
    await _player.seek(target);
  }

  Future<void> setPlaybackSpeed(double speed) async {
    final safeSpeed = speed.clamp(0.75, 1.5).toDouble();
    await _player.setSpeed(safeSpeed);
    if (!mounted) return;
    state = state.copyWith(playbackSpeed: safeSpeed);
  }

  void cycleRepeatMode() {
    final next = switch (state.repeatMode) {
      QuranRepeatMode.off => QuranRepeatMode.ayah,
      QuranRepeatMode.ayah => QuranRepeatMode.surah,
      QuranRepeatMode.surah => QuranRepeatMode.off,
    };
    state = state.copyWith(repeatMode: next);
  }

  void setSleepTimer(int? minutes) {
    _sleepTimer?.cancel();
    _sleepTimer = null;

    if (minutes == null || minutes <= 0) {
      state = state.copyWith(clearSleepTimer: true);
      return;
    }

    state = state.copyWith(sleepTimerMinutes: minutes);
    _sleepTimer = Timer(Duration(minutes: minutes), () {
      unawaited(stop().catchError(_audioError));
    });
  }

  Future<void> stop() async {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    final revision = ++_trackRevision;
    await _player.stop().timeout(_controlTimeout).catchError(_audioError);
    if (!mounted || revision != _trackRevision) return;
    state = QuranAudioPlaybackState(
      completedSurahCount: state.completedSurahCount,
    );
    try {
      await _mediaChannel
          .invokeMethod('clearNowPlaying')
          .timeout(_controlTimeout);
    } catch (error) {
      debugPrint('Audio session: ${error.runtimeType}');
    }
  }

  Future<void> _syncIosNowPlayingCenter() async {
    if (!mounted) return;
    final ayah = state.activeAyah;
    if (ayah == null) return;
    try {
      await _mediaChannel.invokeMethod('updateNowPlaying', {
        'title': appText.verseShort(
            ayah.surahNumber, ayah.surahName, ayah.numberInSurah),
        'artist': appText.misharyRashidAlAfasy,
        'album': appText.huzurHolyQuran,
        'arabic': ayah.arabicText,
        'isPlaying': _player.playing,
        'durationSeconds': state.duration.inSeconds > 0
            ? state.duration.inSeconds.toDouble()
            : 12.0,
        'elapsedSeconds': state.position.inSeconds.toDouble(),
      }).timeout(_controlTimeout);
    } catch (error) {
      debugPrint('Audio session: ${error.runtimeType}');
    }
  }

  @override
  void dispose() {
    _trackRevision++;
    _mediaChannel.setMethodCallHandler(null);
    _sleepTimer?.cancel();
    _playerStateSub?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    _player.dispose();
    super.dispose();
  }
}
