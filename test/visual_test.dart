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
import 'package:tamareeni/ui/glass.dart';
import 'package:tamareeni/ui/home.dart';
import 'package:tamareeni/ui/session.dart';
import 'package:tamareeni/ui/visuals.dart';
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
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late Repository repo;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = Repository(db);
    await repo.seed();
  });
  tearDown(() async {
    await db.close();
  });
  setUpAll(() async {
    await (FontLoader(
      'Cairo',
    )..addFont(rootBundle.load('assets/fonts/Cairo.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    tz.initializeTimeZones();
    await initializeDateFormatting('ar');
  });

  testWidgets(
    'guided exercise switching preserves actual saved decimal inputs',
    (tester) async {
      debugPrint('Guided: fixture ready');
      final data = await repo.read();
      debugPrint('Guided: read');
      final id = await repo.start(data.find('legs')!);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [repositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(
            builder: (c, child) => MediaQuery(
              data: MediaQuery.of(c).copyWith(disableAnimations: true),
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: child!,
              ),
            ),
            home: SessionScreen(id: id),
          ),
        ),
      );
      await settle(tester);
      debugPrint('Guided: mounted');
      final input = find.widgetWithText(TextField, 'وزن الجهاز (كجم)').first;
      await tester.ensureVisible(input);
      await tester.enterText(input, '٧٫٥');
      await settle(tester);
      final second = find.widgetWithText(ChoiceChip, 'ثني الركبتين جالسًا');
      await tester.dragUntilVisible(
        second,
        find.byType(ListView).first,
        const Offset(0, 300),
      );
      await tester.tap(second);
      await settle(tester);
      expect(
        tester.widget<ExerciseThumb>(find.byType(ExerciseThumb)).id,
        'leg_curl',
      );
      final first = find.widgetWithText(ChoiceChip, 'دفع الأرجل');
      await tester.dragUntilVisible(
        first,
        find.byType(ListView).first,
        const Offset(0, 300),
      );
      await tester.tap(first);
      await settle(tester);
      final restored = tester.widget<TextField>(
        find.widgetWithText(TextField, 'وزن الجهاز (كجم)').first,
      );
      expect(restored.controller!.text, '٧٫٥');
      expect(setsOf(await repo.get(id)).first['grams'], 7500);
      expect(setsOf(await repo.get(id)).first['status'], 'draft');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
    },
  );

  testWidgets(
    'visual routes and tutorial tabs fit dark/light 360px and large text',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await repo.ensureSchedules();
      debugPrint('Visual routes: seeded');
      final root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('tamareeni_visual_'),
      ))!;
      for (final theme in ['dark', 'light']) {
        for (final scale in [1.0, 1.6]) {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await repo.change('settings', (s) {
            s['theme'] = theme;
            s['reduced'] = true;
            s['onboarded'] = true;
          });
          debugPrint('Visual routes: settings applied');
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
          debugPrint('Visual routes: app mounted');
          final router = GoRouter.of(tester.element(find.byType(HomeScreen)));
          for (final route in [
            '/',
            '/plans',
            '/progress',
            '/training-report',
            '/ramp',
            '/recovery',
            '/muscles?exercise=chest_press',
            '/day/ppl_legs_b',
            '/photos',
            '/history',
            '/profile',
            '/tasks',
            '/loads',
            '/music',
            '/library',
            '/muscles',
            '/backup',
            '/reminders',
            '/setup',
            '/day/legs',
            '/exercise/single_arm_cable_lateral_raise',
            '/exercise/side_plank',
            '/exercise/leg_press',
          ]) {
            router.go(route);
            await settle(tester);
            // Large text deliberately gives the home banner's image space to
            // its title; exercise tutorials must still expose their player.
            if (route.contains('/exercise/')) {
              expect(find.byType(ExercisePlayer), findsOneWidget);
              expect(
                find.byKey(const ValueKey('load-exercise-video')),
                findsOneWidget,
              );
            } else if (route == '/' &&
                (await repo.read()).now().weekday == DateTime.saturday) {
              expect(find.text('عرض يوم الراحة'), findsOneWidget);
              expect(find.text('ابدأ تمرين اليوم'), findsNothing);
            } else if (route == '/plans' ||
                route.startsWith('/day/') ||
                (route == '/' && scale == 1)) {
              expect(find.byType(ExercisePoster), findsWidgets);
            }
            expect(
              tester.takeException(),
              isNull,
              reason: '$theme $scale $route',
            );
            final output = Platform.environment['TAMAREENI_SCREENSHOTS'];
            if (output != null) {
              await tester.runAsync(() async {
                debugPrint('Visual check $route: capturing');
                final render =
                    boundary.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary;
                final image = await render.toImage(pixelRatio: 2);
                final png = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                final name = route == '/'
                    ? 'home'
                    : route.replaceAll(RegExp(r'[/=?]'), '-').substring(1);
                await Directory(output).create(recursive: true);
                await File(
                  '$output/visual-$theme-$name${scale > 1 ? '-large' : ''}.png',
                ).writeAsBytes(png!.buffer.asUint8List());
                image.dispose();
                debugPrint('Visual check $route: captured');
              });
            }
            if (route.contains('/exercise/')) {
              await tester.tap(find.text('أدائي'));
              await settle(tester);
              expect(find.text('الأداء والتقدم'), findsOneWidget);
              expect(find.byType(ExercisePlayer), findsNothing);
              expect(tester.takeException(), isNull);
            }
          }
          await tester.pumpWidget(const SizedBox());
          await settle(tester);
        }
      }
      await tester.runAsync(() => root.delete(recursive: true));
    },
  );
  testWidgets('home and plans fit landscape and tablet viewports', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await repo.change('settings', (s) {
      s['reduced'] = true;
      s['onboarded'] = true;
    });
    await repo.ensureSchedules();
    for (final size in [const Size(800, 400), const Size(800, 1280)]) {
      tester.view.physicalSize = size;
      final boundary = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(repo),
            rootProvider.overrideWithValue(Directory.systemTemp),
          ],
          child: RepaintBoundary(
            key: boundary,
            child: const TamareeniApp.forTesting(),
          ),
        ),
      );
      await settle(tester);
      final router = GoRouter.of(tester.element(find.byType(HomeScreen)));
      for (final route in ['/', '/plans']) {
        router.go(route);
        await settle(tester);
        expect(tester.takeException(), isNull, reason: '$size $route');
        if (route == '/' &&
            (await repo.read()).now().weekday == DateTime.saturday) {
          expect(find.text('عرض يوم الراحة'), findsOneWidget);
          expect(find.text('ابدأ تمرين اليوم'), findsNothing);
        } else {
          expect(find.byType(ExercisePoster), findsWidgets);
        }
        final output = Platform.environment['TAMAREENI_SCREENSHOTS'];
        if (output != null) {
          await tester.runAsync(() async {
            final render =
                boundary.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final image = await render.toImage(pixelRatio: 1);
            final bytes = (await image.toByteData(
              format: ui.ImageByteFormat.png,
            ))!;
            await Directory(output).create(recursive: true);
            await File(
              '$output/${size.height < 500 ? 'landscape' : 'tablet'}-${route == '/' ? 'home' : 'plans'}.png',
            ).writeAsBytes(bytes.buffer.asUint8List());
            image.dispose();
          });
        }
      }
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
    }
  });
  testWidgets(
    'switching sections preserves scrolling and Android back returns home',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await repo.change('settings', (s) {
        s['reduced'] = true;
        s['onboarded'] = true;
      });
      await repo.ensureSchedules();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(repo),
            rootProvider.overrideWithValue(Directory.systemTemp),
          ],
          child: const TamareeniApp.forTesting(),
        ),
      );
      await settle(tester);
      final homeList = find
          .descendant(
            of: find.byType(HomeScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.drag(homeList, const Offset(0, -350));
      await settle(tester);
      final before = tester.state<ScrollableState>(homeList).position.pixels;
      expect(before, greaterThan(0));
      await tester.tap(find.byKey(const ValueKey('nav-plans')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('nav-home')));
      await settle(tester);
      expect(
        tester.state<ScrollableState>(homeList).position.pixels,
        closeTo(before, 1),
      );
      await tester.tap(find.byKey(const ValueKey('nav-progress')));
      await settle(tester);
      expect(tester.widget<TamareeniNav>(find.byType(TamareeniNav)).index, 3);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(tester.widget<TamareeniNav>(find.byType(TamareeniNav)).index, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
    },
  );
}
