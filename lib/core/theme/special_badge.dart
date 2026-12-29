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
