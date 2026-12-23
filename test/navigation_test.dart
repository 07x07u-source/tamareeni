import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamareeni/ui/common.dart';
import 'package:tamareeni/ui/glass.dart';

void main() {
  testWidgets(
    'floating glass lets the last action scroll entirely above navigation',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(bottom: 34);
      tester.view.viewPadding = tester.view.padding;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      var pressed = false;
      await tester.pumpWidget(
        MaterialApp(
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(c)
                .copyWith(disableAnimations: true, highContrast: true),
            child: child!,
          ),
          home: GlassShell(
            index: 0,
            onSelected: (_) {},
            child: PageList(
              title: 'تماريني',
              children: [
                for (var i = 0; i < 15; i++)
                  SizedBox(height: 70, child: Text('حصة $i')),
                TextButton(
                  key: const ValueKey('last-action'),
                  onPressed: () => pressed = true,
                  child: const Text('حفظ'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -1800));
      await tester.pumpAndSettle();
      final action = find.byKey(const ValueKey('last-action'));
      expect(
        tester.getRect(action).bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(TamareeniNav)).top),
      );
      await tester.tap(action);
      expect(pressed, true);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'every navigation target remains fully inside phone safe areas and RTL order',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      for (final size in [
        const Size(320, 568),
        const Size(360, 780),
        const Size(800, 400),
      ]) {
        for (final scale in [1.0, 1.6, 2.0]) {
          tester.view.physicalSize = size;
          final bottom = size.width > 600 ? 24.0 : 34.0;
          tester.view.padding = FakeViewPadding(
            top: 24,
            bottom: bottom,
            left: size.width > 600 ? 38 : 0,
          );
          tester.view.viewPadding = tester.view.padding;
          var selected = 0;
          await tester.pumpWidget(
            MaterialApp(
              builder: (c, child) => MediaQuery(
                data: MediaQuery.of(c).copyWith(
                  textScaler: TextScaler.linear(scale),
                  disableAnimations: true,
                ),
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: child!,
                ),
              ),
              home: StatefulBuilder(
                builder: (c, set) => GlassShell(
                  index: selected,
                  onSelected: (i) => set(() => selected = i),
                  child: const Scaffold(
                    body: Center(child: Text('محتوى الصفحة')),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          var previousX = double.infinity;
          for (var i = 0; i < 5; i++) {
            final target = find.byKey(ValueKey('nav-${navigationIds[i]}'));
            final rect = tester.getRect(target);
            expect(rect.left, greaterThanOrEqualTo(0));
            expect(rect.right, lessThanOrEqualTo(size.width));
            expect(rect.top, greaterThanOrEqualTo(0));
            expect(rect.bottom, lessThanOrEqualTo(size.height - bottom + .01));
            expect(rect.width, greaterThanOrEqualTo(44));
            expect(rect.height, greaterThanOrEqualTo(48));
            expect(
              rect.center.dx,
              lessThan(previousX),
              reason: 'الرئيسية تبدأ من اليمين',
            );
            previousX = rect.center.dx;
          }
          for (var i = 0; i < 5; i++) {
            await tester.tap(find.byKey(ValueKey('nav-${navigationIds[i]}')));
            await tester.pumpAndSettle();
            expect(selected, i);
            expect(
              tester.takeException(),
              isNull,
              reason: '$size scale=$scale index=$i',
            );
          }
          await tester.pumpWidget(const SizedBox());
          await tester.pumpAndSettle();
        }
      }
    },
  );
  testWidgets('navigation yields its entire space to the keyboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(
      MaterialApp(
        home: GlassShell(
          index: 0,
          onSelected: (_) {},
          child: const Scaffold(body: TextField()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TamareeniNav), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(find.byType(TamareeniNav), findsNothing);
    tester.view.viewInsets = const FakeViewPadding();
    await tester.pumpAndSettle();
    expect(find.byType(TamareeniNav), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
