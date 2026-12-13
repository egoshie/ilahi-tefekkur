import '../../l10n/language.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _rad = math.pi / 180;
const _gold = Color(0xffffd88c);
const _mint = Color(0xff72f5dd);

class EarthPoint {
  final double lat, lon;
  const EarthPoint(this.lat, this.lon);
  static const kaaba = EarthPoint(21.4225, 39.8262);

  double angleTo(EarthPoint other) {
    final a = math.pow(math.sin((other.lat - lat) * _rad / 2), 2) +
        math.cos(lat * _rad) *
            math.cos(other.lat * _rad) *
            math.pow(math.sin((other.lon - lon) * _rad / 2), 2);
    return 2 * math.asin(math.sqrt(a.clamp(0, 1)));
  }

  double get distanceKm => 6371.0088 * angleTo(kaaba);

  // Direct spherical geodesic, including coincident and antipodal points.
  EarthPoint towards(EarthPoint other, double fraction) {
    if (fraction == 0) return this;
    if (fraction == 1) return other;
    final a = lat * _rad, b = other.lat * _rad, d = (other.lon - lon) * _rad;
    final arc = angleTo(other) * fraction;
    final course = math.atan2(math.sin(d) * math.cos(b),
        math.cos(a) * math.sin(b) - math.sin(a) * math.cos(b) * math.cos(d));
    final y = math.asin((math.sin(a) * math.cos(arc) +
            math.cos(a) * math.sin(arc) * math.cos(course))
        .clamp(-1, 1));
    final x = math.atan2(math.sin(course) * math.sin(arc) * math.cos(a),
        math.cos(arc) - math.sin(a) * math.sin(y));
    return EarthPoint(y / _rad, lon + x / _rad);
  }
}

class EarthView extends StatefulWidget {
  final EarthPoint origin;
  const EarthView({super.key, required this.origin});
  @override
  State<EarthView> createState() => _EarthViewState();
}

class _EarthViewState extends State<EarthView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 740))
    ..addListener(_advance);
  ui.FragmentShader? _shader;
  ui.Image? _texture;
  bool _error = false;
  late EarthPoint _center = widget.origin.towards(EarthPoint.kaaba, .5);
  late EarthPoint _start, _end;
  double _zoom = 1, _startZoom = 1, _targetZoom = 1, _pinch = 1;
  late List<EarthPoint> _path = _route();
  List<EarthPoint> _route() =>
      List.generate(97, (i) => widget.origin.towards(EarthPoint.kaaba, i / 96));

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(EarthView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.origin.lat != oldWidget.origin.lat ||
        widget.origin.lon != oldWidget.origin.lon) {
      _path = _route();
      _motion.stop();
      _center = _path[48];
      _zoom = 1;
    }
  }

  Future<void> _load() async {
    try {
      final program = await ui.FragmentProgram.fromAsset('shaders/earth.frag');
      final bytes = await rootBundle.load('assets/world/earth.jpg');
      final codec = await ui.instantiateImageCodec(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          targetWidth: 2048);
      try {
        final image = (await codec.getNextFrame()).image;
        if (!mounted) {
          image.dispose();
          return;
        }
        _texture = image;
        setState(() =>
            _shader = program.fragmentShader()..setImageSampler(0, image));
      } finally {
        codec.dispose();
      }
    } catch (e) {
      debugPrint('Earth texture: $e');
      if (mounted) setState(() => _error = true);
    }
  }

  void _advance() {
    final f = Curves.easeOutCubic.transform(_motion.value);
    setState(() {
      _center = EarthPoint(ui.lerpDouble(_start.lat, _end.lat, f)!,
          ui.lerpDouble(_start.lon, _end.lon, f)!);
      _zoom = ui.lerpDouble(_startZoom, _targetZoom, f)!;
    });
  }

  void _fly(EarthPoint point, double zoom) {
    _start = _center;
    _end = EarthPoint(point.lat.clamp(-90, 90),
        _center.lon + (point.lon - _center.lon + 180) % 360 - 180);
    _startZoom = _zoom;
    _targetZoom = zoom.clamp(.8, 3.5);
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.stop();
      setState(() {
        _center = _end;
        _zoom = _targetZoom;
      });
    } else {
      _motion.forward(from: 0);
    }
  }

  EarthPoint _move(Offset delta, double size) {
    final d = 130 / size / _zoom;
    return EarthPoint((_center.lat + delta.dy * d).clamp(-90, 90),
        (_center.lon - delta.dx * d) % 360);
  }

  @override
  void dispose() {
    _motion.dispose();
    _shader?.dispose();
    _texture?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      AspectRatio(
          aspectRatio: 1,
          child: LayoutBuilder(builder: (context, box) {
            return Stack(fit: StackFit.expand, children: [
              GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onDoubleTap: () => _fly(_path[48], 1),
                  onScaleStart: (_) {
                    _motion.stop();
                    _pinch = _zoom;
                  },
                  onScaleUpdate: (d) => setState(() {
                        if (d.pointerCount > 1) {
                          _zoom = (_pinch * d.scale).clamp(.8, 3.5);
                        }
                        _center = _move(d.focalPointDelta, box.maxWidth);
                      }),
                  onScaleEnd: (d) {
                    final v = d.velocity.pixelsPerSecond;
                    if (v.distance > 40 &&
                        !MediaQuery.disableAnimationsOf(context)) {
                      _fly(_move(v * .22, box.maxWidth), _zoom);
                    }
                  },
                  child: ClipRect(
                      child: RepaintBoundary(
                          child: CustomPaint(
                              painter: _EarthPainter(
                                  _shader, _center, _zoom, _path))))),
              if (_shader == null)
                Center(
                    child: _error
                        ? TextButton(
                            onPressed: () {
                              setState(() => _error = false);
                              _load();
                            },
                            child: Text(context.l10n.tryAgain))
                        : const CircularProgressIndicator()),
              Align(
                  alignment: AlignmentDirectional.bottomEnd,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    IconButton.filledTonal(
                        tooltip: context.l10n.zoomIn,
                        onPressed: () => _fly(_center, _zoom * 1.3),
                        icon: const Icon(Icons.add)),
                    IconButton.filledTonal(
                        tooltip: context.l10n.zoomOut,
                        onPressed: () => _fly(_center, _zoom / 1.3),
                        icon: const Icon(Icons.remove)),
                  ]))
            ]);
          })),
      Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
        TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: _gold),
            onPressed: () => _fly(EarthPoint.kaaba, 1.5),
            icon: const Icon(Icons.mosque_outlined),
            label: Text(context.l10n.focusOnKaaba)),
        TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: _mint),
            onPressed: () => _fly(widget.origin, 1.5),
            icon: const Icon(Icons.my_location),
            label: Text(context.l10n.focusOnMyLocation)),
      ]),
    ]);
  }
}

