import '../../l10n/language.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'glass_accessibility.dart';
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
    final (title, subtitle, sky) = switch (period) {
      PrayerPeriod.imsak => (
          appText.dawnTitle,
          appText.theCoolStillnessBeforeDawn,
          const Color(0xff374a74)
        ),
      PrayerPeriod.gunes => (
          appText.sunrise,
          appText.morningLightAndFreshAir,
          const Color(0xff785d49)
        ),
      PrayerPeriod.ogle => (
          appText.noonTitle,
          appText.stillAsClearWater,
          const Color(0xff426285)
        ),
      PrayerPeriod.ikindi => (
          appText.afternoon,
          appText.aQuietMomentForReflection,
          const Color(0xff635867)
        ),
      PrayerPeriod.aksam => (
          appText.sunset,
          appText.eveningCalmOnAGlowingHorizon,
          const Color(0xff80594f)
        ),
      PrayerPeriod.yatsi => (
          appText.night,
          appText.aTranquilHeartInTheStill,
          const Color(0xff37466f)
        ),
    };
    return LiquidGlassPalette(
      deepCosmicStart: const Color(0xff090c13),
      deepCosmicMid: const Color(0xff141b2a),
      deepCosmicEnd: const Color(0xff0b0e15),
      auroraPrimary: sky,
      auroraSecondary: const Color(0xff4b5f8b),
      crystalAccent: const Color(0xffe7ca94),
      specularHighlight: const Color(0xfffbf5e9),
      periodTitle: title,
      spiritualSubtitle: subtitle,
    );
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
      auroraPrimary: const Color(0xFF595b6c),
      auroraSecondary: const Color(0xFF454f60),
      crystalAccent: const Color(0xFFE7CA94),
      specularHighlight: const Color(0xFFE7EDF2),
      periodTitle: dark.periodTitle,
      spiritualSubtitle: dark.spiritualSubtitle,
      brightness: Brightness.dark,
    );
  }

  static ThemeData buildTheme(LiquidGlassPalette palette) {
    final isDark = palette.brightness == Brightness.dark;
    final foreground =
        isDark ? const Color(0xfff7f3ea) : const Color(0xff1d2739);

    return ThemeData(
      useMaterial3: true,
      dialogTheme: DialogThemeData(
          backgroundColor: palette.deepCosmicMid,
          shape: RoundedRectangleBorder(
              side: const BorderSide(color: Colors.white12),
              borderRadius: BorderRadius.circular(26))),
      popupMenuTheme: PopupMenuThemeData(
          color: palette.deepCosmicMid,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
      bottomSheetTheme: BottomSheetThemeData(
          backgroundColor: palette.deepCosmicMid,
          modalBarrierColor: const Color(0x80060810),
          shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)))),
      snackBarTheme: const SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Color(0xff2b3445),
          contentTextStyle: TextStyle(color: Color(0xfffbf6ed)),
          actionTextColor: Color(0xffefd29c)),
      appBarTheme: AppBarTheme(
          backgroundColor: palette.deepCosmicStart,
          foregroundColor: foreground,
          elevation: 0,
          scrolledUnderElevation: 0),
      dividerTheme:
          const DividerThemeData(color: Color(0x22c5d4eb), thickness: .7),
      progressIndicatorTheme:
          ProgressIndicatorThemeData(color: palette.crystalAccent),
      iconButtonTheme: IconButtonThemeData(
          style: IconButton.styleFrom(minimumSize: const Size(44, 44))),
      filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
              minimumSize: const Size(44, 48),
              backgroundColor: palette.crystalAccent,
              foregroundColor: palette.deepCosmicStart)),
      brightness: palette.brightness,
      scaffoldBackgroundColor: palette.deepCosmicStart,
      colorScheme: isDark
          ? ColorScheme.dark(
              primary: palette.crystalAccent,
              secondary:
                  isDark ? const Color(0xffb2cbe9) : palette.auroraPrimary,
              surface: palette.deepCosmicMid,
            )
          : ColorScheme.light(
              primary: palette.crystalAccent,
              secondary:
                  isDark ? const Color(0xffb2cbe9) : palette.auroraPrimary,
              surface: palette.deepCosmicMid,
            ),
      textTheme: ThemeData(brightness: palette.brightness).textTheme.apply(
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
  final _visited = <int>{};
  late final _transition = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    value: 1,
  );

  @override
  void didUpdateWidget(LiquidTabStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _transition.value = 1;
      } else {
        _transition.forward(from: 0);
      }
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
    _visited.add(widget.index);
    return AnimatedBuilder(
      animation: _transition,
      child: IndexedStack(index: widget.index, children: [
        for (final item in widget.children.indexed)
          if (_visited.contains(item.$1)) item.$2 else const SizedBox.shrink()
      ]),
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

    final motionEnabled = !GlassSettings.opaque(context) &&
        TickerMode.valuesOf(context).enabled &&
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
      size.width * (0.09 + 0.23 * math.sin(angle)),
      size.height * (0.18 + 0.09 * math.cos(angle)),
    );
    _drawSilkyAurora(
      canvas,
      center1,
      size.width * 0.78,
      Color.lerp(palette.auroraPrimary, const Color(0xff7297d0), .6)!
          .withValues(alpha: .58),
    );

    final center2 = Offset(
      size.width * (0.86 + 0.13 * math.cos(angle)),
      size.height * (0.32 + 0.13 * math.sin(2 * angle)),
    );
    _drawSilkyAurora(
      canvas,
      center2,
      size.width * 0.72,
      Color.lerp(palette.auroraSecondary, const Color(0xffbd8d61), .77)!
          .withValues(alpha: .48),
    );

    final center3 = Offset(
      size.width * (0.40 + 0.18 * math.sin(angle + 1.4)),
      size.height * (0.80 + 0.08 * math.cos(angle)),
    );
    _drawSilkyAurora(
      canvas,
      center3,
      size.width * 0.76,
      const Color(0xFF617399).withValues(alpha: 0.42),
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
          color.withValues(alpha: color.a * .29),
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
