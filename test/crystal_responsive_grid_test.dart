import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/theme/crystal_responsive_grid.dart';

void main() {
  const labels = ['İmsak', 'Güneş', 'Öğle', 'İkindi', 'Akşam', 'Yatsı'];

  for (final width in [280.0, 360.0, 600.0]) {
    testWidgets('Prayer grid fits width $width', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: CrystalResponsiveGrid(
                children: [
                  for (final label in labels)
                    Text(label, textAlign: TextAlign.center),
                ],
              ),
            ),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
      for (final label in labels) {
        expect(find.text(label), findsOneWidget);
      }
      final first = tester.getTopLeft(find.text(labels[0]));
      final fourth = tester.getTopLeft(find.text(labels[3]));
      if (width < 540) {
        expect(fourth.dy, greaterThan(first.dy));
      } else {
        expect(fourth.dy, first.dy);
      }
    });
  }

  testWidgets('Large text uses fewer columns', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Center(
            child: SizedBox(
              width: 320,
              child: CrystalResponsiveGrid(
                children: [for (final label in labels) Text(label)],
              ),
            ),
          ),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(tester.getTopLeft(find.text(labels[2])).dy,
        greaterThan(tester.getTopLeft(find.text(labels[0])).dy));
  });
}
