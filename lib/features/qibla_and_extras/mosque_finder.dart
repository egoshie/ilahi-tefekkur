import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import '../../core/services/prayer_service.dart';
import '../../l10n/geography.dart';
import '../../l10n/language.dart';

const _bridge = MethodChannel('com.ilahi.tefekkur/native_bridge');

class Mosque {
  final String name;
  final double distance, lat, lon;
  const Mosque(this.name, this.distance, this.lat, this.lon);

  static List<Mosque> closest(
      List raw, double lat, double lon, String language, String fallback) {
    final rows = <Mosque>[];
    for (final item in raw.whereType<Map>()) {
      final point = item['center'] is Map ? item['center'] as Map : item;
      final x = double.tryParse('${point["lat"]}'),
          y = double.tryParse('${point["lon"]}');
      if (x == null ||
          y == null ||
          !x.isFinite ||
          !y.isFinite ||
          x.abs() > 90 ||
          y.abs() > 180) {
        continue;
      }
      final distance = Geolocator.distanceBetween(lat, lon, x, y);
      if (distance > 5000) continue;
      final tags = item['tags'] is Map ? item['tags'] as Map : item;
      final name =
          (tags['name:$language'] ?? tags['name'] ?? fallback).toString();
      rows.add(Mosque(name, distance, x, y));
    }
    rows.sort((a, b) => a.distance.compareTo(b.distance));
    final result = <Mosque>[];
    for (final m in rows) {
      if (result.any((o) =>
          o.name == m.name &&
          Geolocator.distanceBetween(m.lat, m.lon, o.lat, o.lon) < 45)) {
        continue;
      }
      result.add(m);
      if (result.length == 12) break;
    }
    return result;
  }
}

class MosqueFinder extends StatefulWidget {
  const MosqueFinder({super.key});
  @override
  State<MosqueFinder> createState() => _MosqueFinderState();
}

class _MosqueFinderState extends State<MosqueFinder> {
  final client = http.Client();
  List<Mosque>? places;
  bool busy = false;
  String? failure;
  LocationResult? status;
  bool get apple => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void dispose() {
    client.close();
    super.dispose();
  }

  Future<void> _find() async {
    if (busy) return;
    final t = context.l10n;
    setState(() {
      busy = true;
      failure = null;
      places = null;
      status = null;
    });
    try {
      final result = await PrayerEngineNotifier.currentPosition();
      final pos = result.position;
      if (!mounted) return;
      if (pos == null) {
        status = result.status;
        failure = gpsMessage(result.status);
        return;
      }
      final lat = pos.latitude.toStringAsFixed(2),
          lon = pos.longitude.toStringAsFixed(2);
      final List raw;
      if (apple) {
        raw = await _bridge.invokeListMethod<dynamic>('nearbyMosques', {
              'lat': double.parse(lat),
              'lon': double.parse(lon),
              'query': t.mosque
            }).timeout(const Duration(seconds: 15)) ??
            [];
      } else {
        final query =
            '[out:json][timeout:10];nwr["amenity"="place_of_worship"]["religion"="muslim"](around:5900,$lat,$lon);out center;';
        final response = await client.get(
            Uri.https('overpass-api.de', '/api/interpreter', {'data': query}),
            headers: {
              'User-Agent': 'Huzur/18.3 (huzurapp@outlook.com)'
            }).timeout(const Duration(seconds: 15));
        if (response.statusCode != 200) throw const FormatException();
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        if (data['remark'] != null) throw const FormatException();
        raw = data['elements'] as List;
      }
      if (mounted) {
        places = Mosque.closest(
            raw, pos.latitude, pos.longitude, t.localeName, t.mosque);
      }
    } catch (e) {
      debugPrint('Map search: ${e.runtimeType}');
      failure = t.connectionFailedTryAgain;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _open([Mosque? entry]) async {
    final query = context.l10n.mosque;
    final target = '${entry?.lat},${entry?.lon}';
    final uri = apple
        ? Uri.https('maps.apple.com', '/',
            entry == null ? {'q': query} : {'daddr': target, 'dirflg': 'w'})
        : Uri.https(
            'www.google.com', entry == null ? '/maps/search/' : '/maps/dir/', {
            'api': '1',
            if (entry == null) 'query': query else 'destination': target
          });
    try {
      if (await _bridge
              .invokeMethod<bool>('openMaps', {'url': uri.toString()}) ==
          true) {
        return;
      }
    } catch (e) {
      debugPrint('Directions: ${e.runtimeType}');
    }
    if (mounted) {
      setState(() => failure = context.l10n.couldNotCompleteThisActionTry);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(apple ? t.locationApple : t.locationDisclosure,
          style: const TextStyle(height: 1.45, color: Colors.white70)),
      const SizedBox(height: 8),
      FilledButton.tonalIcon(
          onPressed: busy ? null : _find,
          icon: const Icon(Icons.travel_explore),
          label: Text(busy ? t.findingLocation : t.mosqueSearch)),
      if (busy) const LinearProgressIndicator(),
      if (failure != null) Text(failure!, textAlign: TextAlign.center),
      if (status == LocationResult.disabled || status == LocationResult.blocked)
        TextButton(
            onPressed: () => status == LocationResult.disabled
                ? Geolocator.openLocationSettings()
                : Geolocator.openAppSettings(),
            child: Text(t.openSettings)),
      if (places?.isEmpty == true) Text(t.noMosques),
      for (final m in places ?? <Mosque>[])
        ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(m.name),
            subtitle: Text('${m.distance.round()} m'),
            onTap: () => _open(m),
            trailing: Tooltip(
                message: t.directions,
                child: const Icon(Icons.directions_walk))),
      if (!apple && places != null)
        const Text('© OpenStreetMap contributors · ODbL'),
      TextButton.icon(
          onPressed: _open,
          icon: const Icon(Icons.map_outlined),
          label: Text(t.openMaps))
    ]);
  }
}
