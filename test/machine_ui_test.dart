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
import 'package:tamareeni/core/model.dart';
import 'package:tamareeni/data/database.dart';
import 'package:tamareeni/data/repository.dart';
import 'package:tamareeni/ui/home.dart';
import 'package:tamareeni/ui/exercise_video.dart';
import 'package:timezone/data/latest.dart' as tz;

import 'visual_test.dart' show settle;

void main() {
  setUpAll(() async {
    tz.initializeTimeZones();
    await initializeDateFormatting('ar');
    await (FontLoader(
      'Cairo',
    )..addFont(rootBundle.load('assets/fonts/Cairo.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  testWidgets(
    'new equipment search, movement setup, offline guidance and optional session fit compact screens and 200 percent text',
    (tester) async {
      final root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('machine_ui_'),
      ))!;
      final db = AppDatabase(NativeDatabase.memory());
      final repo = Repository(db);
      await repo.seed();
      final data = await repo.read();
      final id = await repo.start(
        data.days.firstWhere((d) => d['id'] == 'shoulders'),
      );
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final compact in [false, true]) {
        tester.view.physicalSize = compact
            ? const Size(320, 740)
            : const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = compact ? 2 : 1;
        await repo.change('settings', (s) {
          s['theme'] = compact ? 'light' : 'dark';
          s['reduced'] = true;
          s['onboarded'] = true;
        });
        final boundary = GlobalKey();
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
        Future<void> shot(String name) async {
          await settle(tester);
          expect(tester.takeException(), isNull, reason: '$compact $name');
          final out = Platform.environment['TAMAREENI_MACHINE_SCREENS'];
          if (out == null) return;
          await tester.runAsync(() async {
            final image =
                await (boundary.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary)
                    .toImage(pixelRatio: 1.5);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await Directory(out).create(recursive: true);
            await File(
              '$out/${compact ? 'compact-light-200' : 'dark'}-$name.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }

        router.go('/plans');
        await shot('plans');
        router.go('/day/legs');
        await shot('legs');
        router.go('/equipment');
        await shot('equipment');
        await tester.enterText(
          find.byKey(const ValueKey('equipment-search')),
          'Pectoral Fly',
        );
        await shot('equipment-search');
        expect(find.text('جهاز تفتيح الصدر والكتف الخلفي'), findsOneWidget);
        expect(find.text('جهاز دفع الأرجل'), findsNothing);
        router.go('/equipment/eq_pec_deck?exercise=pec_deck');
        await shot('movement-setup');
        expect(find.textContaining('ضبط خاص بحركة'), findsOneWidget);
        router.go('/exercise/rope_pushdown');
        await settle(tester);
        await tester.scrollUntilVisible(
          find.byType(LocalMovementPhotos),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await shot('offline-rope');
        expect(find.byType(LocalMovementPhotos), findsOneWidget);
        router.go('/exercise/supported_db_calf');
        await shot('supported-calf');
        router.go('/session/$id');
        await shot('session');
        final last = maps((await repo.get(id))['exercises']).last;
        final chip = find.widgetWithText(ChoiceChip, last['name'] as String);
        await tester.scrollUntilVisible(
          chip,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(chip);
        await settle(tester);
        final toggle = find.byType(SwitchListTile);
        await tester.scrollUntilVisible(
          toggle,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await shot('optional');
        await tester.tap(toggle);
        await settle(tester);
        expect(
          maps(maps((await repo.get(id))['exercises']).last['sets']).length,
          compact ? 0 : 1,
        );
        await shot('optional-changed');
        await tester.pumpWidget(const SizedBox());
        await settle(tester);
      }
      await db.close();
      await tester.runAsync(() => root.delete(recursive: true));
    },
  );
}
