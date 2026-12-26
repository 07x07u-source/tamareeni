import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tamareeni/app/app.dart';
import 'package:tamareeni/app/providers.dart';
import 'package:tamareeni/data/database.dart';
import 'package:tamareeni/data/repository.dart';
import 'package:tamareeni/ui/glass.dart';
import 'package:tamareeni/ui/home.dart';
import 'package:tamareeni/ui/visuals.dart';
import 'package:timezone/data/latest.dart' as tz;

import 'visual_test.dart' show settle;

void main() {
  for (final (w, h, top, bottom) in [
    (375.0, 667.0, 20.0, 0.0),
    (393.0, 852.0, 59.0, 34.0),
    (430.0, 932.0, 59.0, 34.0),
  ]) {
    testWidgets(
      'iPhone $w RTL, safe areas, weekly order, tap targets and edge back',
      (tester) async {
        tz.initializeTimeZones();
        await initializeDateFormatting('ar');
        await (FontLoader(
          'Cairo',
        )..addFont(rootBundle.load('assets/fonts/Cairo.ttf'))).load();
        await (FontLoader(
          'MaterialIcons',
        )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
        final db = AppDatabase(NativeDatabase.memory());
        final repo = Repository(db);
        await repo.seed();
        await repo.change('settings', (s) {
          s['onboarded'] = true;
          s['reduced'] = true;
        });
        final root = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('ios_layout_'),
        ))!;
        addTearDown(tester.view.reset);
        final boundary = GlobalKey();
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(w, h);
        tester.view.padding = FakeViewPadding(top: top, bottom: bottom);
        tester.view.viewPadding = FakeViewPadding(top: top, bottom: bottom);
        await repo.change(
          'settings',
          (s) => s['theme'] = w == 375 ? 'light' : 'dark',
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              repositoryProvider.overrideWithValue(repo),
              rootProvider.overrideWithValue(root),
            ],
            child: RepaintBoundary(
              key: boundary,
              child: const TamareeniApp.forTesting(),
            ),
          ),
        );
        await settle(tester);
        final router = GoRouter.of(tester.element(find.byType(HomeScreen)));
        await tester.tap(find.byKey(const ValueKey('nav-plans')));
        await settle(tester);
        final grid = tester.widget<TrainingDayGrid>(
          find.byType(TrainingDayGrid),
        );
        expect(
          grid.days.map((d) => d['weekday']),
          orderedEquals([7, 1, 2, 3, 4, 5]),
        );
        expect(
          Directionality.of(tester.element(find.byType(TrainingDayGrid))),
          TextDirection.rtl,
        );
        for (final key in navigationIds) {
          final rect = tester.getRect(find.byKey(ValueKey('nav-$key')));
          expect(rect.bottom, lessThanOrEqualTo(h - bottom));
          expect(rect.height, greaterThanOrEqualTo(44));
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(w));
        }
        expect(
          tester.getTopLeft(find.byType(TrainingDayGrid)).dy,
          greaterThan(top),
        );
        final out = Platform.environment['TAMAREENI_IOS_PREVIEW'];
        if (out != null) {
          for (var i = 0; i < 8; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 60)),
            );
            await tester.pump(const Duration(milliseconds: 80));
          }
          await tester.runAsync(() async {
            final image =
                await (boundary.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary)
                    .toImage();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await Directory(out).create(recursive: true);
            await File('$out/ios-${w.toInt()}.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
        final legs = find.text('PUSH A');
        await tester.ensureVisible(legs);
        await tester.pumpAndSettle();
        await tester.tap(legs);
        await tester.pump();
        await tester.pumpAndSettle(const Duration(milliseconds: 16));
        await settle(tester);
        expect(router.canPop(), isTrue);
        await tester.dragFrom(Offset(w - 1, h / 2), Offset(-w * .83, 0));
        await settle(tester);
        expect(router.routerDelegate.currentConfiguration.uri.path, '/plans');
        expect(router.canPop(), isFalse);
        await tester.pumpWidget(const SizedBox.shrink());
        await settle(tester);
        await db.close();
        await tester.runAsync(() => root.delete(recursive: true));
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  }
}
