import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamareeni/core/model.dart';
import 'package:tamareeni/core/platform.dart';
import 'package:tamareeni/core/playback.dart';
import 'package:tamareeni/data/database.dart';
import 'package:tamareeni/data/repository.dart';
import 'package:tamareeni/features/backup/backup_service.dart';
import 'package:tamareeni/features/gym/gym_service.dart';
import 'package:tamareeni/features/music/music_model.dart';
import 'package:tamareeni/features/music/music_player.dart';
import 'package:tamareeni/features/music/music_service.dart';
import 'package:tamareeni/features/video/video_session.dart';
import 'package:timezone/data/latest.dart' as tz;

class TestGymBridge extends AndroidBridge {
  bool pinned = false,
      supported = true,
      pinOnStart = true,
      startFails = false,
      stopFails = false;
  int starts = 0, stops = 0;
  @override
  Future<Json> gymState() async => {'supported': supported, 'pinned': pinned};
  @override
  Future<Json> startGym() async {
    starts++;
    if (startFails) throw StateError('native failure');
    pinned = pinOnStart;
    return gymState();
  }

  @override
  Future<void> stopGym() async {
    stops++;
    if (stopFails) throw StateError('native failure');
    pinned = false;
  }
}

class TestMusicPlayer extends MusicPlayer {
  int loads = 0, pauses = 0;
  bool closed = false;
  final Completer<void>? loading;
  TestMusicPlayer({this.loading});
  @override
  Future<void> initialize(MusicLink link) async {
    loads++;
    if (loading != null) await loading!.future;
    if (!closed) {
      phase = ClipPhase.ready;
      notifyListeners();
    }
  }

  @override
  Future<void> pause() async {
    pauses++;
    if (!closed) {
      phase = ClipPhase.paused;
      notifyListeners();
    }
  }

  @override
  Widget view(BuildContext context) => const ColoredBox(
    key: ValueKey('test-official-player'),
    color: Colors.black,
    child: Center(
      child: Text(
        'مشغّل تجريبي للاختبار',
        style: TextStyle(color: Colors.white),
      ),
    ),
  );
  @override
  void dispose() {
    closed = true;
    super.dispose();
  }
}

