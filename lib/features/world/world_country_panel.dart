import '../../core/theme/crystal_ink.dart';
import '../../l10n/geography.dart';
import '../../l10n/language.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/huzur_api_service.dart';
import '../../core/services/app_startup_service.dart';
import '../../core/services/user_progress_service.dart';

class WorldCountryPanel extends StatefulWidget {
  // Parse before building the dropdown. Flutter requires one item per value.
  static List<Map<String, dynamic>> countries(Object? data,
      {bool ranked = false}) {
    if (data is! List) throw const FormatException();
    final rows = <String, Map<String, dynamic>>{};
    for (final item in data) {
      if (item is! Map || item['country_code'] is! String) {
        throw const FormatException();
      }
      final code = (item['country_code'] as String).trim().toUpperCase();
      if (!RegExp(r'^[A-Z]{2}$').hasMatch(code)) throw const FormatException();
      rows.putIfAbsent(
          code,
          () => {
                'country_code': code,
                'country_name': item['country_name'] is String
                    ? item['country_name']
                    : code,
                if (ranked) 'total_count': count(item['total_count']),
              });
    }
    return rows.values.toList();
  }

  static int count(Object? raw) {
    final n = int.tryParse(raw?.toString() ?? '');
    if (n == null || n < 0) throw const FormatException();
    return n;
  }

  final int refreshToken;

  const WorldCountryPanel({
    super.key,
    this.refreshToken = 0,
  });

  @override
  State<WorldCountryPanel> createState() => _WorldCountryPanelState();
}

class _WorldCountryPanelState extends State<WorldCountryPanel> {
  static const _gold = CrystalInk.champagne;
  static const _turquoise = CrystalInk.blue;
  static const _panel = CrystalInk.slate;
  static const _countryKey = 'huzur_world_country_code';

  final HuzurApiService _api = HuzurApiService();

  List<Map<String, dynamic>> _countries = [];
  List<Map<String, dynamic>> _ranking = [];

