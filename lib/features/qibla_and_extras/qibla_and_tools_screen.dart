import 'devotional_tools.dart';
import '../../l10n/geography.dart';
import '../../l10n/language.dart';
import "package:flutter/foundation.dart";
import "package:geolocator/geolocator.dart";
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:geomag/geomag.dart';
import '../../core/services/prayer_service.dart';
import '../../core/theme/glass_container.dart';

const String _kaabaSvg = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
  <path d="M7 17 32 5 57 17 32 29Z" fill="#302116"/>
  <path d="M7 17 32 29 32 58 7 46Z" fill="#100D0B"/>
  <path d="M32 29 57 17 57 46 32 58Z" fill="#211812"/>
  <path d="M7 22 32 34 57 22 57 27 32 39 7 27Z" fill="#D99A36"/>
  <path d="M7 29 32 41 32 44 7 32Z" fill="#A96B20"/>
  <path d="M32 41 57 29 57 32 32 44Z" fill="#E8B957"/>
  <path d="M12 35 27 42 27 54 12 47Z" fill="#1A1511"/>
  <path d="M17 38 23 41 23 49 17 46Z" fill="#D5A34D"/>
  <path d="M9 16 32 6 54 16 32 27Z"
        fill="none" stroke="#F0C46B" stroke-width="1.2" opacity=".8"/>
