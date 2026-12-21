import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/theme/glass_container.dart';

import 'package:ilahi_tefekkur/core/theme/glass_accessibility.dart';
import 'package:ilahi_tefekkur/core/theme/liquid_glass_theme.dart';

void main() {
  testWidgets(
      'Reduce transparency disables native and simulated glass even on a new device',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: GlassSettings(
            reduce: true,
            native: true,
            child: GlassContainer(
                enableBlur: true, nativeDock: true, child: Text('Dock')))));
    expect(find.byType(UiKitView), findsNothing);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.text('Dock'), findsOneWidget);
  });
  testWidgets('Inactive tabs start lazily and retain state on return',
      (tester) async {
    Widget root(int i) => MaterialApp(
        home: Scaffold(
            body: LiquidTabStack(
                index: i, children: const [TextField(), Text('Next')])));
    await tester.pumpWidget(root(0));
    expect(find.text('Next', skipOffstage: false), findsNothing);
    await tester.enterText(find.byType(TextField), 'retained');
    await tester.pumpWidget(root(1));
    await tester.pumpAndSettle();
    expect(find.text('Next'), findsOneWidget);
    await tester.pumpWidget(root(0));
    await tester.pumpAndSettle();
    expect(find.text('retained'), findsOneWidget);
  });
  testWidgets('İçerik yüzeyi varsayılan olarak ekstra blur kullanmaz', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: GlassContainer(
              child: Text('Huzur yüzeyi'),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Huzur yüzeyi'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('Cam efekti açık kontrol BackdropFilter kullanır', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: GlassContainer(
              enableBlur: true,
              blurSigma: 18,
              child: Text('Cam kontrol'),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Cam kontrol'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsOneWidget);
  });

  testWidgets('Etkileşimli yüzey dokunmayı işler', (tester) async {
    var tapped = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: GlassContainer(
              onTap: () => tapped = true,
              child: const Text('Dokun'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Dokun'));
    await tester.pump();

    expect(tapped, isTrue);
  });

  testWidgets('İki renkli özel cam gradyanı geçerli', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: GlassContainer(
            gradientColors: [Colors.black, Colors.green],
            child: Text('Özel cam'),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Özel cam'), findsOneWidget);
  });

  testWidgets('Yüksek kontrastta ek bulanıklık kullanılmaz', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(highContrast: true),
            child: GlassContainer(
              enableBlur: true,
              child: Text('Yüksek kontrast'),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('Hızlı dokunuştan sonra cam kart ilk ölçeğine döner',
      (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
        home: Center(
      child: GlassContainer(
          borderRadius: 0, onTap: () => taps++, child: const Text('Kart')),
    )));
    final scale = find.descendant(
        of: find.byType(GlassContainer),
        matching: find.byType(ScaleTransition));
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text('Kart'));
      await tester.pump();
      expect(tester.widget<ScaleTransition>(scale).scale.value, lessThan(1));
    }
    await tester.pumpAndSettle();
    expect(taps, 3);
    expect(tester.widget<ScaleTransition>(scale).scale.value, 1);
  });

  testWidgets('Hareket azaltıldığında düğme ölçeklenmeden çalışır',
      (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: GlassContainer(onTap: () => taps++, child: const Text('Düğme')),
    )));
    await tester.tap(find.text('Düğme'));
    await tester.pump();
    expect(taps, 1);
    expect(
        find.descendant(
            of: find.byType(GlassContainer),
            matching: find.byType(ScaleTransition)),
        findsNothing);
  });
}
