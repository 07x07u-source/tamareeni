// ignore_for_file: invalid_use_of_visible_for_testing_member
// Real Flutter widget renders with an isolated in-memory demonstration database.
// No user data or release APK is modified by this capture tool.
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
import 'package:tamareeni/ui/daily_tasks.dart';
import 'package:tamareeni/ui/home.dart';
import 'package:tamareeni/ui/session.dart';
import 'package:timezone/data/latest.dart' as tz;

import '../test/load_guide_test.dart' show loadExercise, loadSession;

Future<void> frames(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 80));
  }
}

void main() {
  testWidgets('capture training and tasks from isolated demonstration data', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tz.initializeTimeZones();
    await initializeDateFormatting('ar');
    await (FontLoader(
      'Cairo',
    )..addFont(rootBundle.load('assets/fonts/Cairo.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('training_capture_'),
    ))!;
    final out = Directory(Platform.environment['TAMAREENI_TRAINING_SCREENS']!);
    await tester.runAsync(() => out.create(recursive: true));
    final db = AppDatabase(NativeDatabase.memory());
    final repo = Repository(db);
    await repo.seed();
    await repo.ensureSchedules();
    final now = (await repo.read()).now();
    final date = dateKey(now);
    final e = loadExercise();
    await repo.put(
      'session',
      loadSession(e, now.subtract(const Duration(days: 5)), id: 'old'),
    );
    await repo.put(
      'session',
      loadSession(e, now.subtract(const Duration(days: 2)), id: 'latest'),
    );
    final sessionId = await repo.start({
      ...(await repo.read()).days.first,
      'name': 'حصتي التدريبية',
      'exercises': [e],
    });
    for (final theme in ['dark', 'light']) {
      await repo.change('settings', (s) {
        s['theme'] = theme;
        s['reduced'] = true;
        s['onboarded'] = true;
      });
      await repo.editDaily(date, (r) {
        r['recovery'] = false;
        r['checks'] = ['plan'];
        r['closed'] = false;
        r['custom'] = [
          {'id': 'bag', 'title': 'جهّز حقيبة النادي', 'done': false},
        ];
      });
      final key = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(repo),
            rootProvider.overrideWithValue(root),
          ],
          child: RepaintBoundary(key: key, child: const TamareeniApp.forTesting()),
        ),
      );
      await frames(tester);
      final router = GoRouter.of(tester.element(find.byType(HomeScreen)));
      Future<void> shot(String name) async {
        await frames(tester);
        expect(tester.takeException(), isNull, reason: '$theme $name');
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 2);
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!;
          await File('${out.path}/$theme-$name.png')
              .writeAsBytes(bytes.buffer.asUint8List());
          image.dispose();
        });
        debugPrint('Captured $theme-$name');
      }

      await shot('home');
      await tester.ensureVisible(find.byType(DailySummary));
      await shot('home-tasks');
      router.go('/session/$sessionId');
      await shot('session');
      await tester.ensureVisible(find.text('كيف أسجل هذه المجموعة؟'));
      await tester.tap(find.text('كيف أسجل هذه المجموعة؟'));
      await shot('session-help');
      await tester.tap(find.text('كيف أسجل هذه المجموعة؟'));
      await frames(tester);
      await tester.ensureVisible(find.byTooltip('إعداد الحمل بالكيلوجرام'));
      await shot('session-load');
      await tester.tap(find.byTooltip('إعداد الحمل بالكيلوجرام'));
      await shot('load-config');
      await tester.tap(find.text('رجوع'));
      await frames(tester);
      await tester.ensureVisible(find.byType(SetEditor).first);
      await shot('session-sets');
      router.go('/tasks');
      await shot('daily-tasks');
      await repo.editDaily(date, (r) {
        r['recovery'] = true;
        r['checks'] = ['rest', 'plan', 'review'];
        (r['custom'] as List).first['done'] = true;
      });
      await repo.editDaily(date, (_) {}, close: true);
      await shot('daily-closed');
      router.go('/loads');
      await shot('loads');
      await tester.pumpWidget(const SizedBox());
      await frames(tester);
    }
    await db.close();
    await tester.runAsync(() => root.delete(recursive: true));
  });
}
