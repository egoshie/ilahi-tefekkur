import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'generated/app_localizations.dart';

export 'generated/app_localizations.dart';

const languages = {'tr': 'Türkçe', 'en': 'English', 'ar': 'العربية'};

// Services that prepare notifications and messages have no BuildContext.
// Read the current catalog at delivery time, never at provider construction.
final _turkish = lookupAppLocalizations(const Locale('tr'));
AppLocalizations _active = _turkish;
AppLocalizations get appText => _active;

extension LocalizedContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this) ?? _turkish;
}

final languageProvider = StateNotifierProvider<LanguageNotifier, Locale>(
    (ref) => LanguageNotifier());

class LanguageNotifier extends StateNotifier<Locale> {
  static const preference = 'huzur_locale';
  int _revision = 0;
  LanguageNotifier() : super(const Locale('tr')) {
    _active = _turkish;
    _restore();
  }
  void _apply(String code) {
    final locale = Locale(code);
    _active = lookupAppLocalizations(locale);
    state = locale;
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(preference);
      if (mounted &&
          _revision == 0 &&
          saved != null &&
          languages.containsKey(saved)) {
        _apply(saved);
      }
    } catch (e) {
      debugPrint('Language restore: ${e.runtimeType}');
    }
  }

  Future<bool> select(String code) async {
    if (!languages.containsKey(code)) return false;
    final revision = ++_revision;
    _apply(code);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || revision != _revision) return true;
      return await prefs.setString(preference, code);
    } catch (e) {
      debugPrint('Language save: ${e.runtimeType}');
      return false;
    }
  }
}

class LanguageSelector extends ConsumerWidget {
  const LanguageSelector({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: DropdownButtonFormField<String>(
          key: ValueKey(ref.watch(languageProvider)),
          decoration: InputDecoration(
              prefixIcon: const Icon(Icons.language),
              labelText: context.l10n.language,
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(18))),
          isExpanded: true,
          initialValue: ref.watch(languageProvider).languageCode,
          items: [
            for (final entry in languages.entries)
              DropdownMenuItem(value: entry.key, child: Text(entry.value))
          ],
          onChanged: (code) async {
            if (code == null) return;
            final success =
                await ref.read(languageProvider.notifier).select(code);
            if (!success && context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(context.l10n.languageError)));
            }
          },
        ));
  }
}

String localizedPrayer(String name) =>
    {
      _turkish.fajr: appText.fajr,
      _turkish.sunriseShort: appText.sunriseShort,
      _turkish.dhuhr: appText.dhuhr,
      _turkish.asr: appText.asr,
      _turkish.maghrib: appText.maghrib,
      _turkish.isha: appText.isha
    }[name] ??
    name;
List<String> maqams(AppLocalizations t) =>
    [t.saba, t.hijaz, t.rast, t.ushshaq, t.nahawand];
String localizedMaqam(String name) {
  final index = maqams(_turkish).indexOf(name);
  return index < 0 ? name : maqams(appText)[index];
}

String storedMaqam(String label) =>
    maqams(_turkish)[maqams(appText).indexOf(label)];
