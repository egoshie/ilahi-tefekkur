import 'dart:async';
import 'dart:convert';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

class AmbianceMixProfile {
  final String name;
  final Map<String, double> volumes;
  final List<String> activeChannels;

  const AmbianceMixProfile({
    required this.name,
    required this.volumes,
    required this.activeChannels,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'volumes': volumes,
        'activeChannels': activeChannels,
      };

  factory AmbianceMixProfile.fromJson(Map<String, dynamic> json) {
    final rawVolumes = json['volumes'];
    final volumes = <String, double>{};
    if (rawVolumes is Map) {
      for (final entry in rawVolumes.entries) {
        if (entry.key is String && entry.value is num) {
          volumes[entry.key as String] =
              (entry.value as num).toDouble().clamp(0.0, 1.0).toDouble();
        }
      }
    }
    final rawActive = json['activeChannels'];
    final active =
        rawActive is List ? rawActive.whereType<String>().toList() : <String>[];
    return AmbianceMixProfile(
      name: (json['name'] ?? '').toString(),
      volumes: volumes,
      activeChannels: active,
    );
  }
}

class AmbianceChannel {
  final String id;
  final String title;
  final String subtitle;
  final String assetPath;
  final bool isPlaying;
  final double volume;

  const AmbianceChannel({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.assetPath,
    this.isPlaying = false,
    this.volume = 0.70,
  });

  AmbianceChannel copyWith({bool? isPlaying, double? volume}) {
    return AmbianceChannel(
      id: id,
      title: title,
      subtitle: subtitle,
      assetPath: assetPath,
      isPlaying: isPlaying ?? this.isPlaying,
      volume: volume ?? this.volume,
    );
  }
}

final ambianceMixerProvider =
    StateNotifierProvider<AmbianceMixerNotifier, List<AmbianceChannel>>((ref) {
  return AmbianceMixerNotifier();
});

class AmbianceMixerNotifier extends StateNotifier<List<AmbianceChannel>> {
  static const String _profilesKey = 'huzur_ambiance_profiles_v1';
  final Map<String, AudioPlayer> _players = {};
  bool _sessionConfigured = false;

  AmbianceMixerNotifier()
      : super(const [
          AmbianceChannel(
            id: 'ney',
            title: 'Ney Dinletisi',
            subtitle: 'Geleneksel ney ezgileriyle dingin bir atmosfer',
            assetPath: 'assets/audio/ney.wav',
          ),
          AmbianceChannel(
            id: 'rain',
            title: 'Seher Yağmuru',
            subtitle: 'Yumuşak yağmur damlası dokusu',
            assetPath: 'assets/audio/rain.wav',
          ),
          AmbianceChannel(
            id: 'water',
            title: 'Dingin Su Akışı',
            subtitle: 'Su dalgası ve kubbe rezonansı',
            assetPath: 'assets/audio/water.wav',
          ),
          AmbianceChannel(
            id: 'wind',
            title: 'Gece Esintisi',
            subtitle: 'Hafif ufuk rüzgarı',
            assetPath: 'assets/audio/wind.wav',
          ),
        ]);

  void _startPlayer(AudioPlayer player) {
    // just_audio.play() completes when playback ends; don't block the control UI.
    unawaited(
      player.play().catchError((Object error, StackTrace stackTrace) {
        debugPrint('Huzur ambiyans oynatma hatası: $error');
        debugPrintStack(stackTrace: stackTrace);
      }),
    );
  }

  Future<void> _ensureAudioSession() async {
    if (_sessionConfigured) return;
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    _sessionConfigured = true;
  }

  Future<void> toggleChannel(String id) async {
    await _ensureAudioSession();
    final index = state.indexWhere((c) => c.id == id);
    if (index == -1) return;
    final channel = state[index];

    if (channel.isPlaying) {
      await _players[id]?.stop();
      state = [
        for (final c in state)
          if (c.id == id) c.copyWith(isPlaying: false) else c,
      ];
    } else {
      final player = _players.putIfAbsent(id, () => AudioPlayer());
      await player.setAsset(channel.assetPath);
      await player.setLoopMode(LoopMode.one);
      await player.setVolume(channel.volume);
      state = [
        for (final c in state)
          if (c.id == id) c.copyWith(isPlaying: true) else c,
      ];
      _startPlayer(player);
    }
  }

  Future<void> setVolume(String id, double vol) async {
    final clamped = vol.clamp(0.0, 1.0).toDouble();
    await _players[id]?.setVolume(clamped);
    state = [
      for (final c in state)
        if (c.id == id) c.copyWith(volume: clamped) else c,
    ];
  }

  Future<List<AmbianceMixProfile>> getProfiles() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_profilesKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((item) => AmbianceMixProfile.fromJson(
                Map<String, dynamic>.from(item),
              ))
          .where((profile) => profile.name.trim().isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveProfile(String rawName) async {
    final name = rawName.trim();
    if (name.isEmpty || name.length > 24) {
      throw ArgumentError('Profil adı 1-24 karakter olmalı.');
    }
    final prefs = await SharedPreferences.getInstance();
    final profiles = await getProfiles();
    final profile = AmbianceMixProfile(
      name: name,
      volumes: {for (final channel in state) channel.id: channel.volume},
      activeChannels: state
          .where((channel) => channel.isPlaying)
          .map((channel) => channel.id)
          .toList(),
    );
    final next = [
      for (final current in profiles)
        if (current.name.toLowerCase() != name.toLowerCase()) current,
      profile,
    ];
    await prefs.setString(
      _profilesKey,
      jsonEncode(next.map((item) => item.toJson()).toList()),
    );
  }

  Future<void> loadProfile(String name) async {
    final profiles = await getProfiles();
    AmbianceMixProfile? profile;
    for (final item in profiles) {
      if (item.name.toLowerCase() == name.toLowerCase()) {
        profile = item;
        break;
      }
    }
    if (profile == null) throw StateError('Ambiyans profili bulunamadı.');
    await _ensureAudioSession();

    for (final channel in List<AmbianceChannel>.from(state)) {
      final shouldPlay = profile.activeChannels.contains(channel.id);
      final volume = (profile.volumes[channel.id] ?? channel.volume)
          .clamp(0.0, 1.0)
          .toDouble();
      final player = _players[channel.id];
      if (shouldPlay) {
        final activePlayer = player ??
            _players.putIfAbsent(
              channel.id,
              () => AudioPlayer(),
            );
        await activePlayer.setAsset(channel.assetPath);
        await activePlayer.setLoopMode(LoopMode.one);
        await activePlayer.setVolume(volume);
        _startPlayer(activePlayer);
      } else {
        await player?.stop();
      }
      state = [
        for (final current in state)
          if (current.id == channel.id)
            current.copyWith(isPlaying: shouldPlay, volume: volume)
          else
            current,
      ];
    }
  }

  Future<void> deleteProfile(String name) async {
    final prefs = await SharedPreferences.getInstance();
    final profiles = await getProfiles();
    final next = profiles
        .where((profile) => profile.name.toLowerCase() != name.toLowerCase())
        .toList();
    await prefs.setString(
      _profilesKey,
      jsonEncode(next.map((item) => item.toJson()).toList()),
    );
  }

  Future<void> stopAll() async {
    for (final p in _players.values) {
      await p.stop();
    }
    state = [
      for (final c in state) c.copyWith(isPlaying: false),
    ];
  }

  @override
  void dispose() {
    for (final p in _players.values) {
      p.dispose();
    }
    super.dispose();
  }
}
