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
  return QuranBackgroundAudioNotifier(
    isPremium: premiumNotifier.ensurePremiumAccess,
  );
});

class QuranBackgroundAudioNotifier
    extends StateNotifier<QuranAudioPlaybackState> {
  static const int freeSurahPlaybackLimit = 3;

  static bool canStartPlaylist({
    required bool isPremium,
    required int completedSurahCount,
    bool earnedReward = false,
  }) {
    return isPremium ||
        completedSurahCount < freeSurahPlaybackLimit ||
        earnedReward;
  }

  static const MethodChannel _mediaChannel =
      MethodChannel('com.ilahi.tefekkur/media');

  final Future<bool> Function() _isPremium;
  final AudioPlayer _player = AudioPlayer();
  Timer? _sleepTimer;
  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<int?>? _indexSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durSub;
  bool _sessionReady = false;
  bool _completionRecordedForPlaylist = false;
  bool _playbackCountLoaded = false;
  bool _startingPlaylist = false;
  int _trackRevision = 0;
  static const String _completedSurahsKey = 'huzur_completed_surah_plays_v1';

  QuranBackgroundAudioNotifier({
    Future<bool> Function()? isPremium,
  })  : _isPremium = isPremium ?? (() async => false),
        super(const QuranAudioPlaybackState()) {
    ensurePlaybackCountLoaded();
    _initAudioEngine();
  }

  Future<void> ensurePlaybackCountLoaded() async {
    if (_playbackCountLoaded) return;

    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    state = state.copyWith(
      completedSurahCount: prefs.getInt(_completedSurahsKey) ?? 0,
    );
    _playbackCountLoaded = true;
  }

  Future<void> _recordCompletedSurah() async {
    if (_completionRecordedForPlaylist || state.playlist.isEmpty) return;

    _completionRecordedForPlaylist = true;
    await ensurePlaybackCountLoaded();

    if (!mounted) return;
    final nextCount = state.completedSurahCount + 1;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_completedSurahsKey, nextCount);

    if (mounted) state = state.copyWith(completedSurahCount: nextCount);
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

    _indexSub = _player.currentIndexStream.listen((idx) {
      if (!mounted) return;
      if (idx != null && idx >= 0 && idx < state.playlist.length) {
        state = state.copyWith(
          currentIndex: idx,
        );
        _syncIosNowPlayingCenter();
      }
    }, onError: _audioError);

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
      await _player.seek(Duration.zero);
      await _player.play();
      return;
    }

    if (state.currentIndex + 1 < state.playlist.length) {
      await playAyahAtIndex(state.currentIndex + 1);
      return;
    }

    if (state.repeatMode == QuranRepeatMode.surah) {
      await playAyahAtIndex(0);
      return;
    }

    final revision = _trackRevision;
    await _recordCompletedSurah();
    if (mounted && revision == _trackRevision) await stop();
  }

  Future<void> _ensureBackgroundSession() async {
    if (_sessionReady) return;
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      await session.setActive(true);
      _sessionReady = true;
    } catch (error) {
      debugPrint('Audio session: ${error.runtimeType}');
    }
  }

  Future<bool> startSurahPlaylist(
    List<LiveAyahItem> ayahs, {
    int startIndex = 0,
    Future<bool> Function()? requestReward,
  }) async {
    if (ayahs.isEmpty || _startingPlaylist) return false;
    _startingPlaylist = true;
    final playlist = List<LiveAyahItem>.of(ayahs);
    final index = startIndex.clamp(0, playlist.length - 1);
    try {
      await ensurePlaybackCountLoaded();
      if (!mounted) return false;
      final hasPremium = await _isPremium();
      if (!mounted) return false;
      if (!canStartPlaylist(
        isPremium: hasPremium,
        completedSurahCount: state.completedSurahCount,
      )) {
        if (requestReward == null) return false;
        if (_player.playing) await pause();
        if (!mounted || !await requestReward() || !mounted) return false;
      }
      _completionRecordedForPlaylist = false;
      state = state.copyWith(
        playlist: playlist,
        currentIndex: index,
        errorMessage: null,
      );
    } finally {
      _startingPlaylist = false;
    }
    await playAyahAtIndex(index);
    return true;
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
        await _player.setSpeed(state.playbackSpeed);
        if (!mounted || revision != _trackRevision) return;
        await _player.play();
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
    if (!mounted || !state.hasActiveSession) return;
    await _player.play();
    if (!mounted || !_player.playing) return;
    state = state.copyWith(isPlaying: true);
    await _syncIosNowPlayingCenter();
  }

  Future<void> skipToNext() async {
    if (state.currentIndex + 1 < state.playlist.length) {
      if (_player.hasNext) {
        await _player.seekToNext();
        await _player.play();
      } else {
        await playAyahAtIndex(state.currentIndex + 1);
      }
    }
  }

  Future<void> skipToPrevious() async {
    if (state.currentIndex - 1 >= 0) {
      if (_player.hasPrevious) {
        await _player.seekToPrevious();
        await _player.play();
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
      stop();
    });
  }

  Future<void> stop() async {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    final revision = ++_trackRevision;
    await _player.stop();
    if (!mounted || revision != _trackRevision) return;
    state = QuranAudioPlaybackState(
      completedSurahCount: state.completedSurahCount,
    );
    try {
      await _mediaChannel.invokeMethod('clearNowPlaying');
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
      });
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
    _indexSub?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    _player.dispose();
    super.dispose();
  }
}
