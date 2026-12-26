import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:tamareeni/core/load_guide.dart';
import 'package:tamareeni/core/model.dart';
import 'package:tamareeni/data/database.dart';
import 'package:tamareeni/data/machine_plan.dart';
import 'package:tamareeni/data/ppl_catalog.dart';
import 'package:tamareeni/data/repository.dart';
import 'package:tamareeni/data/seed.dart';
import 'package:tamareeni/features/backup/backup_service.dart';
import 'package:tamareeni/features/video/machine_media.dart';
import 'package:tamareeni/features/video/video_catalog.dart';
import 'package:timezone/data/latest.dart' as tz;

void main() {
  late AppDatabase db;
  late Repository repo;
  late Directory root;
  setUpAll(tz.initializeTimeZones);
  setUp(() async {
    root = await Directory.systemTemp.createTemp('machines_v2_');
    db = AppDatabase(NativeDatabase.memory());
    repo = Repository(db, archiveRoot: root);
    await repo.archive!.bootstrap();
  });
  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });
  Json exercise(String id) =>
      machineExercises().firstWhere((e) => e['id'] == id);

  test('four exact seven-slot days, 12 leg sets and an optional seventh Friday slot', () {
    final days = machineDays(machineExercises());
    expect(days.map((d) => d['weekday']), [6, 1, 3, 5]);
    expect(days.map((d) => maps(d['exercises']).length), everyElement(7));
    expect(requiredTotal(days.first), 12);
    expect(requiredTotal(days.last), 10);
    expect(maps(days.last['exercises']).last['id'], 'cable_external_rotation');
    expect(maps(days.last['exercises']).last['enabled'], false);
    final prescriptions = [
      [
        [2, 10, 12, 120],
        [2, 10, 15, 90],
        [2, 10, 15, 120],
        [2, 10, 15, 90],
        [2, 12, 20, 90],
        [1, 12, 20, 60],
        [1, 12, 20, 60],
      ],
      [
        [2, 8, 12, 120],
        [2, 8, 12, 120],
        [2, 10, 15, 90],
        [2, 10, 15, 90],
        [1, 10, 15, 90],
        [2, 10, 15, 60],
        [1, 8, 12, 60],
      ],
      [
        [2, 8, 12, 120],
        [2, 8, 12, 120],
        [1, 10, 15, 90],
        [2, 10, 15, 90],
        [2, 10, 15, 90],
        [1, 12, 20, 60],
        [1, 12, 20, 60],
      ],
      [
        [2, 8, 12, 120],
        [2, 12, 15, 90],
        [2, 12, 15, 90],
        [1, 10, 15, 90],
        [2, 6, 10, 60],
        [1, 10, 20, 60],
        [1, 12, 15, 60],
      ],
    ];
    for (var i = 0; i < days.length; i++) {
      expect(
        maps(days[i]['exercises'])
            .map((e) => [e['targetSets'], e['min'], e['max'], e['rest']])
            .toList(),
        prescriptions[i],
      );
      for (final e in maps(days[i]['exercises'])) {
        expect(e['plannedGrams'], isNull);
        expect(suggestedSets(e['id'] as String, 3), isNull);
        expect(e['equipmentIds'], isNotEmpty);
        expect(e['exerciseNameEn'], e['english']);
        expect(equipmentEn(e), isNotEmpty);
        for (final key in [
          'setup',
          'steps',
          'errors',
          'breathing',
          'safety',
          'source',
        ]) {
          expect(e[key], isNotEmpty, reason: '${e['id']}: $key');
        }
      }
    }
    expect(exercise('side_plank')['unit'], 'seconds');
    expect(exercise('pallof')['mode'], 'separate');
    expect(searchMatches(exercise('pec_deck'), 'Pectoral Fly'), true);
    expect(searchMatches(exercise('pec_deck'), 'فراشة'), true);
    expect(
      scope(exercise('machine_hip_thrust')),
      isNot(scope(exercise('glute_bridge'))),
    );
    expect(
      scope(exercise('standing_machine_calf')),
      isNot(scope(exercise('seated_calf_machine'))),
    );
  });

  test('migration preserves complete and active snapshots, personal records and rescheduled appointments', () async {
    await repo.seed();
    await repo.remove('training_$machineTemplate');
    final oldDays = seedDays(seedExercises());
    for (final d in oldDays) {
      await repo.put('day', {
        ...d,
        'weekday': d['id'] == 'legs' ? 7 : d['weekday'],
        'hour': 20,
        'minute': 15,
      });
    }
    for (final e in seedExercises()) {
      await repo.put('exercise', e);
    }
    await repo.change('leg_press', (e) {
      e['favorite'] = true;
      e['plannedGrams'] = 25000;
      e['notes'] = 'ضبط شخصي';
    });
    final data = await repo.read();
    final e = maps(oldDays.first['exercises']).first;
    await repo.saveLoad(e, 25000, 2500);
    final picked = File('${root.path}/old-progress.png');
    await picked.writeAsBytes(img.encodePng(img.Image(width: 8, height: 12)));
    await BackupService(
      repo,
      root,
    ).addPhoto(picked, '2026-11-29', 'صورة سابقة');
    final beforePlan = await repo.get(loadPlanId(e));
    final oldSession = {
      'id': 'old_complete',
      'dayId': 'legs',
      'name': 'الحصة القديمة',
      'planVersion': 1,
      'status': 'completed',
      'startedAt': 1000,
      'endedAt': 2000,
      'elapsedMs': 1000,
      'localDate': '2026-11-29',
      'zone': 'Asia/Riyadh',
      'manual': true,
      'exercises': maps(oldDays.first['exercises'])
          .map(
            (e) => {
              ...e,
              'sets': [
                {
                  ...Repository.newSet(),
                  'status': 'completed',
                  'grams': 20000,
                  'value': 10,
                },
              ],
            },
          )
          .toList(),
    };
    await repo.put('session', oldSession);
    await repo.put('session', {
      ...copy(oldSession),
      'id': 'old_running',
      'status': 'running',
      'startedAt': 3000,
    });
    final date = dateKey(data.now().add(const Duration(days: 3)));
    await repo.put('schedule', {
      'id': 'custom_future',
      'dayId': 'legs',
      'date': date,
      'originalDate': date,
      'hour': 21,
      'minute': 35,
      'name': 'قديم',
      'planVersion': 1,
      'status': 'scheduled',
    });
    await repo.put('reminder', {
      'id': 'personal_reminder',
      'enabled': true,
      'text': 'تذكير شخصي',
    });
    final protected = (await repo.read()).rows
        .where(
          (r) =>
              [
                'session',
                'profile',
                'settings',
                'reminder',
                'loadPlan',
                'photo',
              ].contains(r['_kind']) ||
              r['_kind'].toString().startsWith('nutrition'),
        )
        .map(copy)
        .toList();
    await repo.seed();
    final after = await repo.read();
    for (final r in protected) {
      expect(after.find(r['id'] as String), r, reason: r['id'] as String);
    }
    expect(after.find(loadPlanId(e)), beforePlan);
    expect(after.find('legs')!['weekday'], 7);
    expect(after.find('legs')!['hour'], 20);
    expect(maps(after.find('legs')!['exercises']).length, 7);
    expect(after.find('leg_press')!['plannedGrams'], 25000);
    expect(after.find('leg_press')!['favorite'], true);
    expect(after.find('custom_future')!['date'], date);
    expect(after.find('custom_future')!['hour'], 21);
    expect(after.find('custom_future')!['minute'], 35);
    expect(
      maps(after.find('training_previous_legs')!['day']['exercises']).length,
      5,
    );
    await repo.seed();
    expect((await repo.read()).find('legs'), after.find('legs'));
    await repo.sessionStatus('old_running', 'partial');
    final id = await repo.start(oldDays.first);
    expect(maps((await repo.get(id))['exercises']).length, 7);
  });

  test('new sessions have no guessed kilograms and optional sets do not affect required completion', () async {
    await repo.seed();
    final data = await repo.read();
    final id = await repo.start(data.find('shoulders')!);
    var s = await repo.get(id);
    expect(setsOf(s).every((v) => v['grams'] == null), true);
    final optional = maps(s['exercises']).last;
    expect(optional['sets'], isEmpty);
    expect(
      loadGuidance(maps(s['exercises']).first, [], now: data.now()).kind,
      'learn',
    );
    await repo.setOptional(id, optional['id'] as String, true);
    expect(requiredTotal(await repo.get(id)), 10);
    await repo.setOptional(id, optional['id'] as String, true);
    expect(
      maps(maps((await repo.get(id))['exercises']).last['sets']).length,
      1,
    );
    await repo.change(id, (s) {
      for (final e in (s['exercises'] as List).cast<Json>().where(
        (e) => e['optional'] != true,
      )) {
        for (final set in (e['sets'] as List).cast<Json>()) {
          set.addAll({
            'status': 'completed',
            'grams': hasLoad(e) ? 5000 : null,
            'value': e['min'],
            'right': e['min'],
            'left': e['min'],
            'completedSides': ['right', 'left'],
          });
        }
      }
    });
    await repo.sessionStatus(id, 'completed');
    expect((await repo.get(id))['status'], 'completed');
    s = await repo.get(id);
    maps(s['exercises']).first; // copy below mutates only the detached fixture.
    final ex = (s['exercises'] as List).first as Json;
    (ex['sets'] as List).removeLast();
    expect(requiredCompleted(s), 9);
    expect(requiredTotal(s), 10);
  });

  test('optional disable cannot discard typed input; alternatives replace one slot with independent load scope', () async {
    await repo.seed();
    final data = await repo.read();
    final id = await repo.start(data.find('legs')!);
    final before = await repo.get(id);
    await repo.replaceExercise(id, 'machine_hip_thrust', 'glute_bridge');
    var s = await repo.get(id);
    expect(maps(s['exercises']).length, 7);
    final replacement = maps(s['exercises'])[2];
    expect(replacement['load'], 'body');
    expect(replacement['targetSets'], 2);
    expect(replacement['replacesId'], 'machine_hip_thrust');
    expect(
      setsOf({
        'exercises': [replacement],
      }).every((v) => v['grams'] == null),
      true,
    );
    expect(scope(replacement), isNot(scope(maps(before['exercises'])[2])));
    await repo.replaceExercise(id, 'glute_bridge', 'db_glute_bridge');
    expect(maps((await repo.get(id))['exercises'])[2]['load'], 'added');
    await expectLater(
      repo.replaceExercise(id, 'db_glute_bridge', 'leg_press'),
      throwsStateError,
    );
    await repo.change(id, (s) {
      ((s['exercises'] as List)[2]['sets'] as List)[0]['completedSides'] = [
        'right',
      ];
    });
    await expectLater(
      repo.replaceExercise(id, 'db_glute_bridge', 'glute_bridge'),
      throwsStateError,
    );
    await repo.sessionStatus(id, 'partial');
    final friday = await repo.start(data.find('shoulders')!);
    await repo.setOptional(friday, 'cable_external_rotation', true);
    await repo.change(friday, (s) {
      (s['exercises'] as List).last['sets'][0]['raw_grams'] = '٥';
    });
    await expectLater(
      repo.setOptional(friday, 'cable_external_rotation', false),
      throwsStateError,
    );
    expect(
      maps(maps((await repo.get(friday))['exercises']).last['sets'])
          .single['raw_grams'],
      '٥',
    );
  });

  test('physical device identity changes scope while movement-specific seat settings stay independent and frozen', () async {
    await repo.seed();
    await repo.saveEquipmentProfile('eq_pec_deck', {
      'deviceLabel': 'جهاز أ',
      'model': 'موديل شخصي',
    });
    await repo.saveEquipmentProfile('eq_pec_deck', {
      'seat': '3',
      'grip': 'صدر',
    }, exerciseId: 'pec_deck');
    await repo.saveEquipmentProfile('eq_pec_deck', {
      'seat': '5',
      'grip': 'خلفي',
    }, exerciseId: 'reverse_pec');
    var data = await repo.read();
    final original = data.forEquipment(data.find('pec_deck')!);
    final id = await repo.start({
      ...data.days[1],
      'exercises': [data.find('pec_deck')!],
    });
    final saved = await repo.get(id);
    expect(
      maps(maps(saved['exercises']).single['equipmentSetup']).first['seat'],
      '3',
    );
    expect(
      data.equipmentSettings('eq_pec_deck', exerciseId: 'reverse_pec')['seat'],
      '5',
    );
    await repo.saveEquipmentProfile('eq_pec_deck', {
      'seat': '4',
    }, exerciseId: 'pec_deck');
    data = await repo.read();
    expect(scope(data.forEquipment(data.find('pec_deck')!)), scope(original));
    await repo.saveEquipmentProfile('eq_pec_deck', {'deviceLabel': 'جهاز ب'});
    data = await repo.read();
    expect(
      scope(data.forEquipment(data.find('pec_deck')!)),
      isNot(scope(original)),
    );
    expect(await repo.get(id), saved);
    expect(
      scope(exercise('incline_db')),
      isNot(scope(exercise('incline_plate_press'))),
    );
  });

  test('new volume records entered repetitions once, excludes separate sides, seconds and bodyweight', () {
    final set = {
      ...Repository.newSet(),
      'status': 'completed',
      'grams': 5000,
      'value': 10,
      'right': 10,
      'left': 10,
    };
    expect(volume(set, exercise('hammer')), 50);
    expect(
      volume(set, seedExercises().firstWhere((e) => e['id'] == 'hammer')),
      100,
    );
    expect(volume(set, exercise('pallof')), isNull);
    expect(volume(set, exercise('side_plank')), isNull);
    expect(volume(set, exercise('glute_bridge')), isNull);
  });

  test('legacy JSON without equipment or new template restores through upgrade without changing its historical session', () async {
    await repo.seed();
    final old = (await repo.read()).rows
        .where(
          (r) => ![
            'equipment',
            'equipmentProfile',
            'trainingTemplate',
            'schedule',
            'exercise',
            'day',
          ].contains(r['_kind']),
        )
        .map(copy)
        .toList();
    final days = seedDays(seedExercises());
    old.addAll(
      seedExercises().map((e) => {...e, '_kind': 'exercise', '_updated': 1}),
    );
    old.addAll(days.map((e) => {...e, '_kind': 'day', '_updated': 1}));
    final session = {
      'id': 'legacy_restored',
      '_kind': 'session',
      '_updated': 1,
      'dayId': 'legs',
      'name': 'أرجل سابق',
      'planVersion': 1,
      'status': 'partial',
      'startedAt': 1000,
      'endedAt': 2000,
      'elapsedMs': 1000,
      'localDate': '2026-11-29',
      'zone': 'Asia/Riyadh',
      'manual': true,
      'exercises': maps(days.first['exercises'])
          .map(
            (e) => {
              ...e,
              'sets': [
                {
                  ...Repository.newSet(),
                  'grams': 15000,
                  'value': 10,
                  'status': 'completed',
                },
              ],
            },
          )
          .toList(),
    };
    old.add(session);
    final file = File('${root.path}/legacy.json');
    await file.writeAsString(
      jsonEncode({
        'format': 'tamareeni',
        'version': 1,
        'schema': 2,
        'records': old,
      }),
    );
    final service = BackupService(repo, root);
    await service.restore(await service.inspect(file));
    final restored = await repo.read();
    expect(
      maps(restored.find('legacy_restored')!['exercises']),
      session['exercises'],
    );
    expect(restored.find('legacy_restored')!['planVersion'], 1);
    expect(maps(restored.find('legs')!['exercises']).length, 7);
    expect(
      restored.of('equipment').length,
      machineEquipment().length + pplEquipment.length,
    );
  });

  test('equipment photograph, configuration, templates and bilingual CSV survive full backup and archive capture', () async {
    await repo.seed();
    final input = File('${root.path}/camera.png');
    await input.writeAsBytes(img.encodePng(img.Image(width: 16, height: 12)));
    await repo.saveEquipmentProfile('eq_pec_deck', {
      'deviceLabel': 'جهازي',
      'seat': '4',
    }, exerciseId: 'pec_deck');
    final service = BackupService(repo, root);
    await service.addEquipmentPhoto(
      input,
      'eq_pec_deck',
      exerciseId: 'pec_deck',
    );
    final data = await repo.read();
    final profile = data.equipmentSettings(
      'eq_pec_deck',
      exerciseId: 'pec_deck',
    );
    final photo = File('${root.path}/${(profile['images'] as List).single}');
    final hash = sha256.convert(await photo.readAsBytes());
    final id = await repo.start({
      ...data.days[1],
      'exercises': [data.find('pec_deck')!],
    });
    final full = await service.export();
    final preview = await service.inspect(full);
    expect(
      preview.count('equipment'),
      machineEquipment().length + pplEquipment.length,
    );
    expect(preview.count('trainingTemplate'), greaterThanOrEqualTo(1));
    await service.restore(preview);
    final restored = (await repo.read()).equipmentSettings(
      'eq_pec_deck',
      exerciseId: 'pec_deck',
    );
    expect(restored['seat'], '4');
    expect(
      sha256.convert(
        await File('${root.path}/${(restored['images'] as List).single}')
            .readAsBytes(),
      ),
      hash,
    );
    expect((await repo.get(id))['templateId'], pplTemplate);
    final csv = await (await service.export(type: 'csv')).readAsString();
    expect(csv, contains('exerciseNameEn'));
    expect(csv, contains('Pectoral Fly'));
    expect(csv, contains(pplTemplate));
    final events = await repo.archive!.query('SELECT * FROM archive_outbox');
    expect(events.any((r) => r['kind'] == 'equipmentProfile'), true);
    expect(events.any((r) => r['kind'] == 'trainingTemplate'), true);
    expect(
      await repo.archive!.query('SELECT * FROM archive_files'),
      isNotEmpty,
    );
  });

  test('all default variants and alternatives have matching media and every new offline photo matches provenance hash', () async {
    final planned = machineDays(machineExercises())
        .expand((d) => maps(d['exercises']))
        .toList();
    final required = {
      for (final e in planned) e['id'] as String,
      ...planned.expand((e) => List<String>.from(e['alternatives'] as List)),
    };
    for (final id in required) {
      expect(
        exerciseVideos.containsKey(id) ||
            machinePhotoIds.contains(id) ||
            id == 'supported_db_calf',
        true,
        reason: id,
      );
    }
    final manifest = jsonDecode(
      await File('assets/posters/machine_sources.json').readAsString(),
    );
    // The manifest records exact, unmodified files rather than claiming offline video.
    final rows = manifest is List ? manifest : manifest['files'];
    expect(rows.length, 26);
    for (final row in rows) {
      final path = row['asset'];
      final file = File(
        path.toString().startsWith('assets/') ? path : 'assets/posters/$path',
      );
      final bytes = await file.readAsBytes();
      expect(sha256.convert(bytes).toString(), row['sha256']);
      expect(img.decodeJpg(bytes), isNotNull);
    }
  });
}
