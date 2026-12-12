import 'package:material_ui/material_ui.dart';

/// Six prayer times fit a compact three-column layout on phones. At larger
/// text scales we reduce columns instead of forcing smaller text.
class CrystalResponsiveGrid extends StatelessWidget {
  const CrystalResponsiveGrid({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final width = constraints.maxWidth;
        final columns = scale > 1.5 || width < 240
            ? 2
            : width >= 540 && scale <= 1.15
                ? 6
                : 3;
        const gap = 8.0;
        final tileWidth = ((width - gap * (columns - 1)) / columns)
            .clamp(0.0, width)
            .toDouble();
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final child in children)
              SizedBox(width: tileWidth, child: child),
          ],
        );
      },
    );
  }
}
