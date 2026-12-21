import 'dart:ui';
import 'glass_accessibility.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class GlassContainer extends StatefulWidget {
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final double? height;
  final VoidCallback? onTap;
  final bool enableBlur;
  final bool nativeDock;
  final double blurSigma;
  final Color? tintColor;
  final Color? borderColor;
  final List<Color>? gradientColors;
  final bool goldAccentBorder;
  final bool emeraldGlow;

  const GlassContainer({
    super.key,
    required this.child,
    this.borderRadius = 24.0,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.onTap,
    this.enableBlur = false,
    this.nativeDock = false,
    this.blurSigma = 18.0,
    this.tintColor,
    this.borderColor,
    this.gradientColors,
    this.goldAccentBorder = false,
    this.emeraldGlow = false,
  });

  @override
  State<GlassContainer> createState() => _GlassContainerState();
}

class _GlassContainerState extends State<GlassContainer>
    with SingleTickerProviderStateMixin {
  // Static surfaces in long lists do not need a ticker.
  AnimationController? _controller;
  bool _isPressed = false;

  AnimationController get _press => _controller ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 110),
        reverseDuration: const Duration(milliseconds: 260),
      );

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(GlassContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onTap == null && oldWidget.onTap != null) _resetPress();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) _resetPress();
  }

  void _resetPress() {
    _isPressed = false;
    _controller?.reset();
  }

  void _setPressed(bool pressed) {
    if (widget.onTap == null || pressed == _isPressed) return;
    setState(() => _isPressed = pressed);
    if (pressed) {
      _press.animateTo(1, curve: Curves.easeOutCubic);
    } else {
      // A quick tap may end before the first animation frame.
      if (_press.value < 0.35) _press.value = 0.35;
      _press.animateBack(0,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(widget.borderRadius);
    final reduceTransparency = GlassSettings.opaque(context) ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ||
        !TickerMode.valuesOf(context).enabled;

    final native = widget.nativeDock &&
        !reduceTransparency &&
        GlassSettings.of(context)?.native == true;
    final gradient = widget.gradientColors ??
        (native
            ? const [Color(0x30222d3e), Color(0x40141926)]
            : [
                (widget.tintColor ?? const Color(0xff48566c)).withValues(
                    alpha: _isPressed
                        ? .66
                        : widget.emeraldGlow
                            ? .52
                            : .38),
                const Color(0xff252c3c)
                    .withValues(alpha: widget.enableBlur ? .46 : .68),
                const Color(0xff10131e)
                    .withValues(alpha: widget.enableBlur ? .58 : .80),
              ]);
    final effectiveGradient = reduceTransparency
        ? [
            for (final color in gradient)
              Color.alphaBlend(color, const Color(0xff10131c))
          ]
        : gradient;
    final Color outerBorderColor = widget.borderColor ??
        (widget.goldAccentBorder
            ? const Color(0xFFE7CA94)
                .withValues(alpha: _isPressed ? 0.62 : 0.42)
            : const Color(0xFFBDCCE6)
                .withValues(alpha: _isPressed ? 0.36 : 0.22));

    final surfaceContent = CustomPaint(
      foregroundPainter: _LiquidGlassRimPainter(
        borderRadius: widget.borderRadius,
        outerBorderColor: outerBorderColor,
        goldAccent: widget.goldAccentBorder,
        isPressed: _isPressed,
      ),
      child: Container(
        padding: widget.padding,
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(
            begin: const Alignment(-0.85, -1.0),
            end: const Alignment(0.85, 1.0),
            stops:
                effectiveGradient.length == 3 ? const [0.0, 0.48, 1.0] : null,
            colors: effectiveGradient,
          ),
        ),
        child: widget.child,
      ),
    );

    Widget surface = Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          if (!reduceTransparency &&
              (widget.enableBlur || widget.emeraldGlow || widget.onTap != null))
            BoxShadow(
              color: Colors.black.withValues(alpha: .2),
              blurRadius: 20,
              spreadRadius: -3,
              offset: const Offset(0, 8),
            ),
          if (!reduceTransparency && widget.emeraldGlow)
            BoxShadow(
              color: const Color(0xFF7387A8).withValues(alpha: 0.12),
              blurRadius: 20,
              offset: const Offset(0, 4),
            ),
          if (!reduceTransparency &&
              widget.goldAccentBorder &&
              widget.onTap != null)
            BoxShadow(
              color: const Color(0xFFDCBF8D).withValues(alpha: 0.09),
              blurRadius: 14,
            ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: native
            ? Stack(children: [
                const Positioned.fill(
                    child: IgnorePointer(
                        child: UiKitView(viewType: 'huzur/dock'))),
                surfaceContent,
              ])
            : widget.enableBlur && widget.blurSigma > 0 && !reduceTransparency
                ? BackdropFilter(
                    filter: ImageFilter.blur(
                      sigmaX: widget.blurSigma.clamp(0.0, 18.0).toDouble(),
                      sigmaY: widget.blurSigma.clamp(0.0, 18.0).toDouble(),
                    ),
                    child: surfaceContent,
                  )
                : surfaceContent,
      ),
    );

    if (widget.onTap != null) {
      final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      surface = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: reduced ? null : (_) => _setPressed(true),
        onTapUp: reduced ? null : (_) => _setPressed(false),
        onTapCancel: reduced ? null : () => _setPressed(false),
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onTap?.call();
        },
        child: reduced
            ? surface
            : ScaleTransition(
                scale: _press.drive(Tween(begin: 1.0, end: 0.977)),
                child: surface,
              ),
      );
      surface = Semantics(
        button: true,
        enabled: true,
        child: surface,
      );
    }

    return widget.margin != null
        ? Padding(padding: widget.margin!, child: surface)
        : surface;
  }
}

