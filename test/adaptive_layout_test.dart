import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/adaptive_memory_panel.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/adaptive_memory.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';

void main() {
  for (final code in ['tr', 'en', 'ar']) {
    testWidgets('Memory at compact width and large text · $code',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
          locale: Locale(code),
          theme: ThemeData.dark(),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Scaffold(
              body: MediaQuery(
                  data: MediaQueryData(
                      size: Size(320, 568),
                      textScaler: TextScaler.linear(1.65),
                      disableAnimations: true,
                      highContrast: true),
                  child: AdaptiveMemoryPanel(
                      initial: AdaptiveMemory(enabled: true))))));
      await tester.pumpAndSettle();
      expect(
          Directionality.of(tester.element(find.byType(AdaptiveMemoryPanel))),
          code == 'ar' ? TextDirection.rtl : TextDirection.ltr);
      expect(tester.takeException(), isNull);
      final save = find.byType(FilledButton);
      expect(save, findsOneWidget);
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