</svg>
''';

class QiblaAndToolsScreen extends ConsumerStatefulWidget {
  final VoidCallback? onDhikr;
  const QiblaAndToolsScreen({super.key, this.onDhikr});

  @override
  ConsumerState<QiblaAndToolsScreen> createState() =>
      _QiblaAndToolsScreenState();
}

const _gold = Color(0xffe7ca94);
const _jade = Color(0xffafc8e6);

double headingDelta(double to, double from) => (to - from + 180) % 360 - 180;

class CompassFilter {
  double? heading;
  bool aligned = false;
  bool unreliable = true;

  bool update(double sample, double? accuracy, double bearing) {
    if (!sample.isFinite) return false;
    final last = heading;
    final change = last == null ? 0.0 : headingDelta(sample, last);
    // Keep an unwrapped angle across north. Follow intentional turns faster.
    heading =
        last == null ? sample : last + change * (change.abs() > 16 ? .48 : .18);
    unreliable =
        accuracy == null || !accuracy.isFinite || accuracy < 0 || accuracy > 20;
    final wasAligned = aligned;
    aligned = !unreliable &&
        headingDelta(bearing, heading!).abs() <= (wasAligned ? 9 : 5);
    return !wasAligned && aligned;
  }
}

final compassStreamProvider =
    Provider.autoDispose<Stream<CompassEvent>?>((ref) {
  if (defaultTargetPlatform == TargetPlatform.iOS) {
    return const EventChannel('huzur/heading')
        .receiveBroadcastStream()
        .map((value) => CompassEvent.fromList((value as List).cast<double>()));
  }
  return FlutterCompass.events;
});

class _QiblaAndToolsScreenState extends ConsumerState<QiblaAndToolsScreen> {
  bool _locating = false;
  LocationResult? _result;

  Future<void> _locate() async {
    setState(() {
      _locating = true;
      _result = null;
    });
    final result =
        await ref.read(prayerEngineProvider.notifier).detectGpsLocation();
    if (mounted) {
      setState(() {
        _locating = false;
        _result = result;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final (city, bearing) = ref.watch(
        prayerEngineProvider.select((p) => (p.selectedCity, p.qiblaDirection)));
    final result = _result;
    return ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 34),
        children: [
          Text(context.l10n.qiblaCompass,
              style:
                  const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
          const SizedBox(height: 14),
          GlassContainer(
              goldAccentBorder: true,
              emeraldGlow: true,
              borderRadius: 32,
              padding: const EdgeInsets.all(16),
              child: _Dial(key: ObjectKey(city), city: city, bearing: bearing)),
          const SizedBox(height: 12),
          GlassContainer(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                Row(children: [
                  Icon(city.gps ? Icons.gps_fixed : Icons.location_city,
                      color: _jade),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(placeName(city.name),
                            style: const TextStyle(
                                fontSize: 17, fontWeight: FontWeight.bold)),
                        Text(
                            city.gps
                                ? context.l10n.savedGpsLocation
                                : context.l10n.selectedCity,
                            style: const TextStyle(color: Colors.white70))
                      ])),
                  IconButton(
                      tooltip: context.l10n.refreshLocation,
                      onPressed: _locating ? null : _locate,
                      icon: const Icon(Icons.my_location, color: _gold))
                ]),
                if (result != null)
                  Text(gpsMessage(result), textAlign: TextAlign.center),
                if (result == LocationResult.blocked ||
                    result == LocationResult.disabled)
                  TextButton(
                      onPressed: () async {
                        try {
                          final ok = await (result == LocationResult.blocked
                              ? Geolocator.openAppSettings()
                              : Geolocator.openLocationSettings());
                          if (ok) return;
                        } catch (e) {
                          debugPrint('Location settings: ${e.runtimeType}');
                        }
                        if (mounted) {
                          setState(() => _result = LocationResult.unavailable);
                        }
                      },
                      child: Text(context.l10n.openSettings)),
                const Divider(color: Colors.white12),
                TextButton.icon(
                    onPressed: _locating ? null : _locate,
                    icon: const Icon(Icons.refresh),
                    label: Text(_locating
                        ? context.l10n.findingLocation
                        : context.l10n.refreshViaGps)),
                Text(context.l10n.tapTheLocationOnTheHome,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: Colors.white60))
              ])),
          DevotionalTools(onDhikr: widget.onDhikr),
        ]);
  }
}

class _Dial extends ConsumerStatefulWidget {
  final CityPreset city;
  final double bearing;
  const _Dial({super.key, required this.city, required this.bearing});
  @override
  ConsumerState<_Dial> createState() => _DialState();
}

class _DialState extends ConsumerState<_Dial> with WidgetsBindingObserver {
  StreamSubscription<CompassEvent>? _sub;
  Timer? _watch;
  CompassFilter _filter = CompassFilter();
  bool _failed = false, _active = false, _foreground = true;
  double _dec = 0;
  bool _declinationValid = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    try {
      _dec = GeoMag()
          .calculate(
              widget.city.latitude, widget.city.longitude, 0, DateTime.now())
          .dec;
      if (!_dec.isFinite) throw const FormatException();
    } catch (_) {
      _declinationValid = false;
      _dec = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active = TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
    if (mounted) setState(() {});
  }

  void _stop() {
    _watch?.cancel();
    _sub?.cancel();
    _sub = null;
    _filter = CompassFilter();
  }

  void _fail() {
    if (!mounted || _failed) return;
    setState(() {
      _failed = true;
      _filter = CompassFilter();
    });
  }

  void _sync() {
    if (!_active || !_foreground) {
      _stop();
      return;
    }
    if (_sub != null) return;
    _failed = false;
    final events = ref.read(compassStreamProvider);
    if (events == null) {
      _failed = true;
      return;
    }
    _watch = Timer(const Duration(seconds: 6), _fail);
    _sub = events.listen((event) {
      if (!mounted) return;
      final value = event.heading;
      if (value == null || !value.isFinite) {
        _fail();
        return;
      }
      _watch?.cancel();
      final feedback = _filter.update(value + _dec,
          _declinationValid ? event.accuracy : null, widget.bearing);
      if (feedback) unawaited(HapticFeedback.mediumImpact());
      setState(() => _failed = false);
    }, onDone: _fail, onError: (Object error) => _fail());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final heading = _filter.heading;
    final delta = headingDelta(widget.bearing, heading ?? 0);
    final color = _filter.aligned ? _gold : _jade;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Column(children: [
      Text(context.l10n.kaabaBearing(widget.bearing.toStringAsFixed(1)),
          style: const TextStyle(
              fontSize: 17, color: _gold, fontWeight: FontWeight.w700)),
      const SizedBox(height: 16),
      ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: AspectRatio(
              aspectRatio: 1,
              child: RepaintBoundary(
                  child: TweenAnimationBuilder<double>(
                      tween: Tween(end: heading ?? 0),
                      duration: Duration(milliseconds: reduced ? 0 : 95),
                      curve: Curves.easeOut,
                      builder: (context, angle, child) => CustomPaint(
                          painter: _CompassPainter(
                              angle, widget.bearing, _filter.aligned),
                          child: Stack(alignment: Alignment.center, children: [
                            Align(
                                alignment: Alignment.topCenter,
                                child: Icon(Icons.arrow_drop_down_rounded,
                                    color: color, size: 32)),
                            Transform.rotate(
                                angle: (widget.bearing - angle) * math.pi / 180,
                                child: FractionallySizedBox(
                                    heightFactor: .95,
                                    child: Align(
                                        alignment: Alignment.topCenter,
                                        child: Transform.rotate(
                                            angle: (angle - widget.bearing) *
                                                math.pi /
                                                180,
                                            child: SvgPicture.string(_kaabaSvg,
                                                width: 30))))),
                            FractionallySizedBox(
                                widthFactor: .38,
                                child: FittedBox(
                                    child: Text(
                                        heading == null
                                            ? '—'
                                            : '${(angle.round() % 360)}°',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            color: color,
                                            fontSize: 40)))),
                          ])))))),
      const SizedBox(height: 12),
      Text(
          _failed
              ? context.l10n.compassUnavailableUseTheBearingMeasured
              : heading == null
                  ? context.l10n.startingCompass
                  : _filter.unreliable
                      ? context.l10n.calibrationNeededMoveAwayFromMetal
                      : _filter.aligned
                          ? context.l10n.facingTheQibla
                          : delta > 0
                              ? context.l10n.turnRight(delta.abs().round())
                              : context.l10n.turnLeft(delta.abs().round()),
          textAlign: TextAlign.center,
          style: TextStyle(
              color: color, fontWeight: FontWeight.w700, fontSize: 16)),
      if (_failed)
        TextButton(
            onPressed: () {
              _stop();
              setState(_sync);
            },
            child: Text(context.l10n.tryAgain))
      else if (heading != null && !_filter.unreliable)
        Text(context.l10n.holdYourPhoneFlat,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white60))
    ]);
  }
}

class _CompassPainter extends CustomPainter {
  final double heading, bearing;
  final bool aligned;
  _CompassPainter(this.heading, this.bearing, this.aligned);
  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2 - 4;
    canvas.translate(size.width / 2, size.height / 2);
    final ink = Paint()..strokeCap = StrokeCap.round;
    final hue = aligned ? _gold : _jade;
    if (aligned) {
      canvas.drawCircle(
          Offset.zero,
          r,
          Paint()
            ..color = const Color(0x77ffc55c)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 15));
    }
    canvas.drawCircle(
        Offset.zero,
        r,
        Paint()
          ..shader = RadialGradient(colors: [
            const Color(0xff28364b),
            const Color(0xff0b111c),
            hue.withValues(alpha: .23)
          ], stops: const [
            0,
            .86,
            1
          ]).createShader(Rect.fromCircle(center: Offset.zero, radius: r)));
    for (final f in [1, .76, .48, .44]) {
      canvas.drawCircle(
          Offset.zero,
          r * f,
          ink
            ..style = PaintingStyle.stroke
            ..color = hue.withValues(alpha: f == 1 ? 0.8 : .28)
            ..strokeWidth = f == 1 ? 1.6 : .8);
    }
    for (int i = 0; i < 120; i++) {
      final a = (i * 3 - heading) * math.pi / 180;
      final n = Offset(math.sin(a), -math.cos(a));
      final major = i % 10 == 0;
      canvas.drawLine(
          n * r * .95,
          n * r * (major ? 0.84 : .91),
          ink
            ..color = major ? _gold : Colors.white38
            ..strokeWidth = major ? 2 : 1);
      if (major) {
        final t = TextPainter(
            text: TextSpan(
                text: i % 30 == 0
                    ? [
                        appText.north,
                        appText.east,
                        appText.south,
                        appText.west
                      ][i ~/ 30]
                    : '${i * 3}',
                style: TextStyle(
                    color: i % 30 == 0 ? _gold : Colors.white60,
                    fontSize: r * (i % 30 == 0 ? 0.105 : .073),
                    fontWeight: FontWeight.w700)),
            textDirection: TextDirection.ltr)
          ..layout();
        t.paint(canvas, n * r * .68 - Offset(t.width, t.height) / 2);
        t.dispose();
      }
    }
    canvas.rotate((bearing - heading) * math.pi / 180);
    canvas.drawLine(
        Offset(0, -.25 * r),
        Offset(0, -.47 * r),
        ink
          ..color = _gold
          ..strokeWidth = 3);
  }

  @override
  bool shouldRepaint(_CompassPainter old) =>
      old.heading != heading ||
      old.bearing != bearing ||
      old.aligned != aligned;
}
