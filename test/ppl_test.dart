import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamareeni/core/model.dart';
import 'package:tamareeni/core/platform.dart';
import 'package:tamareeni/core/load_guide.dart';
import 'package:tamareeni/data/database.dart';
import 'package:tamareeni/data/ppl_plan.dart';
import 'package:tamareeni/data/repository.dart';
import 'package:tamareeni/features/backup/backup_service.dart';
import 'package:tamareeni/features/nutrition/bootstrap.dart';
import 'package:tamareeni/features/nutrition/ios_schedule.dart';
import 'package:tamareeni/features/nutrition/nutrition_model.dart';
import 'package:tamareeni/features/nutrition/nutrition_repository.dart';
import 'package:tamareeni/features/progress/training_stats.dart';
import 'package:tamareeni/features/session/rest_service.dart';
import 'package:tamareeni/features/session/workout_alerts.dart';
import 'package:tamareeni/features/video/video_catalog.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

class ClockBridge extends AndroidBridge {
  int wall = 1000000, mono = 30000, boot = 970000;
  final alerts = <int, Json>{};
  @override
  Future<Json> clock() async => {
    'wallMs': wall,
    'monoMs': mono,
    'bootMs': boot,
  };
  @override
  Future<void> alarm(Json args) async {
    alerts[args['id']] = args;
  }

  @override
  Future<void> cancel(int id) async {
    alerts.remove(id);
  }
}

Future<String> previousVersion(Repository r) async {
  await r.put('settings', {
    'id': 'settings',
    'zone': 'Asia/Riyadh',
    'startDate': '2026-01-01',
    'theme': 'dark',
    'sound': false,
    'notifications': true,
    'reminders': true,
  });
  await r.put('profile', {
    'id': 'profile',
    'name': 'اختبار',
    'height': 174,
    'age': 18,
    'level': 'مبتدئ',
    'goal': 'قوة',
    'referenceGrams': 63000,
    'targetGrams': null,
  });
  await r.upgradeMachinePlan();
  for (final row in nutritionSeedRows()) {
    await r.put(row['_kind'], row);
  }
  await r.put('measurement', {
    'id': 'body1',
    'type': 'weight',
    'value': 65.8,
    'date': '2026-08-10',
    'unit': 'kg',
    'note': '',
  });
  await r.change('chest_press', (e) {
    e['favorite'] = true;
    e['stepGrams'] = 1250;
    e['notes'] = 'مقعد 4';
    e['setup'] = 'تعديل شخصي للضبط';
  });
  await r.change('legs', (d) => d['hour'] = 21);
  await r.put('reminder', {
    'id': 'reminder_workout',
    'name': 'تمرين',
    'enabled': true,
    'type': 'workout',
    'days': [6, 1, 3, 5],
    'hour': 19,
    'minute': 15,
  });
  final food = NutritionRepository(r);
  await food.ensureDay('2026-08-10');
  await food.water(Q.parse('250'), date: '2026-08-10');
  final chest = await r.get('chest');
  final completed = await r.start(chest, pastDate: DateTime(2026, 8, 10));
  final old = await r.get(completed);
  for (final e in maps(old['exercises'])) {
    for (final set in maps(e['sets'])) {
      await r.editSet(completed, e['id'], set['id'], {
        'grams': 10000,
        'value': 12,
        'right': 12,
        'left': 12,
      }, complete: true);
    }
  }
  await r.sessionStatus(completed, 'completed');
  final id = await r.start(await r.get('legs'));
  final set = setsOf(await r.get(id)).first;
  await r.editSet(id, 'leg_press', set['id'], {
    'grams': 23250,
    'raw_grams': '23.25',
  });
  return id;
}

