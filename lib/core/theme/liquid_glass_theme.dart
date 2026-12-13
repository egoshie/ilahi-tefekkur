import '../../l10n/language.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'huzur_vector_icons.dart';

export 'huzur_vector_icons.dart';

enum PrayerPeriod { imsak, gunes, ogle, ikindi, aksam, yatsi }

class LiquidGlassPalette {
  final Color deepCosmicStart;
  final Color deepCosmicMid;
  final Color deepCosmicEnd;
  final Color auroraPrimary;
  final Color auroraSecondary;
  final Color crystalAccent;
  final Color specularHighlight;
  final String periodTitle;
  final String spiritualSubtitle;
  final Brightness brightness;

  const LiquidGlassPalette({
    required this.deepCosmicStart,
    required this.deepCosmicMid,
    required this.deepCosmicEnd,
    required this.auroraPrimary,
    required this.auroraSecondary,
    required this.crystalAccent,
    required this.specularHighlight,
    required this.periodTitle,
    required this.spiritualSubtitle,
    this.brightness = Brightness.dark,
  });

  static LiquidGlassPalette _darkForPeriod(PrayerPeriod period) {
    switch (period) {
      case PrayerPeriod.imsak:
        return LiquidGlassPalette(
          deepCosmicStart: const Color(0xFF081C1A),
          deepCosmicMid: const Color(0xFF12332C),
          deepCosmicEnd: const Color(0xFF1A4034),
          auroraPrimary: const Color(0xFFFFA21A),
          auroraSecondary: const Color(0xFFFFC15A),
          crystalAccent: const Color(0xFFFFC15A),
          specularHighlight: const Color(0xFFE0F7FA),
          periodTitle: appText.dawnTitle,
          spiritualSubtitle: appText.theCoolStillnessBeforeDawn,
        );
      case PrayerPeriod.gunes:
        return LiquidGlassPalette(
          deepCosmicStart: const Color(0xFF10231B),
          deepCosmicMid: const Color(0xFF263C2D),
          deepCosmicEnd: const Color(0xFF3C4930),
          auroraPrimary: const Color(0xFFFFD54F),
          auroraSecondary: const Color(0xFFFFA21A),
          crystalAccent: const Color(0xFFFFE082),
          specularHighlight: const Color(0xFFFFF8E1),
          periodTitle: appText.sunrise,
          spiritualSubtitle: appText.morningLightAndFreshAir,
        );
      case PrayerPeriod.ogle:
        return LiquidGlassPalette(
          deepCosmicStart: const Color(0xFF0B211E),
          deepCosmicMid: const Color(0xFF1A4034),
          deepCosmicEnd: const Color(0xFF285044),
          auroraPrimary: const Color(0xFFFFA21A),
          auroraSecondary: const Color(0xFFFF8F00),
          crystalAccent: const Color(0xFFFFA21A),
          specularHighlight: const Color(0xFFE0F2F1),
          periodTitle: appText.noonTitle,
          spiritualSubtitle: appText.stillAsClearWater,
        );
      case PrayerPeriod.ikindi:
        return LiquidGlassPalette(
          deepCosmicStart: const Color(0xFF102521),
          deepCosmicMid: const Color(0xFF233C2F),
          deepCosmicEnd: const Color(0xFF3A4531),
          auroraPrimary: const Color(0xFFFFD54F),
          auroraSecondary: const Color(0xFFFFA21A),
          crystalAccent: const Color(0xFFFFE082),
          specularHighlight: const Color(0xFFFFECB3),
          periodTitle: appText.afternoon,
          spiritualSubtitle: appText.aQuietMomentForReflection,
        );
      case PrayerPeriod.aksam:
        return LiquidGlassPalette(
          deepCosmicStart: const Color(0xFF14241F),
          deepCosmicMid: const Color(0xFF303A2B),
          deepCosmicEnd: const Color(0xFF46382A),
          auroraPrimary: const Color(0xFFFFAB40),
          auroraSecondary: const Color(0xFFFFA21A),
          crystalAccent: const Color(0xFFFFD180),
          specularHighlight: const Color(0xFFFFE0B2),
          periodTitle: appText.sunset,
          spiritualSubtitle: appText.eveningCalmOnAGlowingHorizon,
        );
      case PrayerPeriod.yatsi:
        return LiquidGlassPalette(
          deepCosmicStart: const Color(0xFF091815),
          deepCosmicMid: const Color(0xFF102B24),
          deepCosmicEnd: const Color(0xFF18362D),
          auroraPrimary: const Color(0xFFFFA21A),
          auroraSecondary: const Color(0xFFFFB74D),
          crystalAccent: const Color(0xFFFFA21A),
          specularHighlight: const Color(0xFFB2DFDB),
          periodTitle: appText.night,
          spiritualSubtitle: appText.aTranquilHeartInTheStill,
        );
    }
  }