class _LiquidGlassRimPainter extends CustomPainter {
  final double borderRadius;
  final Color outerBorderColor;
  final bool goldAccent;
  final bool isPressed;

  const _LiquidGlassRimPainter({
    required this.borderRadius,
    required this.outerBorderColor,
    required this.goldAccent,
    required this.isPressed,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (rect.isEmpty) return;

    final outerRRect = RRect.fromRectAndRadius(
      rect.deflate(0.5),
      Radius.circular(borderRadius),
    );

    final outerPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = goldAccent ? 1.25 : 1.05
      ..shader = LinearGradient(
        begin: const Alignment(-1.0, -1.0),
        end: const Alignment(1.0, 1.0),
        stops: const [0.0, 0.35, 0.70, 1.0],
        colors: [
          goldAccent
              ? const Color(0xFFFFEFCD)
                  .withValues(alpha: isPressed ? 0.85 : 0.68)
              : const Color(0xFFF1F4FF)
                  .withValues(alpha: isPressed ? 0.62 : 0.45),
          outerBorderColor,
          const Color(0xFF222A3E).withValues(alpha: 0.35),
          goldAccent
              ? const Color(0xFFDCBF8D).withValues(alpha: 0.42)
              : const Color(0xFFBDCCE6).withValues(alpha: 0.28),
        ],
      ).createShader(rect);

    canvas.drawRRect(outerRRect, outerPaint);

    if (size.width > 8 && size.height > 8) {
      final innerRRect = RRect.fromRectAndRadius(
        rect.deflate(1.75),
        Radius.circular((borderRadius - 1.5).clamp(0.0, borderRadius)),
      );
      final innerPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.75
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: isPressed ? 0.22 : 0.14),
            Colors.transparent,
            const Color(0xFFBDCCE6).withValues(alpha: 0.06),
          ],
        ).createShader(rect);
      canvas.drawRRect(innerRRect, innerPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _LiquidGlassRimPainter old) =>
      old.borderRadius != borderRadius ||
      old.outerBorderColor != outerBorderColor ||
      old.goldAccent != goldAccent ||
      old.isPressed != isPressed;
}