void main() {
  setUpAll(zones.initializeTimeZones);
  test('v2.8 schema 4 to PPL on disk, preserve snapshots, water, personal settings, resume and restore old export', () async {
    final dir = await Directory.systemTemp.createTemp('ppl_upgrade_');
    final file = File('${dir.path}/old.sqlite');
    Repository open() => Repository(AppDatabase(NativeDatabase(file)));
    var r = open();
    try {
      final id = await previousVersion(r);
      final before = await r.read();
      expect(before.sessions.first['status'], 'completed');
      expect(
        (await r.db.customSelect('pragma user_version').getSingle())
            .data
            .values
            .first,
        4,
      );
      final backup = await BackupService(r, dir).export();
      await r.db.close();
      r = open();
      await r.seed();
      final first = await r.read();
      expect(first.days.length, 6);
      expect(
        first.of('trainingTemplate').where((t) => t['day'] != null).length,
        4,
      );
      expect(first.profile['targetGrams'], 75000);
      expect(first.profile['referenceGrams'], 63000);
      expect(first.of('measurement').single['value'], 65.8);
      expect(first.find('chest_press')!['stepGrams'], 1250);
      expect(first.find('chest_press')!['favorite'], isTrue);
      expect(first.find('chest_press')!['setup'], 'تعديل شخصي للضبط');
      expect(first.settings['sound'], false);
      expect(first.days.first['hour'], 19);
      expect(first.days.first['minute'], 15);
      expect(first.of('nutrition_fluid'), before.of('nutrition_fluid'));
      expect(first.of('nutrition_plan'), before.of('nutrition_plan'));
      expect(first.sessions, before.sessions);
      expect(first.current!['id'], id);
      expect(setsOf(first.current!).first['grams'], 23250);
      await r.change('ppl_push_a', (d) => d['name'] = 'تخصيص');
      final size = first.rows.length;
      for (var i = 0; i < 3; i++) {
        await r.db.close();
        r = open();
        await r.seed();
        await r.ensureSchedules();
        final again = await r.read();
        expect(again.days.first['name'], 'تخصيص');
        expect(again.rows.length, size);
        expect(again.sessions, before.sessions);
        expect(again.current!['id'], id);
      }
      final restore = BackupService(r, dir);
      await restore.restore(await restore.inspect(backup));
      final restored = await r.read();
      expect(restored.days.length, 6);
      expect(restored.sessions, before.sessions);
      expect(restored.of('measurement'), before.of('measurement'));
      expect(restored.of('nutrition_fluid'), before.of('nutrition_fluid'));
      expect(await r.start(restored.days.first), id);
    } finally {
      await r.db.close();
      await dir.delete(recursive: true);
    }
  });
  test(
    'forced insert failure rolls the entire rollout back then retries safely',
    () async {
      final r = Repository(AppDatabase(NativeDatabase.memory()));
      addTearDown(r.db.close);
      await previousVersion(r);
      final initial = (await r.read()).rows;
      await r.db.customStatement(
        "CREATE TRIGGER stop_plan BEFORE INSERT ON records WHEN NEW.id='ppl_pull_b' BEGIN SELECT RAISE(ABORT,'injected'); END",
      );
      await expectLater(r.seed(), throwsA(anything));
      expect((await r.read()).rows, initial);
      await r.db.customStatement('DROP TRIGGER stop_plan');
      await r.seed();
      expect((await r.read()).days.length, 6);
    },
  );
  test(
    'Riyadh Saturday to Sunday, year boundary, month boundary, UTC override',
    () {
      final loc = tz.getLocation('Asia/Riyadh');
      final instant = DateTime.utc(2027, 1, 2, 21);
      final sun = tz.TZDateTime.from(instant, loc);
      final sat = sun.subtract(const Duration(seconds: 1));
      expect(sat.weekday, DateTime.saturday);
      expect(sun.weekday, DateTime.sunday);
      expect(dateKey(weekStart(sat)), '2026-12-27');
      expect(dateKey(weekStart(sun)), '2027-01-03');
      expect(dateKey(weekStart(DateTime(2027, 2, 1))), '2027-01-31');
      expect(weekOffset(tz.TZDateTime.from(instant, tz.UTC).weekday), 6);
    },
  );
  test('all slots with exact targets, stable IDs and matching media metadata', () async {
    final repo = Repository(AppDatabase(NativeDatabase.memory()));
    addTearDown(repo.db.close);
    await repo.seed();
    final data = await repo.read();
    final days = data.days;
    expect(days.map((d) => d['weekday']), [7, 1, 2, 3, 4, 5]);
    expect(days.map((d) => d['name']), [
      'PUSH A',
      'PULL A',
      'LEGS A',
      'PUSH B',
      'PULL B',
      'LEGS B',
    ]);
    final all = days.expand((d) => maps(d['exercises'])).toList();
    expect(all.length, 39);
    expect(all.map((e) => e['slotId']).toSet().length, 39);
    expect(all.map((e) => e['id']).toSet().length, 37);
    expect(all.fold<int>(0, (n, e) => n + (e['targetSets'] as int)), 97);
    expect(
      days.map(
        (d) => maps(d['exercises'])
            .map(
              (e) =>
                  "${e['id']}:${e['targetSets']}:${e['min']}-${e['max']}:${e['rest']}-${e['restMax']}",
            )
            .join(' '),
      ),
      [
        "chest_press:3:8-12:120-180 incline_db:2:8-12:120-180 pec_deck:2:12-15:60-90 shoulder_press:2:8-12:120-180 lateral_raise:3:12-20:60-90 rope_pushdown:2:10-15:90-120",
        "lat_pulldown:3:8-12:120-180 row:3:8-12:120-180 reverse_pec:2:12-20:60-90 preacher_machine:2:10-15:90-120 hammer:2:10-15:90-120 wrist_flex:2:15-20:60-90",
        "leg_press:3:10-15:120-180 leg_extension:3:10-15:90-120 leg_curl:3:10-15:90-120 hip_adduction:2:12-20:60-90 standing_machine_calf:3:10-15:60-90 machine_crunch:3:10-15:60-90 front_plank:2:20-45:60-60",
        "incline_machine:3:8-12:120-180 flat_db:2:8-12:120-180 shoulder_press:2:8-12:120-180 single_arm_cable_lateral_raise:3:12-20:60-90 overhead_rope_extension:3:10-15:90-120 pushdown:2:10-15:90-120",
        "chest_supported_row_machine:3:8-12:120-180 neutral_grip_lat_pulldown:3:8-12:120-180 cable_face_pull:2:12-20:60-90 db_shrug:2:10-15:90-120 incline_dumbbell_curl:2:10-15:90-120 cable_biceps_curl:2:10-15:90-120 wrist_extend:2:15-20:60-90",
        "leg_curl:3:10-15:90-120 machine_hip_thrust:3:8-12:120-180 hack_squat_machine:3:8-12:120-180 hip_abduction:2:12-20:60-90 leg_press_calf_raise:3:12-20:60-90 captain_s_chair_knee_raise:3:10-15:60-90 full_side_plank:2:20-40:60-60",
      ],
    );
    expect(all.where((e) => e['unit'] == 'seconds').map((e) => e['id']), [
      'front_plank',
      'full_side_plank',
    ]);
    expect(all.where((e) => e['mode'] == 'separate').map((e) => e['id']), [
      'single_arm_cable_lateral_raise',
      'full_side_plank',
    ]);
    final videos = <String>{};
    for (final e in all) {
      expect((e['alternatives'] as List).toSet().length, 2);
      for (final id in [e['id'], ...e['alternatives']]) {
        final entry = data.find(id)!;
        final clip = videoFor(entry)!;
        expect(clip.videoUrl, entry['source']);
        expect(clip.videoDuration, greaterThan(0));
        expect(clip.videoVerifiedAt, isNull);
        videos.add(clip.id);
        expect(entry['setup'], isNotEmpty);
        expect(entry['steps'], isNotEmpty);
        expect(entry['errors'], isNotEmpty);
        expect(entry['equipmentIds'], isNotEmpty);
      }
    }
    expect(videos.length, 78);
    expect(
      data
          .of('schedule')
          .any((p) => DateTime.parse(p['date']).weekday == DateTime.saturday),
      isFalse,
    );
    validateRows(data.rows);
  });
  test(
    'ramp weeks, gradual consent, reduced volume, recovery block and disable',
    () {
      final e = {'targetSets': 3, 'templateId': pplTemplate, 'slotId': 'a'};
      final s = <String, dynamic>{'ramp': true, 'rampStart': '2027-01-01'};
      int at(int day, {bool caution = false}) =>
          trainingSets(e, s, DateTime(2027, 1, day), caution: caution);
      expect([at(1), at(7), at(8), at(15), at(22), at(29)], [1, 1, 2, 2, 2, 2]);
      s['thirdSlots'] = ['a'];
      expect(at(15), 3);
      expect(at(22), 3);
      expect(at(29), 2);
      s['fullReady'] = true;
      expect(at(29), 3);
      expect(at(29, caution: true), 1);
      s['rampCap'] = 2;
      expect(at(29), 2);
      s['ramp'] = false;
      expect(at(1), 3);
    },
  );
  test('temporary and permanent replacements preserve slots, reject stale data and retain independent loads', () async {
    final r = Repository(AppDatabase(NativeDatabase.memory()));
    addTearDown(r.db.close);
    await r.seed();
    final day = (await r.read()).days.first;
    final id = await r.start(day);
    await r.replaceExercise(id, 'chest_press', 'flat_db');
    final replacement = maps((await r.get(id))['exercises']).first;
    expect(replacement['load'], 'perHand');
    expect(setsOf(await r.get(id)).first['grams'], isNull);
    expect(
      maps((await r.get(day['id']))['exercises']).first['id'],
      'chest_press',
    );
    await r.replaceExercise(
      id,
      'flat_db',
      'smith_machine_bench_press',
      permanent: true,
    );
    final actual = maps((await r.get(day['id']))['exercises']).first;
    expect(actual['id'], 'smith_machine_bench_press');
    expect(actual['slotId'], maps(day['exercises']).first['slotId']);
    expect(actual.containsKey('sets'), isFalse);
    await r.editSet(id, actual['id'], setsOf(await r.get(id)).first['id'], {
      'value': 8,
    });
    await expectLater(
      r.replaceExercise(id, actual['id'], 'flat_db', permanent: true),
      throwsStateError,
    );
    expect(scope(replacement), isNot(scope(actual)));
    await r.seed();
    expect(
      maps((await r.get(day['id']))['exercises']).first['id'],
      actual['id'],
    );
  });
  test('double progression has no implicit increment, skips warm-ups and requires approval', () async {
    final r = Repository(AppDatabase(NativeDatabase.memory()));
    addTearDown(r.db.close);
    await r.seed();
    final day = (await r.read()).days.first;
    final e = maps(day['exercises']).first;
    final now = (await r.read()).now();
    final rows = [
      for (var i = 0; i < 3; i++)
        {
          ...Repository.newSet(),
          'grams': 20000,
          'value': 12,
          'status': 'completed',
          'rir': 2,
        },
    ];
    Json session = {
      'id': 'history',
      'status': 'completed',
      'startedAt': now.millisecondsSinceEpoch - 5000,
      'endedAt': now.millisecondsSinceEpoch - 2000,
      'localDate': dateKey(now),
      'exercises': [
        {
          ...e,
          'sets': [
            {...Repository.newSet(type: 'warmup'), 'value': 1, 'grams': 5000},
            ...rows,
          ],
        },
      ],
    };
    LoadGuide check() => loadGuidance(e, [session], now: now);
    expect(check().isChange, isFalse);
    e['stepGrams'] = 1250;
    expect(check().candidateGrams, 21250);
    expect(check().startingGrams, 20000);
    rows[2]['value'] = 8;
    expect(check().kind, 'hold');
    rows[2]['value'] = 7;
    expect(check().kind, 'review');
    rows[2]['value'] = 12;
    for (final key in ['pain', 'fatigue', 'poorForm']) {
      rows[0][key] = true;
      expect(check().isChange, isFalse);
      rows[0][key] = false;
    }
    rows[0]['rir'] = 0;
    expect(check().isChange, isFalse);
    rows[0]['rir'] = 2;
    await r.put('session', session);
    await expectLater(
      r.saveLoad(
        e,
        21250,
        1250,
        recommended: true,
        expectedSources: ['history'],
      ),
      throwsStateError,
    );
    await r.saveLoad(
      e,
      21250,
      1250,
      recommended: true,
      expectedSources: ['history'],
      ready: true,
      technique: true,
    );
    final after = await r.read();
    expect(
      loadGuidance(
        e,
        after.sessions,
        plan: after.find(loadPlanId(e)),
        now: after.now(),
      ).isChange,
      isFalse,
    );
    expect(after.history({...e, 'equipmentInstance': 'other'}), isEmpty);
    expect(
      loadGuidance(after.find('front_plank')!, after.sessions).kind,
      'unsupported',
    );
  });
  test(
    'time, separate sides, assistance, personal best and per-hand volume',
    () {
      final byId = {for (final e in pplExercises()) e['id']: e};
      Json workout(String id, int g) => {
        'id': id,
        '_kind': 'session',
        'localDate': '2027-01-0$id',
        'startedAt': int.parse(id),
        'status': 'completed',
        'elapsedMs': 90000,
        'exercises': [
          for (final key in [
            'flat_db',
            'full_side_plank',
            'single_arm_cable_lateral_raise',
            'assisted_pull_up_machine',
          ])
            {
              ...byId[key]!,
              'sets': [
                {
                  'type': 'work',
                  'status': 'completed',
                  'grams': key == 'flat_db' ? g : 5000,
                  'value': 10,
                  'right': 12,
                  'left': 8,
                },
              ],
            },
        ],
      };
      final data = AppData([workout('2', 8000), workout('3', 9000)]);
      final stats = TrainingStats(data, '2027-01-03', '2027-01-03');
      expect(stats.records.single['name'], byId['flat_db']!['name']);
      expect(stats.tonnage, 280);
      expect(stats.seconds, 20);
      expect(stats.reps, 40);
      expect(stats.sets, 4);
      expect(stats.direct['chest'], 1);
      expect(stats.indirect['triceps'], 1);
      expect(stats.duration, '2 د');
    },
  );
  test('newest merge preserves newer local measurements, imports newer rows once and protects the plan', () async {
    final dir = await Directory.systemTemp.createTemp('ppl_merge_');
    final r = Repository(AppDatabase(NativeDatabase.memory()));
    addTearDown(() async {
      await r.db.close();
      await dir.delete(recursive: true);
    });
    await r.seed();
    final b = BackupService(r, dir);
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final id in ['old', 'new']) {
      await r.put('measurement', {
        'id': id,
        'date': '2026-08-02',
        'type': 'weight',
        'unit': 'kg',
        'note': '',
        'value': 64.55,
      }, updated: now - 1000);
    }
    final snap = await b.export();
    await r.put('measurement', {
      ...await r.get('old'),
      'value': 65.10,
    }, updated: now);
    await r.put('measurement', {
      ...await r.get('new'),
      'value': 63.5,
    }, updated: now - 2000);
    final day = (await r.read()).days.first;
    await r.change(day['id'], (row) => row['hour'] = 7);
    for (var i = 0; i < 2; i++) {
      await b.restore(await b.inspect(snap), merge: true, conflict: 'newest');
      expect((await r.get('old'))['value'], 65.1);
      expect((await r.get('new'))['value'], 64.55);
      expect((await r.read()).of('measurement'), hasLength(2));
      expect((await r.get(day['id']))['hour'], 7);
    }
  });
  test('date filters include today, leap boundaries and exact 6 and 12 calendar months', () {
    final now = DateTime(2024, 8, 31);
    expect(fromPeriod(now, 180), '2024-03-01');
    expect(fromPeriod(DateTime(2024, 2, 29), 365), '2023-03-01');
    expect(fromPeriod(DateTime(2027, 1, 2), 7), '2026-12-27');
    expect(fromPeriod(now, 0), '');
  });
  test('asymmetric per-hand loads count only the confirmed sides', () {
    final ex = {
      ...pplExercises().firstWhere((e) => e['id'] == 'flat_db'),
      'mode': 'separate',
    };
    final set = <String, dynamic>{
      'type': 'work',
      'status': 'draft',
      'grams': grams('٨٫٧٥'),
      'leftGrams': grams('9.25'),
      'right': 10,
      'left': 8,
      'completedSides': ['left'],
    };
    expect(setValid(set, ex), isTrue);
    expect(volume(set, ex), 74);
    expect(topWeight(confirmedSet(set)), 9250);
    set['completedSides'] = ['right', 'left'];
    expect(volume(set, ex), 161.5);
    expect(setValid({...set, 'leftGrams': -1}, ex), isFalse);
  });
  test('timer survives reboot and restart, adjusts paused time and cancels a single alarm', () async {
    final r = Repository(AppDatabase(NativeDatabase.memory()));
    addTearDown(r.db.close);
    await r.seed();
    await r.change('settings', (s) => s['notifications'] = true);
    final b = ClockBridge();
    final timer = RestService(r, b);
    await timer.afterSet(60);
    b.wall += 15001;
    b.mono += 15001;
    await timer.pause();
    expect(b.alerts, isEmpty);
    b.wall += 90000;
    b.mono += 90000;
    await timer.reconcile();
    expect(await timer.remaining(), 45);
    await timer.adjust(30);
    await timer.resume();
    expect(b.alerts.length, 1);
    expect(await timer.remaining(), 75);
    await timer.adjust(-15);
    await timer.adjust(15);
    b.wall += 5000;
    b.boot += 80000;
    b.mono = 20;
    final again = RestService(r, b);
    await again.reconcile();
    expect(await again.remaining(), 70);
    expect(b.alerts[1]!['at'], (await r.get('timer'))['wallEnd']);
    expect(b.alerts.length, 1);
    await again.stop();
    expect(b.alerts, isEmpty);
    await r.change('settings', (s) => s['autoRest'] = false);
    await again.afterSet(60);
    expect(await again.remaining(), 0);
  });
  test('Sunday through Friday train, Saturday recovers across the calendar, meals and alerts', () async {
    final r = Repository(AppDatabase(NativeDatabase.memory()));
    addTearDown(r.db.close);
    await r.seed();
    await r.change('settings', (s) => s['reminders'] = true);
    final data = await r.read();
    final start = weekStart(data.now()).add(const Duration(days: 7));
    final end = start.add(const Duration(days: 6));
    final days = data.of('schedule');
    final loc = tz.getLocation('Asia/Riyadh');
    final week = workoutAlerts(
      data,
      tz.TZDateTime(loc, start.year, start.month, start.day),
    );
    const names = ['PUSH A', 'PULL A', 'LEGS A', 'PUSH B', 'PULL B', 'LEGS B'];
    for (var i = 0; i < 7; i++) {
      final date = dateKey(start.add(Duration(days: i)));
      final plan = days.where((p) => p['date'] == date).toList();
      expect(nutritionTrainingDay(data, date), i < 6, reason: date);
      final alerts = week.where(
        (e) =>
            dateKey(tz.TZDateTime.fromMillisecondsSinceEpoch(loc, e['at'])) ==
            date,
      );
      if (i < 6) {
        expect(plan.single['name'], names[i]);
        expect(alerts.where((e) => e['route'] == '/plans'), hasLength(3));
      } else {
        expect(plan, isEmpty);
        expect(alerts.single['route'], '/recovery');
      }
    }
    expect(TrainingStats(data, dateKey(start), dateKey(end)).planned, 6);
    await expectLater(
      r.moveDay('ppl_push_a', 'PUSH A', DateTime.saturday),
      throwsStateError,
    );
    expect((await r.read()).days.first['weekday'], DateTime.sunday);
  });
  test('workout alerts follow Riyadh schedule, respect Saturday and omit finished events', () async {
    final r = Repository(AppDatabase(NativeDatabase.memory()));
    addTearDown(r.db.close);
    await r.seed();
    final base = await r.read();
    final now = DateTime.utc(2027, 1, 3, 10);
    Json appointment = {
      'id': 'p',
      '_kind': 'schedule',
      'templateId': pplTemplate,
      'dayId': 'ppl_push_a',
      'name': 'PUSH A',
      'date': '2027-01-03',
      'hour': 19,
      'minute': 15,
    };
    final data = AppData([
      for (final item in base.rows)
        if (item['_kind'] != 'schedule') item,
      appointment,
      {...appointment, 'id': 'sat', 'date': '2027-01-09'},
    ]);
    data.settings['reminders'] = true;
    data.settings['followWorkout'] = true;
    final alerts = workoutAlerts(data, now);
    final rows = alerts.where((e) => e['route'] == '/plans');
    expect(
      rows.map(
        (e) => DateTime.fromMillisecondsSinceEpoch(e['at'], isUtc: true),
      ),
      [
        DateTime.utc(2027, 1, 3, 15, 15),
        DateTime.utc(2027, 1, 3, 15, 45),
        DateTime.utc(2027, 1, 3, 16, 15),
      ],
    );
    expect(alerts.any((e) => e['route'] == '/recovery'), isTrue);
    expect(alerts.where((e) => e['route'] == '/').length, 1);
    expect(
      maps(iosReminderPlan(data, now)['events'])
          .map((e) => e['id'])
          .toSet()
          .length,
      alerts.length,
    );
    data.rows.add({
      'id': 's',
      'scheduleId': 'p',
      '_kind': 'session',
      'status': 'completed',
      'localDate': '2027-01-03',
      'startedAt': 1,
    });
    expect(
      workoutAlerts(data, now).every((e) => e['route'] == '/recovery'),
      isTrue,
    );
    expect(nutritionTrainingDay(base, '2027-01-09'), isFalse);
  });
  test(
    'day swap, extra rest and schedule horizon are stable on repeat opens',
    () async {
      final r = Repository(AppDatabase(NativeDatabase.memory()));
      addTearDown(r.db.close);
      await r.seed();
      await r.moveDay('ppl_push_a', 'PUSH A', DateTime.monday);
      final after = await r.read();
      expect(after.days.first['name'], 'PULL A');
      expect(after.days[1]['name'], 'PUSH A');
      final p = after.of('schedule').last;
      await r.extraRest(p['id']);
      await r.ensureSchedules();
      await r.seed();
      final d = await r.read();
      expect(d.find(p['id'])!['status'], 'skipped');
      expect(d.of('schedule').length, after.of('schedule').length - 1);
      expect(jsonEncode(d.days), jsonEncode(after.days));
    },
  );
}