  String _selectedCode = 'TR';
  int _totalCount = 0;
  bool _loading = true;
  String? _error;
  int _loadGeneration = 0;
  bool _saving = false;
  static const _localLimit = Duration(seconds: 6);

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void didUpdateWidget(covariant WorldCountryPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshToken != oldWidget.refreshToken) {
      unawaited(_loadData());
    }
  }

  Future<void> _loadData() async {
    final generation = ++_loadGeneration;
    try {
      final prefs = await SharedPreferences.getInstance().timeout(_localLimit);

      final results = await Future.wait([
        _api.getCountries(),
        _api.getWorldRanking(dayKey: huzurIstanbulDayKey()),
      ]).timeout(const Duration(seconds: 18));

      final countryResponse = results[0];
      final rankingResponse = results[1];

      final countries =
          WorldCountryPanel.countries(countryResponse['countries']);
      final ranking = WorldCountryPanel.countries(rankingResponse['countries'],
          ranked: true);
      final total = WorldCountryPanel.count(rankingResponse['total_count']);
      if (countries.isEmpty) throw const FormatException();

      if (!mounted || generation != _loadGeneration) return;

      final savedCode = prefs.getString(_countryKey) ?? 'TR';
      final availableCodes = countries
          .map((item) => item['country_code']?.toString())
          .whereType<String>()
          .toSet();

      setState(() {
        _countries = countries;
        _ranking = ranking;
        _selectedCode = availableCodes.contains(savedCode) ? savedCode : 'TR';
        _totalCount = total;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _error = appText.worldDataUnavailable;
        _loading = false;
      });
      debugPrint('Huzur World yükleme hatası: ${error.runtimeType}');
    }
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    await _loadData();
  }

  Future<void> _selectCountry(String code) async {
    if (_saving) return;
    final uid = AppStartupService.currentUid;
    setState(() => _saving = true);
    try {
      final prefs = await SharedPreferences.getInstance().timeout(_localLimit);
      if (!mounted || uid != AppStartupService.currentUid) return;
      if (!await prefs.setString(_countryKey, code).timeout(_localLimit)) {
        throw StateError('Country preference');
      }
      if (!mounted || uid != AppStartupService.currentUid) return;
      setState(() => _selectedCode = code);
      if (uid != null) await _api.updateMyCountry(code, expectedUid: uid);
    } catch (error) {
      debugPrint('World country: ${error.runtimeType}');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(context.l10n.couldNotCompleteThisActionTry)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _countryName(String code) {
    for (final country in _countries) {
      if (country['country_code']?.toString() == code) {
        return regionName(code, country['country_name']?.toString() ?? code);
      }
    }
    return code;
  }

  @override
  void dispose() {
    _api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final validCodes = _countries
        .map((item) => item['country_code']?.toString())
        .whereType<String>()
        .toSet();

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(23),
        border: Border.all(color: _gold.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  context.l10n.huzurWorldRanking,
                  style: const TextStyle(
                    color: _gold,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
              IconButton(
                onPressed: _loading ? null : _refresh,
                tooltip: context.l10n.refresh,
                icon: const Icon(Icons.refresh_rounded, color: _turquoise),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            context.l10n.dhikrWorldwideToday,
            style: const TextStyle(
              color: Colors.white54,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            _totalCount.toString(),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 32,
              fontWeight: FontWeight.w800,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const Divider(color: Colors.white12, height: 26),
          Text(
            context.l10n.yourCountry,
            style: const TextStyle(
              color: _gold,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue:
                validCodes.contains(_selectedCode) ? _selectedCode : null,
            isExpanded: true,
            dropdownColor: CrystalInk.slate,
            style: const TextStyle(color: Colors.white, fontSize: 14),
            decoration: InputDecoration(
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.045),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 13,
                vertical: 5,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(13),
                borderSide: const BorderSide(color: Colors.white12),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(13),
                borderSide: const BorderSide(color: _gold),
              ),
            ),
            hint: Text(
              context.l10n.selectCountry,
              style: const TextStyle(color: Colors.white54),
            ),
            items: _countries.map((country) {
              final code = country['country_code'].toString();
              final name = regionName(code, country['country_name'].toString());

              return DropdownMenuItem<String>(
                value: code,
                child: Text('$name ($code)',
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              );
            }).toList(),
            onChanged: _loading || _saving
                ? null
                : (code) {
                    if (code != null) unawaited(_selectCountry(code));
                  },
          ),
          const SizedBox(height: 20),
          Text(
            context.l10n.todaySCountryRanking,
            style: const TextStyle(
              color: _gold,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 10),
          if (_loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: CircularProgressIndicator(color: _gold),
              ),
            )
          else if (_error != null)
            Column(
              children: [
                Text(
                  _error!,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                TextButton(
                  onPressed: _refresh,
                  child: Text(
                    context.l10n.tryAgain,
                    style: const TextStyle(color: _gold),
                  ),
                ),
              ],
            )
          else if (_ranking.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 15),
              child: Text(
                context.l10n.noDhikrRecordedInTodayS,
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
            )
          else
            ..._ranking.take(10).toList().asMap().entries.map((entry) {
              final index = entry.key;
              final item = entry.value;
              final code = item['country_code']?.toString() ?? '';
              final count = item['total_count'] as int;

              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    SizedBox(
                      width: 27,
                      child: Text(
                        '${index + 1}.',
                        style: TextStyle(
                          color: index == 0 ? _gold : Colors.white54,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        '${_countryName(code)} ($code)',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Flexible(
                        child: Text(
                      count.toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        color: _turquoise,
                        fontWeight: FontWeight.w800,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    )),
                  ],
                ),
              );
            }),
          const SizedBox(height: 5),
          Text(
            context.l10n.rankingsUpdateDailyFromTheServer,
            style: const TextStyle(color: Colors.white38, fontSize: 10),
          ),
        ],
      ),
    );
  }
}