  static LiquidGlassPalette forPeriod(
    PrayerPeriod period, {
    Brightness brightness = Brightness.dark,
  }) {
    final dark = _darkForPeriod(period);
    if (brightness == Brightness.dark) return dark;

    return LiquidGlassPalette(
      deepCosmicStart: const Color(0xFFFFF8EF),
      deepCosmicMid: const Color(0xFFF6EADC),
      deepCosmicEnd: const Color(0xFFF0DDC5),
      auroraPrimary: const Color(0xFFB76B00),
      auroraSecondary: const Color(0xFFD98C22),
      crystalAccent: const Color(0xFF9C5700),
      specularHighlight: Colors.white,
      periodTitle: dark.periodTitle,
      spiritualSubtitle: dark.spiritualSubtitle,
      brightness: Brightness.light,
    );
  }

  static LiquidGlassPalette coalForPeriod(PrayerPeriod period) {
    final dark = _darkForPeriod(period);
    return LiquidGlassPalette(
      deepCosmicStart: const Color(0xFF171A1E),
      deepCosmicMid: const Color(0xFF252B32),
      deepCosmicEnd: const Color(0xFF111418),
      auroraPrimary: const Color(0xFFFFB52E),
      auroraSecondary: const Color(0xFFFFD27A),
      crystalAccent: const Color(0xFFFFC15A),
      specularHighlight: const Color(0xFFE7EDF2),
      periodTitle: dark.periodTitle,
      spiritualSubtitle: dark.spiritualSubtitle,
      brightness: Brightness.dark,
    );
  }

  static ThemeData buildTheme(LiquidGlassPalette palette) {
    final isDark = palette.brightness == Brightness.dark;
    final foreground = isDark ? Colors.white : const Color(0xFF18372C);

    return ThemeData(
      useMaterial3: true,
      brightness: palette.brightness,
      scaffoldBackgroundColor: palette.deepCosmicStart,
      colorScheme: isDark
          ? ColorScheme.dark(
              primary: palette.crystalAccent,
              secondary: palette.auroraPrimary,
              surface: palette.deepCosmicMid,
            )
          : ColorScheme.light(
              primary: palette.crystalAccent,
              secondary: palette.auroraPrimary,
              surface: palette.deepCosmicMid,
            ),
      textTheme: ThemeData(brightness: palette.brightness).textTheme.apply(
            fontFamily: GoogleFonts.plusJakartaSans().fontFamily,
            bodyColor: foreground,
            displayColor: foreground,
          ),
    );
  }
}

/// Keep the platform transition and iOS interactive back gesture.
class LiquidPageRoute<T> extends MaterialPageRoute<T> {
  LiquidPageRoute({required super.builder});

  @override
  Duration get transitionDuration => const Duration(milliseconds: 340);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 290);
}

/// Keep tab state and scroll positions. Only the incoming tab paints.
class LiquidTabStack extends StatefulWidget {
  const LiquidTabStack(
      {super.key, required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  State<LiquidTabStack> createState() => _LiquidTabStackState();
}

class _LiquidTabStackState extends State<LiquidTabStack>
    with SingleTickerProviderStateMixin {
  late final _transition = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    value: 1,
  );

  @override
  void didUpdateWidget(LiquidTabStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      _transition.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _transition.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: _transition,
      child: IndexedStack(index: widget.index, children: widget.children),
      builder: (context, child) {
        final t =
            reduced ? 1.0 : Curves.easeOutQuart.transform(_transition.value);
        return Transform.translate(
          offset: Offset(0, 12 * (1 - t)),
          child: Transform.scale(scale: 0.985 + 0.015 * t, child: child),
        );
      },
    );
  }
}

class LiquidMeshBackground extends StatefulWidget {
  final LiquidGlassPalette palette;
  final Widget child;

