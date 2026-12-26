import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tamareeni/app/app.dart';
import 'package:tamareeni/app/providers.dart';
import 'package:tamareeni/core/model.dart';
import 'package:tamareeni/data/database.dart';
import 'package:tamareeni/data/repository.dart';
import 'package:tamareeni/ui/glass.dart';
import 'package:tamareeni/ui/session.dart';
import 'package:timezone/data/latest.dart' as tz;

Future<void> settle(WidgetTester tester) async {
  // SQLite and shader assets can complete on real I/O while widget time is fake.
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    if (!tester.binding.hasScheduledFrame) return;
  }
  await tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 3),
  );
}

void main() {
  late Repository repo;
  late AppDatabase db;
  late Directory root;
  setUp(() async {
    final fonts = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo.ttf'));
    await fonts.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    tz.initializeTimeZones();
    await initializeDateFormatting('ar');
    root = await Directory.systemTemp.createTemp('tamareeni_ui_');
    db = AppDatabase(NativeDatabase.memory());
    repo = Repository(db);
    await repo.seed();
    await repo.ensureSchedules();
  });
  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });
  Widget scope(Widget child) => ProviderScope(
    overrides: [
      repositoryProvider.overrideWithValue(repo),
      rootProvider.overrideWithValue(root),
    ],
    child: child,
  );
  testWidgets('confirming right side preserves left as unperformed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final data = await repo.read();
    final day = copy(data.days.last);
    day['exercises'] = [
      maps(day['exercises']).firstWhere((e) => e['id'] == 'full_side_plank')
        ..['targetSets'] = 1,
    ];
    final id = await repo.start(day);
    await tester.pumpWidget(
      scope(
        MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: SessionScreen(id: id),
          ),
        ),
      ),
    );
    await settle(tester);
    final right = find.widgetWithText(TextField, 'يمين · ثوانٍ');
    await tester.ensureVisible(right);
    await tester.enterText(right, '١٥');
    await settle(tester);
    final confirmRight = find.text('تأكيد اليمين');
    await tester.ensureVisible(confirmRight);
    await tester.tap(confirmRight);
    await settle(tester);
    final set = setsOf(await repo.get(id)).single;
    expect(confirmedSides(set), ['right']);
    expect(set['left'], isNull);
    expect(set['status'], 'draft');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  });
  testWidgets(
    'five destinations, first-run empty states, dark/light and large text at 360px',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final scale in [1.0, 1.6]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        for (final theme in ['dark', 'light']) {
          final boundary = GlobalKey();
          await repo.change('settings', (s) {
            s['theme'] = theme;
            s['reduced'] = true;
          });
          await tester.pumpWidget(
            scope(
              MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: RepaintBoundary(
                  key: boundary,
                  child: const TamareeniApp.forTesting(),
                ),
              ),
            ),
          );
          await settle(tester);
          expect(tester.takeException(), isNull);
          for (final label in [
            'التمارين',
            'التغذية',
            'التقدم',
            'المزيد',
            'الرئيسية',
          ]) {
            final target = find.byKey(
              ValueKey('nav-${navigationIds[navigationLabels.indexOf(label)]}'),
            );
            await tester.tap(target);
            await settle(tester);
            expect(tester.takeException(), isNull, reason: '$theme $label');
            final screenshotRoot =
                Platform.environment['TAMAREENI_SCREENSHOTS'];
            if (screenshotRoot != null) {
              for (var attempt = 0; attempt < 20; attempt++) {
                await tester.runAsync(
                  () => Future<void>.delayed(const Duration(milliseconds: 80)),
                );
                await settle(tester);
                if (tester
                    .widgetList<RawImage>(find.byType(RawImage))
                    .every((i) => i.image != null)) {
                  break;
                }
              }
              expect(
                tester
                    .widgetList<RawImage>(find.byType(RawImage))
                    .every((i) => i.image != null),
                isTrue,
              );
              final names = {
                'التمارين': 'plans',
                'التغذية': 'nutrition',
                'التقدم': 'progress',
                'المزيد': 'profile',
                'الرئيسية': 'home',
              };
              await tester.runAsync(() async {
                final render =
                    boundary.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary;
                final image = await render.toImage(pixelRatio: 2);
                final bytes = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                await Directory(screenshotRoot).create(recursive: true);
                await File(
                  '$screenshotRoot/$theme-${names[label]}${scale > 1 ? '-large' : ''}.png',
                ).writeAsBytes(bytes!.buffer.asUint8List());
                image.dispose();
              });
            }
          }
          await tester.pumpWidget(const SizedBox());
          await settle(tester);
        }
      }
    },
  );
  testWidgets(
    'decimal entry keeps focus across autosave and completion updates the existing set',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final data = await repo.read();
      final id = await repo.start(data.days.first);
      await tester.pumpWidget(
        scope(
          MaterialApp(
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: SessionScreen(id: id),
            ),
          ),
        ),
      );
      await settle(tester);
      final weight = find.widgetWithText(TextField, 'وزن الجهاز (كجم)').first;
      await tester.ensureVisible(weight);
      await tester.enterText(weight, '٧٫٥');
      await settle(tester);
      final reps = find.widgetWithText(TextField, 'العدات الفعلية').first;
      await tester.ensureVisible(reps);
      await tester.enterText(reps, '12');
      await settle(tester);
      final set = setsOf(await repo.get(id)).first;
      expect(set['grams'], 7500);
      expect(set['status'], 'draft');
      final confirm = find.text('تأكيد الإتمام').first;
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await settle(tester);
      expect(
        setsOf(await repo.get(id))
            .where((s) => s['status'] == 'completed')
            .length,
        1,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
    },
  );
}
