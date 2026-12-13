import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

final huzurThemeModeProvider =
    StateNotifierProvider<HuzurThemeModeNotifier, ThemeMode>((ref) {
  return HuzurThemeModeNotifier();
});

class HuzurThemeModeNotifier extends StateNotifier<ThemeMode> {
  static const String _storageKey = 'huzur_theme_mode_v1';

  HuzurThemeModeNotifier() : super(ThemeMode.dark) {
    _restore();
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || _chosen) return;
      final saved = prefs.getString(_storageKey);
      for (final mode in ThemeMode.values) {
        if (mode.name == saved) {
          state = mode;
          break;
        }
      }
    } catch (error) {
      debugPrint('Local storage: ${error.runtimeType}');
    }
  }

  bool _chosen = false;
  Future<void> setMode(ThemeMode mode) async {
    _chosen = true;
    state = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, mode.name);
  }
}