  const LiquidMeshBackground({
    super.key,
    required this.palette,
    required this.child,
  });

  @override
  State<LiquidMeshBackground> createState() => _LiquidMeshBackgroundState();
}

class _LiquidMeshBackgroundState extends State<LiquidMeshBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 30),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final motionEnabled = TickerMode.valuesOf(context).enabled &&
        !(MediaQuery.maybeOf(context)?.disableAnimations ?? false);

    if (motionEnabled) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else if (_controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            painter: _AuroraCosmicPainter(
              progress: _controller,
              palette: widget.palette,
            ),
          ),
        ),
        RepaintBoundary(child: widget.child),
      ],
    );
  }
}

class _AuroraCosmicPainter extends CustomPainter {
  final Animation<double> progress;
  final LiquidGlassPalette palette;

  _AuroraCosmicPainter({
    required this.progress,
    required this.palette,
  }) : super(repaint: progress);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final bgPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          palette.deepCosmicStart,
          palette.deepCosmicMid,
          palette.deepCosmicEnd,
        ],
        stops: const [0.0, 0.52, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, bgPaint);

    if (size.isEmpty) return;
    final angle = progress.value * 2 * math.pi;

    final center1 = Offset(
      size.width * (0.24 + 0.16 * math.sin(angle)),
      size.height * (0.18 + 0.09 * math.cos(angle)),
    );
    _drawSilkyAurora(
      canvas,
      center1,
      size.width * 0.78,
      palette.auroraPrimary.withValues(alpha: 0.18),
    );

    final center2 = Offset(
      size.width * (0.78 + 0.14 * math.cos(angle)),
      size.height * (0.46 + 0.10 * math.sin(2 * angle)),
    );
    _drawSilkyAurora(
      canvas,
      center2,
      size.width * 0.72,
      palette.auroraSecondary.withValues(alpha: 0.15),
    );

    final center3 = Offset(
      size.width * (0.40 + 0.18 * math.sin(angle + 1.4)),
      size.height * (0.80 + 0.08 * math.cos(angle)),
    );
    _drawSilkyAurora(
      canvas,
      center3,
      size.width * 0.76,
      const Color(0xFF6BCBAA).withValues(alpha: 0.18),
    );
  }

  void _drawSilkyAurora(
    Canvas canvas,
    Offset center,
    double radius,
    Color color,
  ) {
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          color,
          color.withValues(alpha: 0.06),
          Colors.transparent,
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, paint);
  }

  @override
  bool shouldRepaint(covariant _AuroraCosmicPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.palette != palette;
  }
}

class LiveSvgAudioVisualizer extends StatefulWidget {
  final bool isPlaying;
  final Color color;

  const LiveSvgAudioVisualizer({
    super.key,
    required this.isPlaying,
    this.color = const Color(0xFFFFA21A),
  });

  @override
  State<LiveSvgAudioVisualizer> createState() => _LiveSvgAudioVisualizerState();
}

class _LiveSvgAudioVisualizerState extends State<LiveSvgAudioVisualizer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(covariant LiveSvgAudioVisualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncMotion();
  }

  void _syncMotion() {
    if (widget.isPlaying && !MediaQuery.disableAnimationsOf(context)) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isPlaying) {
      return const BespokeVectorIcon(
        type: BespokeIconType.audioWave,
        color: Colors.white38,
        size: 20,
      );
    }
    return RepaintBoundary(
      child: CustomPaint(
        size: const Size(34, 20),
        painter: _WaveBarsPainter(phase: _controller, color: widget.color),
      ),
    );
  }
}

class _WaveBarsPainter extends CustomPainter {
  final Animation<double> phase;
  final Color color;

  _WaveBarsPainter({required this.phase, required this.color})
      : super(repaint: phase);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;

    const count = 5;
    final spacing = size.width / (count + 1);
    for (int i = 0; i < count; i++) {
      final x = spacing * (i + 1);
      final wave =
          (math.sin((phase.value * 2 * math.pi) + (i * 1.1)) + 1.0) / 2.0;
      final barHeight = 4.0 + (size.height - 5.0) * wave;
      final top = (size.height - barHeight) / 2;
      canvas.drawLine(Offset(x, top), Offset(x, top + barHeight), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WaveBarsPainter oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.color != color;
}
