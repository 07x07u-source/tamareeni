import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamareeni/data/seed.dart';
import 'package:tamareeni/features/video/video_catalog.dart';
import 'package:tamareeni/features/video/video_session.dart';
import 'package:tamareeni/ui/exercise_video.dart';
import 'package:tamareeni/ui/posters.dart';

class FakeVideoSession extends ExerciseVideoSession {
  int loads = 0, pauses = 0, createdViews = 0, disposedViews = 0;
  bool closed = false;
  bool fullscreen = false;
  @override
  bool get isFullscreen => fullscreen;
  ExerciseVideo? loaded;
  @override
  Future<void> initialize(ExerciseVideo video) async {
    loads++;
    loaded = video;
    phase = ClipPhase.ready;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    pauses++;
    phase = ClipPhase.paused;
    notifyListeners();
  }

  @override
  Widget view(BuildContext context) => FakeNativeView(owner: this);
  void fail() {
    phase = ClipPhase.failed;
    errorCode = 101;
    notifyListeners();
  }

  @override
  void dispose() {
    closed = true;
    super.dispose();
  }
}

// Like a platform view, this owns resources created once at mount time. Merely
// changing a controller property on the same element cannot recreate them.
class FakeNativeView extends StatefulWidget {
  final FakeVideoSession owner;
  const FakeNativeView({required this.owner, super.key});
  @override
  State<FakeNativeView> createState() => _FakeNativeViewState();
}

class _FakeNativeViewState extends State<FakeNativeView> {
  late final FakeVideoSession originalOwner;
  @override
  void initState() {
    super.initState();
    originalOwner = widget.owner;
    originalOwner.createdViews++;
  }

  @override
  void dispose() {
    originalOwner.disposedViews++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: Colors.black,
    child: Center(
      child: Text('مشغّل الاختبار', style: TextStyle(color: Colors.white)),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader(
      'Cairo',
    )..addFont(rootBundle.load('assets/fonts/Cairo.ttf'))).load();
  });
  test('all 23 built-in exercises have a valid publisher video and stable identity', () {
    expect(
      exerciseVideos.keys.toSet().intersection(
        seedExercises().map((e) => e['id'] as String).toSet(),
      ),
      seedExercises().map((e) => e['id']).toSet(),
    );
    for (final video in exerciseVideos.values) {
      expect(RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(video.id), isTrue);
      expect(video.author, isNotEmpty);
      expect(video.watchUrl.scheme, 'https');
      expect(video.watchUrl.host, 'www.youtube.com');
      final document = youtubeDocument(video);
      expect(document, contains('https://www.youtube-nocookie.com'));
      expect(document, contains("origin:'$videoAppOrigin'"));
      expect(document, contains('strict-origin-when-cross-origin'));
      expect(document, contains("videoId:'${video.id}'"));
    }
    expect(
      () => youtubeDocument(
        const ExerciseVideo('<script>', 'invalid', 'invalid'),
      ),
      throwsFormatException,
    );
    expect(exerciseVideos['side_plank']!.title, 'Modified Side Plank');
    expect(exerciseVideos['leg_curl']!.title, contains('Seated'));
  });
  testWidgets('all offline preview photos decode', (tester) async {
    await tester.runAsync(() async {
      for (final id in posterIds) {
        final bytes = await rootBundle.load('assets/posters/${id}_0.jpg');
        final codec = await ui.instantiateImageCodec(
          bytes.buffer.asUint8List(),
        );
        final frame = await codec.getNextFrame();
        expect(frame.image.width, greaterThan(100));
        frame.image.dispose();
        codec.dispose();
      }
    });
  });
  testWidgets(
    'video is lazy, retries on failure, pauses in background, and releases resources',
    (tester) async {
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final sessions = <FakeVideoSession>[];
      final ex = seedExercises().first;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ExercisePlayer(
                exercise: ex,
                sessionFactory: () {
                  final s = FakeVideoSession();
                  sessions.add(s);
                  return s;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        sessions,
        isEmpty,
        reason: 'No WebView/network before user starts the video',
      );
      await tester.tap(find.byKey(const ValueKey('load-exercise-video')));
      await tester.pump();
      expect(sessions.single.loads, 1);
      expect(sessions.single.createdViews, 1);
      expect(sessions.single.loaded!.id, exerciseVideos[ex['id']]!.id);
      expect(find.text('مشغّل الاختبار'), findsOneWidget);
      sessions.first.fail();
      await tester.pump();
      expect(
        find.byKey(const ValueKey('retry-exercise-video')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('retry-exercise-video')));
      await tester.pump();
      expect(sessions.length, 2);
      expect(sessions.first.closed, isTrue);
      expect(sessions.first.disposedViews, 1);
      expect(sessions.last.createdViews, 1);
      // A native fullscreen route covers the inline route. Its disabled
      // TickerMode must not pause the very video shown on the new route.
      final context = tester.element(find.byType(ExercisePlayer));
      sessions.last.fullscreen = true;
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => const Scaffold(body: Text('فيديو بملء الشاشة')),
        ),
      );
      await tester.pumpAndSettle();
      expect(sessions.last.pauses, 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(sessions.last.pauses, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(
        sessions.last.phase,
        ClipPhase.paused,
        reason: 'No automatic playback on return',
      );
      Navigator.of(context).pop();
      sessions.last.fullscreen = false;
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      expect(sessions.last.closed, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