class _EarthPainter extends CustomPainter {
  final ui.FragmentShader? shader;
  final EarthPoint center;
  final double zoom;
  final List<EarthPoint> path;
  _EarthPainter(this.shader, this.center, this.zoom, this.path);
  static final _stars = List.generate(
      165,
      (i) =>
          Offset(math.sin(i * 9.73) * 4321 % 1, math.cos(i * 4.33) * 8939 % 1));

  @override
  void paint(Canvas c, Size s) {
    final dot = Paint();
    for (var i = 0; i < _stars.length; i++) {
      final p = _stars[i];
      c.drawCircle(
          Offset(p.dx * s.width, p.dy * s.height),
          i % 8 == 0 ? 1 : .54,
          dot..color = i % 5 == 0 ? _gold : Colors.white38);
    }
    final surface = shader;
    if (surface == null) return;
    final r = s.shortestSide * .433 * zoom;
    final tilt = center.lat * _rad;
    surface
      ..setFloat(0, s.width)
      ..setFloat(1, s.height)
      ..setFloat(2, r)
      ..setFloat(3, center.lon * _rad)
      ..setFloat(4, tilt);
    c.drawRect(Offset.zero & s, Paint()..shader = surface);
    c.translate(s.width / 2, s.height / 2);
    Offset? project(EarthPoint p) {
      final y = p.lat * _rad, dx = (p.lon - center.lon) * _rad;
      final z = math.cos(y) * math.cos(dx);
      if (math.sin(y) * math.sin(tilt) + z * math.cos(tilt) < 0) return null;
      return Offset(math.cos(y) * math.sin(dx),
              z * math.sin(tilt) - math.sin(y) * math.cos(tilt)) *
          r;
    }

    final line = Path();
    bool move = true;
    for (final p in path) {
      final offset = project(p);
      if (offset == null) {
        move = true;
        continue;
      }
      if (move) {
        line.moveTo(offset.dx, offset.dy);
      } else {
        line.lineTo(offset.dx, offset.dy);
      }
      move = false;
    }
    c.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0xffffab32)
          ..strokeWidth = 6
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
    c.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = _gold
          ..strokeWidth = 2.2);
    void pin(EarthPoint point, Color color) {
      final pos = project(point);
      if (pos == null) return;
      c.drawCircle(
          pos,
          12,
          Paint()
            ..color = color.withValues(alpha: .34)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
      c.drawCircle(
          pos,
          8,
          Paint()
            ..style = PaintingStyle.stroke
            ..color = color
            ..strokeWidth = 1.2);
      c.drawCircle(pos, 5, Paint()..color = color);
      c.drawCircle(pos, 2, Paint()..color = Colors.white);
    }

    pin(path.first, _mint);
    pin(path.last, _gold);
  }

  @override
  bool shouldRepaint(_EarthPainter old) =>
      old.shader != shader ||
      old.center != center ||
      old.zoom != zoom ||
      old.path != path;
}