Json musicFixture({String provider = 'youtube'}) => {
  'id': 'music_one',
  'title': 'قائمتي التجريبية',
  ...parseMusicLink(
    provider == 'spotify'
        ? 'https://open.spotify.com/track/0123456789abcdefghijkl'
        : 'https://www.youtube.com/watch?v=p5dCqF7wWUw',
  ).toJson(),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('official music links normalize tracking and isolate provider IDs', () {
    expect(
      parseMusicLink('https://youtu.be/p5dCqF7wWUw?si=tracking').url,
      'https://www.youtube.com/watch?v=p5dCqF7wWUw',
    );
    expect(
      parseMusicLink('https://www.youtube.com/shorts/p5dCqF7wWUw').mediaId,
      'p5dCqF7wWUw',
    );
    expect(
      parseMusicLink(
        'https://music.youtube.com/playlist?list=PL0123456789abcdef',
      ).type,
      'playlist',
    );
    expect(
      parseMusicLink(
        'https://open.spotify.com/intl-ar/playlist/0123456789abcdefghijkl?si=tracking',
      ).url,
      'https://open.spotify.com/playlist/0123456789abcdefghijkl',
    );
    for (final input in [
      'http://youtu.be/p5dCqF7wWUw',
      'https://youtube.com.evil.test/watch?v=p5dCqF7wWUw',
      'https://youtube.com@evil.test/watch?v=p5dCqF7wWUw',
      'javascript:alert(1)',
      'https://youtu.be/abc',
      'https://open.spotify.com/track/<script>',
      'https://spotify.link/short',
      'https://www.youtube.com/watch?v=%3Cscript%3E',
    ]) {
      expect(() => parseMusicLink(input), throwsFormatException, reason: input);
    }
    expect(
      () => validateMusicRecord({...musicFixture(), 'provider': 'spotify'}),
      throwsFormatException,
    );
  });
  test('generated official player JavaScript executes ready pause state and error contracts', () async {
    final folder = await Directory.systemTemp.createTemp('music_scripts_');
    try {
      for (final entry in {
        'youtube-video': MusicLink('youtube', 'video', 'p5dCqF7wWUw'),
        'youtube-playlist': MusicLink(
          'youtube',
          'playlist',
          'PL0123456789abcdef',
        ),
        'spotify-track': MusicLink(
          'spotify',
          'track',
          '0123456789abcdefghijkl',
        ),
        'spotify-playlist': MusicLink(
          'spotify',
          'playlist',
          '0123456789abcdefghijkl',
        ),
      }.entries) {
        await File('${folder.path}/${entry.key}.html')
            .writeAsString(musicDocument(entry.value));
      }
      final result = Process.runSync('node', [
        File('tool/verify_music_documents.cjs').absolute.path,
        folder.path,
      ]);
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
      expect(RegExp('PASS ').allMatches(result.stdout as String).length, 4);
    } finally {
      await folder.delete(recursive: true);
    }
  });
  test('music replacement pauses and disposes the old player and ignores stale initialization', () async {
    final gate = Completer<void>();
    final first = TestMusicPlayer(loading: gate), second = TestMusicPlayer();
    final pool = [first, second];
    final service = MusicService(() => pool.removeAt(0));
    final pending = service.start(musicFixture());
    await Future<void>.delayed(Duration.zero);
    await service.start(musicFixture(provider: 'spotify'));
    gate.complete();
    await pending;
    expect(first.closed, true);
    expect(first.pauses, greaterThan(0));
    expect(service.player, same(second));
    service.didChangeAppLifecycleState(AppLifecycleState.paused);
    await Future<void>.delayed(Duration.zero);
    expect(second.pauses, greaterThan(0));
    await service.close();
    expect(second.closed, true);
    expect(service.current, isNull);
    service.dispose();
  });
  test(
    'only other players pause when a tutorial or music claims playback',
    () async {
      final a = Object(), b = Object();
      var aPauses = 0, bPauses = 0;
      registerPlayback(a, () async {
        aPauses++;
      });
      registerPlayback(b, () async {
        bPauses++;
      });
      await claimPlayback(a);
      expect(aPauses, 0);
      expect(bPauses, 1);
      await claimPlayback(b);
      expect(aPauses, 1);
      unregisterPlayback(a);
      unregisterPlayback(b);
      setFullscreenPlayback(a, true);
      setFullscreenPlayback(b, true);
      setFullscreenPlayback(a, false);
      expect(fullscreenPlaybackOwner.value, same(b));
      setFullscreenPlayback(b, false);
      expect(fullscreenPlaybackOwner.value, isNull);
    },
  );
  group('gym native state and local persistence', () {
    late AppDatabase db;
    late Repository repo;
    late TestGymBridge bridge;
    late GymService gym;
    late Directory folder;
    late DateTime clock;
    setUp(() async {
      tz.initializeTimeZones();
      db = AppDatabase(NativeDatabase.memory());
      repo = Repository(db);
      await repo.seed();
      bridge = TestGymBridge();
      clock = DateTime(2026, 12, 1);
      gym = GymService(repo, bridge, clock: () => clock);
      folder = await Directory.systemTemp.createTemp('gym_music_');
    });
    tearDown(() async {
      gym.dispose();
      await db.close();
      await folder.delete(recursive: true);
    });
    Future<String> start() async => repo.start((await repo.read()).days.first);
    test('screen pinning is reported only after native confirmation and cancellation times out', () async {
      bridge.pinOnStart = false;
      final id = await start();
      await gym.enable(id);
      expect(gym.enabled, true);
      expect(gym.pinned, false);
      expect(gym.pending, true);
      clock = clock.add(const Duration(seconds: 21));
      await gym.reconcile();
      expect(gym.enabled, false);
      expect(bridge.stops, 1);
    });
    test('confirmed pin follows active session and finishing partial work releases it honestly', () async {
      final id = await start();
      await gym.enable(id);
      expect(gym.pinned, true);
      await repo.sessionStatus(id, 'paused');
      await gym.reconcile();
      expect(gym.enabled, true);
      await repo.sessionStatus(id, 'partial');
      for (var i = 0; i < 30 && gym.enabled; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(gym.enabled, false);
      expect(bridge.pinned, false);
      expect((await repo.get(id))['status'], 'partial');
    });
    test('manual OS unpin is detected and completed sessions cannot enable pinning', () async {
      final id = await start();
      await gym.enable(id);
      bridge.pinned = false;
      await gym.reconcile();
      expect(gym.enabled, false);
      await repo.sessionStatus(id, 'partial');
      await expectLater(gym.enable(id), throwsStateError);
      expect(bridge.starts, 1);
    });
    test('native failure never claims a pin and a failed stop retains the exit warning', () async {
      final id = await start();
      bridge.startFails = true;
      await expectLater(gym.enable(id), throwsStateError);
      expect(gym.enabled, false);
      bridge.startFails = false;
      await gym.enable(id);
      bridge.stopFails = true;
      await expectLater(gym.stop(), throwsStateError);
      expect(gym.pinned, true);
      expect(gym.error, isNotNull);
      bridge.stopFails = false;
      await gym.stop();
      expect(gym.enabled, false);
    });
    test('restoring a real OS pin attaches to the active session and clears an orphan', () async {
      final id = await start();
      bridge.pinned = true;
      await gym.restore();
      expect(gym.sessionId, id);
      await gym.stop();
      await repo.sessionStatus(id, 'partial');
      bridge.pinned = true;
      await gym.restore();
      expect(bridge.pinned, false);
    });
    test('full and JSON backups preserve music titles and canonical links and reject mismatches', () async {
      final row = musicFixture(provider: 'spotify');
      await repo.put('music', row);
      final service = BackupService(repo, folder);
      for (final kind in ['json', 'full']) {
        final file = await service.export(type: kind);
        await repo.remove(row['id'] as String);
        await service.restore(await service.inspect(file));
        expect((await repo.read()).of('music').single['url'], row['url']);
      }
      final rows = (await repo.read()).rows.map(copy).toList();
      rows.firstWhere((r) => r['_kind'] == 'music')['mediaId'] = 'tampered';
      expect(() => validateRows(rows), throwsFormatException);
    });
  });
}
