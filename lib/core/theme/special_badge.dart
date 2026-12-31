import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../l10n/language.dart';

/// Membership, never an identity or moderation endorsement.
class SpecialBadge extends StatelessWidget {
  const SpecialBadge({super.key});
  static const svg =
      '''<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">
  <defs><linearGradient id="silver" x1="0" y1="0" x2="0.35" y2="1">
    <stop stop-color="#E1E4E8"/><stop offset="1" stop-color="#9CA3AF"/>
  </linearGradient></defs>
  <path fill="url(#silver)" d="M12 1 15 3.1 18.7 3.1 19.9 6.6 22.9 8.8 21.8 12 22.9 15.2 19.9 17.4 18.7 20.9 15 20.9 12 23 9 20.9 5.3 20.9 4.1 17.4 1.1 15.2 2.2 12 1.1 8.8 4.1 6.6 5.3 3.1 9 3.1Z"/>
  <path d="m7.2 12.1 3.1 3.1 6.5-6.6" stroke="#232935" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" fill="none"/></svg>''';
  @override
  Widget build(BuildContext context) {
    final label = context.l10n.iosMemberBadge;
    return Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: SvgPicture.string(svg,
            width: 20, height: 20, semanticsLabel: label));
  }
}

/// The server marks a public developer post independently of store membership.
class DeveloperBadge extends StatelessWidget {
  const DeveloperBadge({super.key, this.size = 23});
  final double size;

  static const svg =
      '''<svg xmlns="http://www.w3.org/2000/svg" width="28" height="28" viewBox="0 0 28 28">
    <defs>
      <linearGradient id="gold" x1="0.18" y1="0" x2="0.78" y2="1">
        <stop stop-color="#FFF4BF"/><stop offset="0.37" stop-color="#F6BF47"/>
        <stop offset="0.58" stop-color="#FFE895"/><stop offset="1" stop-color="#BE7713"/>
      </linearGradient>
    </defs>
    <path fill="url(#gold)" stroke="#FFDF83" stroke-width=".55"
      d="M13 2l3.5 2 4-.1 1 3.8 3.2 2.3-1.2 4 1.2 4-3.2 2.3-1 3.8-4-.1-3.5 2-3.5-2-4 .1-1-3.8L1.3 18l1.2-4-1.2-4 3.2-2.3 1-3.8 4 .1z"/>
    <path d="m7.7 14.3 3.4 3.3 7.2-7.4" stroke="#462907" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round" fill="none"/>
    <path fill="#FFFBDB" d="M23 0q.4 3.8 4.5 4.5Q23.4 5 23 9q-.6-4-4.5-4.5Q22.4 4 23 0Z"/>
    </svg>''';

  @override
  Widget build(BuildContext context) {
    final label = context.l10n.developerBadge;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: RepaintBoundary(
        child: DecoratedBox(
          decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [
            BoxShadow(color: const Color(0x44f4ae32), blurRadius: size * .45),
            BoxShadow(color: const Color(0x20ffd878), blurRadius: size * .16),
          ]),
          child: _GoldSheen(
            child: SvgPicture.string(svg,
                width: size, height: size, semanticsLabel: label),
          ),
        ),
      ),
    );
  }
}

// Animate only the small SVG, and do not request frames between highlights.
class _GoldSheen extends StatefulWidget {
  const _GoldSheen({required this.child});
  final Widget child;
  @override
  State<_GoldSheen> createState() => _GoldSheenState();
}

class _GoldSheenState extends State<_GoldSheen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _phase;
  Timer? _pause;
  bool _motion = false;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    _phase = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1120))
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _schedule(const Duration(milliseconds: 3280));
        }
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    if (_motion == enabled) return;
    _motion = enabled;
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  void _sync() {
    _pause?.cancel();
    _phase.reset();
    _schedule(const Duration(milliseconds: 850));
  }

  void _schedule(Duration delay) {
    if (!_motion || !_foreground) return;
    _pause?.cancel();
    _pause = Timer(delay, () {
      if (mounted && _motion && _foreground) _phase.forward(from: 0);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pause?.cancel();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_motion) return widget.child;
    return AnimatedBuilder(
      animation: _phase,
      child: widget.child,
      builder: (_, child) {
        if (!_phase.isAnimating) return child!;
        final x = -2.1 + 4.2 * Curves.easeInOut.transform(_phase.value);
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment(x - .53, -.21),
            end: Alignment(x + .53, .21),
            stops: const [0, .28, .47, .57, .82, 1],
            colors: const [
              Color(0x00ffda73),
              Color(0x34ffe184),
              Color(0xbcfffbdc),
              Color(0x94fffded),
              Color(0x30ffe089),
              Color(0x00ffda73),
            ],
          ).createShader(bounds),
          child: child,
        );
      },
    );
  }
}

class DeveloperProfileBadge extends StatelessWidget {
  const DeveloperProfileBadge({super.key});
  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => showDeveloperInfo(context),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const DeveloperBadge(size: 26),
            const SizedBox(width: 8),
            Flexible(
                child: Text(context.l10n.developerBadge,
                    style: const TextStyle(
                      color: Color(0xffffd77c),
                      fontWeight: FontWeight.w600,
                    ))),
          ]),
        ),
      );
}

Future<void> showDeveloperInfo(BuildContext context) async {
  if (ModalRoute.of(context)?.isCurrent == false) return;
  FocusScope.of(context).unfocus();
  await showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: const Color(0xff161c26),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      side: BorderSide(color: Color(0x52ffe09a)),
    ),
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Align(
              alignment: AlignmentDirectional.centerEnd, child: CloseButton()),
          const DeveloperBadge(size: 42),
          const SizedBox(height: 16),
          Text(sheet.l10n.developerBadgeMessage,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 17,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                  color: Color(0xfffaf4e4))),
        ]),
      ),
    ),
  );
}
