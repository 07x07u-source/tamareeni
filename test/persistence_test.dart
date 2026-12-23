import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:tamareeni/core/load_guide.dart';
import 'package:tamareeni/core/model.dart';
import 'package:tamareeni/data/database.dart';
import 'package:tamareeni/data/repository.dart';
import 'package:tamareeni/features/backup/backup_service.dart';
import 'package:timezone/data/latest.dart' as tz;

void main() {
  late Directory folder;
  late AppDatabase db;
  late Repository repo;
  setUp(() async {
    tz.initializeTimeZones();
    folder = await Directory.systemTemp.createTemp('tamareeni_test_');
    db = AppDatabase(NativeDatabase(File('${folder.path}/db.sqlite')));
    repo = Repository(db);
    await repo.seed();
    await repo.ensureSchedules();
  });
  test(
    'full and JSON backups restore device kilograms and daily task completion',
    () async {
      final data = await repo.read();
      final e = maps(data.days.first['exercises']).first;
      final date = dateKey(data.now());
      await repo.saveLoad(e, 20000, 1250, maximum: 60000);
      await repo.editDaily(date, (r) {
        r['recovery'] = true;
        r['checks'] = ['rest', 'plan', 'review'];
        r['custom'] = [
          {'id': 'task_one', 'title': 'راجع أحمالي', 'done': true},
        ];
      });
      await repo.editDaily(date, (_) {}, close: true);
      final service = BackupService(repo, folder);
      for (final type in ['full', 'json']) {
        final file = await service.export(type: type);
        await repo.change(loadPlanId(e), (r) => r['grams'] = 10000);
        await repo.editDaily(date, (r) => r['checks'] = <String>[]);
        await service.restore(await service.inspect(file));
        final restored = await repo.read();
        expect(restored.find(loadPlanId(e))!['grams'], 20000);
        expect(restored.find(loadPlanId(e))!['maxGrams'], 60000);
        expect(restored.find('daily_$date')!['closed'], true);
        expect(
          maps(restored.find('daily_$date')!['custom']).single['done'],
          true,
        );
      }
    },
  );
  test(
    'semantic corruption is rejected before replacing current data',
    () async {
      final service = BackupService(repo, folder);
      final data = await repo.read();
      final before = jsonEncode(data.rows);
      final broken = data.rows.map(copy).toList();
      broken.firstWhere((r) => r['id'] == 'profile')['height'] = 'invalid';
      final file = File('${folder.path}/bad-fields.json');
      await file.writeAsString(
        jsonEncode({
          'format': 'tamareeni',
          'version': 1,
          'schema': 2,
          'records': broken,
        }),
      );
      await expectLater(service.inspect(file), throwsA(isA<FormatException>()));
      expect(jsonEncode((await repo.read()).rows), before);
      final day = broken.firstWhere((r) => r['_kind'] == 'day');
      day['exercises'] = [
        {'id': 'bad'},
      ];
      expect(() => validateRows(broken), throwsA(isA<FormatException>()));
    },
  );
  test(
    'repeated photo merge keeps one record and stable content path',
    () async {
      final service = BackupService(repo, folder);
      final photo = File('${folder.path}/small.png');
      await photo.writeAsBytes(img.encodePng(img.Image(width: 10, height: 10)));
      await service.addPhoto(photo, '2026-11-29', '');
      final file = await service.export();
      await service.restore(await service.inspect(file), merge: true);
      final first = (await repo.read()).of('photo').single['file'];
      await repo.put('timer', {'id': 'timer', 'status': 'stopped'});
      await service.restore(await service.inspect(file), merge: true);
      final photos = (await repo.read()).of('photo');
      expect(photos.length, 1);
      expect(photos.single['file'], first);
    },
  );
  test('weekly photo date, note and pose survive full restore; shared image deletion preserves other records', () async {
    final service = BackupService(repo, folder);
    final picked = File('${folder.path}/picked.png');
    await picked.writeAsBytes(img.encodePng(img.Image(width: 12, height: 18)));
    await service.addPhoto(picked, '2026-11-21', 'أول أسبوع', pose: 'side');
    final original = (await repo.read()).of('photo').single;
    final exported = await service.export();
    await service.restore(await service.inspect(exported));
    var photos = (await repo.read()).of('photo');
    expect(photos.single['pose'], 'side');
    expect(photos.single['date'], '2026-11-21');
    expect(photos.single['note'], 'أول أسبوع');
    final stored = File('${folder.path}/${photos.single['file']}');
    expect(await stored.exists(), true);
    final shared = {
      ...photos.single,
      'id': 'shared-photo',
      'date': '2026-11-28',
    };
    await repo.put('photo', shared);
    await service.removePhoto(photos.single);
    expect(await stored.exists(), true);
    photos = (await repo.read()).of('photo');
    expect(photos.single['id'], 'shared-photo');
    await service.removePhoto(photos.single);
    expect(await stored.exists(), false);
    expect((await repo.read()).of('photo'), isEmpty);
    expect(original['file'], isNotEmpty);
  });
  test('a single confirmed side survives cancellation and full backup as partial work', () async {
    final data = await repo.read();
    final day = copy(data.days.last);
    final ex = maps(day['exercises']).firstWhere((e) => e['id'] == 'dead_bug');
    ex['targetSets'] = 1;
    day['exercises'] = [ex];
    final sessionId = await repo.start(day);
    var session = await repo.get(sessionId);
    final set = setsOf(session).single;
    await repo.completeSide(
      sessionId,
      'dead_bug',
      set['id'] as String,
      'right',
      {'right': 8, 'left': null},
    );
    session = await repo.get(sessionId);
    expect(setsOf(session).single['status'], 'draft');
    expect(isWork(setsOf(session).single), true);
    await repo.sessionStatus(sessionId, 'cancelled');
    expect((await repo.get(sessionId))['status'], 'partial');
    final backup = BackupService(repo, folder);
    final file = await backup.export();
    await backup.restore(await backup.inspect(file));
    final restored = setsOf(await repo.get(sessionId)).single;
    expect(confirmedSides(restored), ['right']);
    expect(restored['left'], isNull);
  });
  tearDown(() async {
    await db.close();
    await folder.delete(recursive: true);
  });
  Future<String> started() async {
    final data = await repo.read();
    return repo.start(data.days.first);
  }

  test(
    'fresh profile has no invented sessions, body weight or records',
    () async {
      final data = await repo.read();
      expect(data.sessions, isEmpty);
      expect(data.of('measurement'), isEmpty);
      expect(data.profile['referenceGrams'], 54000);
      expect(achievements(data.sessions, data.of('schedule')), isEmpty);
    },
  );
  test(
    'transactional completion is idempotent, restores after database reopen',
    () async {
      final id = await started();
      var s = await repo.get(id);
      final ex = maps(s['exercises']).first;
      final set = maps(ex['sets']).first;
      await Future.wait(
        List.generate(
          5,
          (_) => repo.editSet(id, ex['id'] as String, set['id'] as String, {
            'grams': 7500,
            'value': 12,
          }, complete: true),
        ),
      );
      await db.close();
      db = AppDatabase(NativeDatabase(File('${folder.path}/db.sqlite')));
      repo = Repository(db);
      s = await repo.get(id);
      expect(setsOf(s).where((r) => r['status'] == 'completed').length, 1);
      expect((await repo.read()).current!['id'], id);
      await repo.editSet(
        id,
        ex['id'] as String,
        set['id'] as String,
        {},
        complete: false,
      );
      expect(setsOf(await repo.get(id)).first['status'], 'draft');
    },
  );
  test(
    'copy remains draft; template edits preserve session snapshot',
    () async {
      final id = await started();
      final s = await repo.get(id);
      final ex = maps(s['exercises']).first;
      await repo.editSet(
        id,
        ex['id'] as String,
        maps(ex['sets']).first['id'] as String,
        {'grams': 15000, 'value': 10},
      );
      await repo.change(s['dayId'] as String, (d) {
        (d['exercises'] as List).first['name'] = 'edited';
        (d['exercises'] as List).first['targetSets'] = 3;
      });
      final saved = await repo.get(id);
      expect(maps(saved['exercises']).first['name'], ex['name']);
      expect(maps(saved['exercises']).first['targetSets'], 2);
      expect(setsOf(saved).first['status'], 'draft');
    },
  );
  test(
    'single ongoing session, cancel preserves confirmed work as partial',
    () async {
      final id = await started();
      final data = await repo.read();
      expect(await repo.start(data.days.last), id);
      final ex = maps((await repo.get(id))['exercises']).first;
      await repo.editSet(
        id,
        ex['id'] as String,
        maps(ex['sets']).first['id'] as String,
        {'grams': 20000, 'value': 10},
        complete: true,
      );
      await repo.sessionStatus(id, 'cancelled');
      expect((await repo.get(id))['status'], 'partial');
      expect((await repo.read()).current, isNull);
    },
  );
  test('rescheduling keeps one appointment, original date and explicit extra scope', () async {
    final data = await repo.read();
    final a = data.of('schedule').first;
    await repo.change(a['id'] as String, (r) => r['date'] = '2026-12-05');
    await repo.ensureSchedules();
    final again = await repo.read();
    expect(again.of('schedule').where((r) => r['id'] == a['id']).length, 1);
    expect(again.find(a['id'] as String)!['originalDate'], a['originalDate']);
    final sid = await repo.start(data.days.first);
    expect((await repo.get(sid))['scheduleId'], isNull);
  });
  test('full backup validates and restores photo bytes; repeat replacement never duplicates', () async {
    final service = BackupService(repo, folder);
    final source = File('${folder.path}/photo.png');
    await source.writeAsBytes(img.encodePng(img.Image(width: 8, height: 12)));
    await service.addPhoto(source, '2026-11-29', 'test');
    await started();
    final exported = await service.export();
    final count = (await repo.read()).rows.length;
    final preview = await service.inspect(exported);
    await service.restore(preview);
    expect((await repo.read()).rows.length, count);
    var data = await repo.read();
    expect(
      await File('${folder.path}/${data.of('photo').single['file']}').exists(),
      true,
    );
    await service.restore(await service.inspect(exported));
    data = await repo.read();
    expect(data.rows.length, count);
    expect(data.of('photo').length, 1);
  });
  test(
    'corrupt backup and zip traversal do not modify database or escape stage',
    () async {
      final before = jsonEncode((await repo.read()).rows);
      final file = File('${folder.path}/corrupt');
      await file.writeAsString('{broken');
      final service = BackupService(repo, folder);
      await expectLater(service.inspect(file), throwsA(anything));
      final zip = ZipEncoder().encode(
        Archive()..addFile(ArchiveFile('../escaped.txt', 1, [1])),
      );
      await file.writeAsBytes(zip);
      await expectLater(service.inspect(file), throwsA(isA<FormatException>()));
      expect(await File('${folder.path}/escaped.txt').exists(), false);
      expect(jsonEncode((await repo.read()).rows), before);
    },
  );
  test(
    'merge conflicts explicit; current deletion wins over older record',
    () async {
      final service = BackupService(repo, folder);
      await repo.put('measurement', {
        'id': 'm1',
        'date': '2026-11-29',
        'type': 'weight',
        'value': 55,
        'unit': 'kg',
        'note': '',
      });
      final exported = await service.export(type: 'json');
      await repo.remove('m1');
      final preview = await service.inspect(exported);
      await expectLater(
        service.restore(preview, merge: true),
        throwsA(isA<FormatException>()),
      );
      await service.restore(preview, merge: true, conflict: 'current');
      expect((await repo.read()).find('m1'), isNull);
    },
  );
  test(
    'data-only JSON omits photo references, CSV escapes notes and emits UTF8',
    () async {
      final service = BackupService(repo, folder);
      await repo.put('measurement', {
        'id': 'm1',
        'date': '2026-11-29',
        'type': 'weight',
        'value': 55,
        'unit': 'kg',
        'note': 'قول "صحيح", ثم\nسطر',
      });
      final file = await service.export(type: 'csv');
      final text = await file.readAsString();
      expect(text, contains('"قول ""صحيح"", ثم\nسطر"'));
      final json = await service.export(type: 'json');
      expect(
        (jsonDecode(await json.readAsString()) as Json)['includesPhotos'],
        false,
      );
    },
  );
  test('schema v1 upgrades in place and preserves existing rows', () async {
    final oldFile = File('${folder.path}/old.sqlite');
    final upgraded = AppDatabase(
      NativeDatabase(
        oldFile,
        setup: (database) {
          database.execute(
            'CREATE TABLE records (id TEXT NOT NULL PRIMARY KEY, kind TEXT NOT NULL, parent TEXT REFERENCES records(id), status TEXT NOT NULL DEFAULT \'\', payload TEXT NOT NULL, updated INTEGER NOT NULL)',
          );
          database.execute(
            "INSERT INTO records(id,kind,payload,updated) VALUES('old','profile','{}',1)",
          );
          database.userVersion = 1;
        },
      ),
    );
    try {
      final rows = await upgraded.select(upgraded.records).get();
      expect(rows.single.id, 'old');
      expect(rows.single.deleted, false);
    } finally {
      await upgraded.close();
    }
  });
}
