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
import 'package:tamareeni/core/playback.dart';
import 'package:tamareeni/data/database.dart';
import 'package:tamareeni/data/repository.dart';
import 'package:tamareeni/features/music/music_service.dart';
import 'package:tamareeni/ui/glass.dart';
import 'package:tamareeni/ui/home.dart';
import 'package:timezone/data/latest.dart' as tz;

import '../tool/capture_training_test.dart' show frames;
import 'music_gym_test.dart' show TestGymBridge, TestMusicPlayer, musicFixture;

void main() {
  late Repository repo;
  late AppDatabase db;
  late Directory root;
  late TestGymBridge bridge;
  late List<TestMusicPlayer> players;
  late GlobalKey boundary;
  MusicService? service;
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
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = Repository(db);
    await repo.seed();
    await repo.ensureSchedules();
    root = await Directory.systemTemp.createTemp('gym_music_ui_');
    bridge = TestGymBridge();
    players = [];
    boundary = GlobalKey();
    service = null;
    await repo.change('settings', (s) {
      s['reduced'] = true;
      s['onboarded'] = true;
    });
  });
  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });
  Future<GoRouter> mount(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          rootProvider.overrideWithValue(root),
          bridgeProvider.overrideWithValue(bridge),
          musicPlayerFactoryProvider.overrideWithValue(() {
            final player = TestMusicPlayer();
            players.add(player);
            return player;
          }),
        ],
        child: RepaintBoundary(key: boundary, child: const TamareeniApp.forTesting()),
      ),
    );
    await frames(tester);
    final context = tester.element(find.byType(HomeScreen));
    service = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(musicProvider);
    return GoRouter.of(context);
  }

  Future<void> shot(WidgetTester tester, String name) async {
    final out = Platform.environment['TAMAREENI_MUSIC_SCREENS'];
    if (out == null) return;
    await tester.runAsync(() async {
      await Directory(out).create(recursive: true);
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await render.toImage(pixelRatio: 2);
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await File('$out/$name.png').writeAsBytes(bytes.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets(
    'saved Spotify link creates one persistent player across every main destination',
    (tester) async {
      final router = await mount(tester);
      router.go('/music');
      await frames(tester);
      await shot(tester, 'music-empty');
      await tester.tap(find.byTooltip('إضافة أغنية أو قائمة'));
      await frames(tester);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'اسم الأغنية أو القائمة'),
        'قائمة النادي التجريبية',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'رابط YouTube أو Spotify'),
        'https://open.spotify.com/playlist/0123456789abcdefghijkl?si=test',
      );
      await tester.tap(find.text('حفظ الرابط'));
      await frames(tester);
      final play = find.text('تشغيل داخل تماريني');
      await tester.ensureVisible(play);
      await frames(tester);
      await tester.tap(play);
      await frames(tester);
      expect(players.length, 1);
      expect(players.single.loads, 1);
      expect(
        find.byKey(const ValueKey('test-official-player')),
        findsOneWidget,
      );
      await shot(tester, 'spotify-library');
      for (final route in [
        '/',
        '/plans',
        '/progress',
        '/nutrition',
        '/profile',
      ]) {
        router.go(route);
        await frames(tester);
        expect(players.single.loads, 1);
        expect(players.single.closed, false);
        for (final id in navigationIds) {
          expect(
            find.byKey(ValueKey('nav-$id')).hitTestable(),
            findsOneWidget,
            reason: route,
          );
        }
        expect(tester.takeException(), isNull, reason: route);
      }
      await shot(tester, 'spotify-with-navigation');
      await tester.tap(find.byTooltip('إغلاق مشغّل الموسيقى'));
      await frames(tester);
      expect(players.single.closed, true);
      expect(service!.current, isNull);
      await tester.pumpWidget(const SizedBox());
      await frames(tester);
    },
  );
  testWidgets(
    'YouTube keeps a visible 200px player; keyboard and small landscape pause it without clipping navigation',
    (tester) async {
      final row = musicFixture();
      await repo.put('music', row);
      final router = await mount(tester);
      await service!.start(row);
      await frames(tester);
      for (final size in [const Size(320, 568), const Size(390, 844)]) {
        tester.view.physicalSize = size;
        for (final scale in [1.0, 1.6]) {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await frames(tester);
          expect(
            tester
                .getSize(find.byKey(const ValueKey('test-official-player')))
                .height,
            200,
          );
          for (final id in navigationIds) {
            final nav = find.byKey(ValueKey('nav-$id'));
            expect(nav.hitTestable(), findsOneWidget);
            expect(tester.getRect(nav).bottom, lessThanOrEqualTo(size.height));
            expect(
              tester.getRect(nav).top,
              greaterThanOrEqualTo(
                tester
                    .getRect(find.byKey(const ValueKey('test-official-player')))
                    .bottom,
              ),
            );
          }
          expect(tester.takeException(), isNull, reason: '$size $scale');
        }
      }
      await shot(tester, 'youtube-visible-large');
      final fullscreenOwner = Object();
      await service!.pause();
      setFullscreenPlayback(fullscreenOwner, true);
      await frames(tester);
      expect(find.byKey(const ValueKey('test-official-player')), findsNothing);
      setFullscreenPlayback(fullscreenOwner, false);
      await frames(tester);
      expect(players.single.loads, 1);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await frames(tester);
      expect(players.single.pauses, greaterThan(0));
      expect(find.byKey(const ValueKey('test-official-player')), findsNothing);
      tester.view.resetViewInsets();
      tester.view.physicalSize = const Size(844, 390);
      await frames(tester);
      expect(find.byKey(const ValueKey('test-official-player')), findsNothing);
      expect(players.single.loads, 1);
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(390, 844);
      tester.platformDispatcher.textScaleFactorTestValue = 1;
      await frames(tester);
      final data = await repo.read();
      final id = await repo.start({
        ...data.days.first,
        'exercises': [
          data.of('exercise').firstWhere((e) => e['id'] == 'chest_press'),
        ],
      });
      router.go('/session/$id');
      await frames(tester);
      final weight = find.widgetWithText(TextField, 'وزن الجهاز (كجم)').first;
      await tester.ensureVisible(weight);
      await frames(tester);
      expect(weight.hitTestable(), findsOneWidget);
      await shot(tester, 'youtube-with-session');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await frames(tester);
    },
  );
  testWidgets(
    'gym controls require explicit activation, keep navigation inside and offer emergency exit without completing sets',
    (tester) async {
      final data = await repo.read();
      final id = await repo.start(data.days.first);
      final router = await mount(tester);
      router.go('/session/$id');
      await frames(tester);
      await tester.tap(find.byTooltip('وضع النادي'));
      await frames(tester);
      await shot(tester, 'gym-setup');
      await tester.tap(find.text('تفعيل وضع النادي'));
      await frames(tester);
      expect(bridge.pinned, true);
      expect(find.text('وضع النادي مفعّل'), findsOneWidget);
      router.go('/');
      await frames(tester);
      await tester.binding.handlePopRoute();
      await frames(tester);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(bridge.pinned, true);
      await shot(tester, 'gym-active-home');
      router.go('/session/$id');
      await frames(tester);
      await tester.tap(find.byTooltip('وضع النادي'));
      await frames(tester);
      await tester.tap(find.text('خروج اضطراري'));
      await frames(tester);
      await tester.tap(find.text('فك التثبيت'));
      await frames(tester);
      expect(bridge.pinned, false);
      expect(setsOf(await repo.get(id)).every((s) => !hasConfirmed(s)), true);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await frames(tester);
    },
  );
}
