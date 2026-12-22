import 'package:flutter/material.dart';
import '../../core/theme/crystal_ink.dart';
import '../../core/theme/glass_container.dart';
import '../../core/theme/liquid_glass_theme.dart';
import '../../l10n/language.dart';
import '../world/dua_community_screen.dart';
import '../world/huzur_world_screen.dart';
import '../ai_huzur/ai_huzur_entry_screen.dart';

class HuzurShortcuts extends StatelessWidget {
  const HuzurShortcuts({super.key, this.onSwitchTab});
  final ValueChanged<int>? onSwitchTab;

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final light = Theme.of(context).brightness == Brightness.light;
    Widget link(
            String key, String name, IconData icon, WidgetBuilder destination,
            {bool featured = false}) =>
        Expanded(
            child: GlassContainer(
          key: ValueKey('quick-$key'),
          borderRadius: 26,
          lens: true,
          gradientColors: featured && !light
              ? const [Color(0x93665038), Color(0x653c322a), Color(0xae211d22)]
              : null,
          goldAccentBorder: featured,
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          onTap: () =>
              Navigator.of(context).push(LiquidPageRoute(builder: destination)),
          child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon,
                    size: 24,
                    color: light
                        ? (featured
                            ? const Color(0xff764618)
                            : const Color(0xff30476a))
                        : featured
                            ? CrystalInk.highlight
                            : CrystalInk.blue),
                const SizedBox(height: 7),
                Text(name,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        height: 1.24,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: light
                            ? const Color(0xff172334)
                            : featured
                                ? CrystalInk.highlight
                                : CrystalInk.ivory)),
              ]),
        ));
    return IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      link('world', t.world, Icons.public_rounded,
          (_) => HuzurWorldScreen(onSwitchTab: onSwitchTab)),
      const SizedBox(width: 8),
      link('dua', t.shareAPrayerShort, Icons.volunteer_activism_outlined,
          (_) => const DuaCommunityScreen(),
          featured: true),
      const SizedBox(width: 8),
      link('ai', t.quickAssistant, Icons.auto_awesome_outlined,
          (_) => AiHuzurEntryScreen(onNavigateToTab: onSwitchTab)),
    ]));
  }
}
