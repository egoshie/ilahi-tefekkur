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
        child: DecoratedBox(
            decoration: const BoxDecoration(shape: BoxShape.circle, boxShadow: [
              BoxShadow(color: Color(0x53ffbf39), blurRadius: 10)
            ]),
            child: SvgPicture.string(svg,
                width: size, height: size, semanticsLabel: label)));
  }
}
