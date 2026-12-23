import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:tamareeni/main.dart' as app;
import 'package:tamareeni/ui/glass.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('offline startup and all five Android destinations', (
    tester,
  ) async {
    await app.main();
    await tester.pumpAndSettle();
    expect(find.byType(TamareeniNav), findsOneWidget);
    for (final label in ['تماريني', 'السجل', 'تقدمي', 'ملفي', 'الرئيسية']) {
      await tester.tap(
        find.byKey(
          ValueKey('nav-${navigationIds[navigationLabels.indexOf(label)]}'),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
}
