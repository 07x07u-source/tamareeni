import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamareeni/core/load_guide.dart';
import 'package:tamareeni/core/model.dart';
import 'package:tamareeni/data/database.dart';
import 'package:tamareeni/data/repository.dart';
import 'package:tamareeni/data/seed.dart';
import 'package:tamareeni/features/backup/backup_service.dart';
import 'package:tamareeni/features/daily/daily_model.dart';
import 'package:timezone/data/latest.dart' as tz;

Json loadExercise() => {
  ...seedExercises().firstWhere((e) => e['id'] == 'chest_press'),
  'targetSets': 2,
  'min': 10,
  'max': 12,
  'stepGrams': 2500,
};
Json loadSession(
  Json exercise,
  DateTime date, {
  String? id,
  int weight = 40000,
  int reps = 12,
  int? rir = 3,
  bool pain = false,
  String status = 'completed',
}) => {
  'id': id ?? 'history_${date.day}',
  'status': status,
  'localDate': dateKey(date),
  'startedAt': date.millisecondsSinceEpoch,
  'endedAt': date.add(const Duration(minutes: 30)).millisecondsSinceEpoch,
  'elapsedMs': 1800000,
  'zone': 'Asia/Riyadh',
  'name': 'حصة اختبار',
  'exercises': [
    {
      ...exercise,
      'sets': List.generate(
        exercise['targetSets'] as int,
        (_) => {
          ...Repository.newSet(),
          'status': 'completed',
          'grams': weight,
          'value': reps,
          'right': reps,
          'left': reps,
          'rir': rir,
          'pain': pain,
        },
      ),
    },
  ],
};

void main() {
  final now = DateTime(2026, 12, 1, 12);
  final e = loadExercise();
  List<Json> history({int reps = 12, int? rir = 3, bool pain = false}) => [
    loadSession(e, DateTime(2026, 11, 26), reps: reps, rir: rir),
    loadSession(e, DateTime(2026, 11, 29), reps: reps, rir: rir, pain: pain),
  ];
  test('no inferred initial kg from body mass and first record only establishes baseline', () {
    expect(loadGuidance(e, [], now: now).startingGrams, isNull);
    final one = loadGuidance(e, [history().first], now: now);
    expect(one.startingGrams, 40000);
    expect(one.candidateGrams, isNull);
  });
  test(
    'two distinct completed comparable days propose one actual available step',
    () {
      final guide = loadGuidance(e, history().reversed.toList(), now: now);
      expect(guide.kind, 'increase');
      expect(guide.startingGrams, 40000);
      expect(guide.candidateGrams, 42500);
      expect(guide.sessionIds, ['history_29', 'history_26']);
    },
  );
  test(
    'scope isolates device, load basis, sides and repetitions from seconds',
    () {
      for (final change in [
        {'equipmentId': 'new_device'},
        {'load': 'total'},
        {'mode': 'separate'},
        {'unit': 'seconds'},
      ]) {
        expect(
          loadGuidance({...e, ...change}, history(), now: now).isChange,
          false,
        );
      }
      expect(
        loadPlanId(e),
        isNot(loadPlanId({...e, 'equipmentId': 'new_device'})),
      );
    },
  );
  test(
    'unknown RIR, unequal loads, draft sets and changed target cannot progress',
    () {
      expect(loadGuidance(e, history(rir: null), now: now).isChange, false);
      final mixed = history();
      ((mixed.last['exercises'] as List).first['sets'] as List).first['grams'] =
          37500;
      expect(loadGuidance(e, mixed, now: now).isChange, false);
      final unconfirmed = history();
      ((unconfirmed.last['exercises'] as List).first['sets'] as List)
              .first['status'] =
          'draft';
      expect(loadGuidance(e, unconfirmed, now: now).isChange, false);
      expect(
        loadGuidance({...e, 'targetSets': 3}, history(), now: now).isChange,
        false,
      );
      expect(
        loadGuidance({...e, 'max': 15}, history(), now: now).isChange,
        false,
      );
    },
  );
  test(
    'partial sessions and one-sided confirmations never trigger increase',
    () {
      final partial = history();
      partial.last['status'] = 'partial';
      expect(loadGuidance(e, partial, now: now).isChange, false);
      final bilateral = {...e, 'mode': 'separate'};
      final sides = [
        loadSession(bilateral, DateTime(2026, 11, 26)),
        loadSession(bilateral, DateTime(2026, 11, 29)),
      ];
      final set =
          (maps(sides.last['exercises']).single['sets'] as List).first as Json;
      set['status'] = 'draft';
      set['completedSides'] = ['right'];
      expect(loadGuidance(bilateral, sides, now: now).isChange, false);
      set['status'] = 'completed';
      expect(loadGuidance(bilateral, sides, now: now).isChange, false);
    },
  );
  test('latest pain blocks even prefilled load and accepted plan', () {
    final h = history(pain: true);
    final guide = loadGuidance(
      e,
      h,
      now: now,
      plan: {
        'scope': scope(e),
        'grams': 42500,
        'acceptedAt': now.millisecondsSinceEpoch,
        'targetSets': 2,
        'min': 10,
        'max': 12,
        'origin': 'manual',
      },
    );
    expect(guide.kind, 'blocked');
    expect(guide.startingGrams, isNull);
  });
  test('stale, future and same-day sessions do not generate an increase', () {
    final stale = loadGuidance(e, history(), now: DateTime(2027, 1, 1));
    expect(stale.kind, 'review');
    expect(stale.startingGrams, isNull);
    expect(
      loadGuidance(e, history(), now: DateTime(2026, 11, 20)).startingGrams,
      isNull,
    );
    final same = history();
    same.last['localDate'] = same.first['localDate'];
    expect(loadGuidance(e, same, now: now).isChange, false);
    expect(
      loadGuidance(e, [
        loadSession(e, DateTime(2026, 10, 1)),
        history().last,
      ], now: now).isChange,
      false,
    );
  });
  test(
    'step over ten percent, absent step, and configured ceiling stop change',
    () {
      expect(
        loadGuidance({...e, 'stepGrams': 5000}, history(), now: now).isChange,
        false,
      );
      expect(
        loadGuidance({...e, 'stepGrams': null}, history(), now: now).isChange,
        false,
      );
      expect(
        loadGuidance(
          e,
          history(),
          now: now,
          plan: {
            'scope': scope(e),
            'grams': 40000,
            'stepGrams': 2500,
            'maxGrams': 40000,
          },
        ).isChange,
        false,
      );
    },
  );
  test('repeated below-minimum high effort proposes reduction, no symptoms assumed away', () {
    final guide = loadGuidance(e, history(reps: 8, rir: 1), now: now);
    expect(guide.kind, 'reduce');
    expect(guide.candidateGrams, 37500);
    expect(
      loadGuidance(e, history(reps: 10, rir: 1), now: now).isChange,
      false,
    );
    expect(
      loadGuidance(e, history(reps: 8, rir: null), now: now).isChange,
      false,
    );
  });
  test('body weight assistance and static holds have no automatic load', () {
    for (final change in [
      {'load': 'body'},
      {'load': 'assistance'},
      {'unit': 'seconds'},
    ]) {
      expect(
        loadGuidance({...e, ...change}, history(), now: now).kind,
        'unsupported',
      );
    }
  });

  group('transactional load plans and daily tasks', () {
    late Repository repo;
    late AppDatabase db;
    setUp(() async {
      tz.initializeTimeZones();
      db = AppDatabase(NativeDatabase.memory());
      repo = Repository(db);
      await repo.seed();
    });
    tearDown(() async => db.close());
    Future<void> insertHistory() async {
      final current = (await repo.read()).now();
      await repo.put(
        'session',
        loadSession(e, current.subtract(const Duration(days: 5)), id: 'old'),
      );
      await repo.put(
        'session',
        loadSession(e, current.subtract(const Duration(days: 2)), id: 'latest'),
      );
    }

    test(
      'corrected history invalidates accepted proposal but note changes do not',
      () async {
        await insertHistory();
        await repo.saveLoad(
          e,
          42500,
          2500,
          recommended: true,
          expectedSources: ['latest', 'old'],
          ready: true,
          technique: true,
        );
        await repo.change('latest', (s) => s['name'] = 'عنوان مصحح');
        var data = await repo.read();
        expect(
          loadGuidance(
            e,
            data.sessions,
            plan: data.find(loadPlanId(e)),
            now: data.now(),
          ).startingGrams,
          42500,
        );
        await repo.change('latest', (s) {
          for (final set
              in ((s['exercises'] as List).first['sets'] as List)
                  .cast<Json>()) {
            set['grams'] = 30000;
          }
        });
        data = await repo.read();
        expect(
          loadGuidance(
            e,
            data.sessions,
            plan: data.find(loadPlanId(e)),
            now: data.now(),
          ).startingGrams,
          30000,
        );
        expect(
          loadGuidance(
            e,
            data.sessions,
            plan: data.find(loadPlanId(e)),
            now: data.now(),
          ).isChange,
          false,
        );
      },
    );
    test('accepted load expires after long absence; only a fresh manual reset can override', () async {
      await insertHistory();
      await repo.saveLoad(
        e,
        42500,
        2500,
        recommended: true,
        expectedSources: ['latest', 'old'],
        ready: true,
        technique: true,
      );
      final data = await repo.read();
      final later = data.now().add(const Duration(days: 30));
      final plan = data.find(loadPlanId(e))!;
      expect(
        loadGuidance(e, data.sessions, plan: plan, now: later).startingGrams,
        isNull,
      );
      expect(
        loadGuidance(
          e,
          data.sessions,
          plan: {
            ...plan,
            'origin': 'manual',
            'acceptedAt': later.millisecondsSinceEpoch,
            'grams': 20000,
          },
          now: later,
        ).startingGrams,
        20000,
      );
      expect(
        loadGuidance(
          e,
          [],
          plan: {...plan, 'origin': 'manual'},
          now: later,
        ).startingGrams,
        isNull,
      );
    });

    test('acceptance checks fresh history, applies only pristine sets and is idempotent', () async {
      await insertHistory();
      final day = {
        ...(await repo.read()).days.first,
        'exercises': [e],
      };
      final id = await repo.start(day);
      var session = await repo.get(id);
      final sets = setsOf(session);
      expect(sets.first['grams'], 40000);
      await repo.editSet(id, e['id'] as String, sets.first['id'] as String, {
        'grams': 40000,
        'value': 12,
        'rir': 3,
      }, complete: true);
      final guide = loadGuidance(
        e,
        (await repo.read()).sessions,
        now: (await repo.read()).now(),
      );
      expect(
        await repo.saveLoad(
          e,
          42500,
          2500,
          sessionId: id,
          recommended: true,
          expectedSources: guide.sessionIds,
          ready: true,
          technique: true,
        ),
        1,
      );
      session = await repo.get(id);
      validateRows((await repo.read()).rows);
      expect(setsOf(session).first['grams'], 40000);
      expect(setsOf(session).last['grams'], 42500);
      expect(setsOf(session).first['status'], 'completed');
      expect(setsOf(session).last['status'], 'draft');
      await expectLater(
        repo.saveLoad(
          e,
          42500,
          2500,
          recommended: true,
          expectedSources: guide.sessionIds,
          ready: true,
          technique: true,
        ),
        throwsStateError,
      );
      expect(
        loadGuidance(
          e,
          (await repo.read()).sessions,
          plan: (await repo.read()).find(loadPlanId(e)),
          now: (await repo.read()).now(),
        ).startingGrams,
        42500,
      );
    });
    test('unconfirmed entered reps, raw load, and one confirmed side are preserved', () async {
      final day = {
        ...(await repo.read()).days.first,
        'exercises': [
          {...e, 'mode': 'separate', 'targetSets': 4},
        ],
      };
      final ex = maps(day['exercises']).single;
      final id = await repo.start(day);
      final sets = setsOf(await repo.get(id));
      await repo.editSet(id, e['id'] as String, sets[0]['id'] as String, {
        'grams': 40000,
        'right': 7,
      });
      await repo.completeSide(
        id,
        e['id'] as String,
        sets[1]['id'] as String,
        'right',
        {'grams': 40000, 'right': 10},
      );
      await repo.editSet(id, e['id'] as String, sets[2]['id'] as String, {
        'grams': 30000,
        'raw_grams': '٣٠',
      });
      expect(await repo.saveLoad(ex, 35000, 2500, sessionId: id), 1);
      final after = setsOf(await repo.get(id));
      expect(after.map((s) => s['grams']), [40000, 40000, 30000, 35000]);
      expect(confirmedSides(after[1]), ['right']);
      expect(after[0]['right'], 7);
    });
    test(
      'not-ready, changed sources and recovery cannot accept recommendation',
      () async {
        await insertHistory();
        await expectLater(
          repo.saveLoad(
            e,
            42500,
            2500,
            recommended: true,
            expectedSources: ['latest', 'old'],
          ),
          throwsStateError,
        );
        await expectLater(
          repo.saveLoad(
            e,
            42500,
            2500,
            recommended: true,
            expectedSources: ['stale'],
            ready: true,
            technique: true,
          ),
          throwsStateError,
        );
        final date = dateKey((await repo.read()).now());
        await repo.editDaily(date, (r) => r['recovery'] = true);
        await expectLater(
          repo.saveLoad(
            e,
            42500,
            2500,
            recommended: true,
            expectedSources: ['latest', 'old'],
            ready: true,
            technique: true,
          ),
          throwsStateError,
        );
        expect((await repo.read()).of('loadPlan'), isEmpty);
      },
    );
    test(
      'saved device load prefills a later session without completing anything',
      () async {
        await repo.saveLoad(e, 15000, 1250);
        final id = await repo.start({
          ...(await repo.read()).days.first,
          'exercises': [e],
        });
        expect(
          setsOf(await repo.get(id)).every(
            (s) =>
                s['grams'] == 15000 &&
                s['status'] == 'draft' &&
                s['value'] == null,
          ),
          true,
        );
      },
    );
    test('day cannot close with missing tasks; recovery closes without inventing workout', () async {
      await repo.ensureSchedules();
      final date = dateKey((await repo.read()).now());
      await expectLater(
        repo.editDaily(date, (_) {}, close: true),
        throwsStateError,
      );
      await repo.editDaily(date, (r) {
        r['recovery'] = true;
        r['checks'] = ['plan', 'rest', 'review'];
      });
      await repo.editDaily(date, (_) {}, close: true);
      expect((await repo.read()).find('daily_$date')!['closed'], true);
      expect((await repo.read()).sessions, isEmpty);
      await repo.editDaily(date, (r) => r['checks'] = <String>[]);
      expect((await repo.read()).find('daily_$date')!['closed'], false);
      await expectLater(repo.editDaily('2020-01-01', (_) {}), throwsStateError);
    });
    test(
      'new kinds validate and data-only backup preserves kg and task state',
      () async {
        await repo.saveLoad(e, 20000, 1250, maximum: 60000);
        final date = dateKey((await repo.read()).now());
        await repo.editDaily(date, (r) {
          r['checks'] = ['review'];
          r['custom'] = [
            {'id': 'one', 'title': 'مهمتي', 'done': true},
          ];
        });
        final rows = (await repo.read()).rows;
        validateRows(rows);
        final bad = rows.map(copy).toList();
        bad.firstWhere((r) => r['_kind'] == 'loadPlan')['equipmentId'] =
            'forged';
        expect(() => validateRows(bad), throwsFormatException);
        final forged = rows.map(copy).toList();
        forged.firstWhere((r) => r['_kind'] == 'daily')['checks'] = [
          'workout_fake',
        ];
        expect(() => validateRows(forged), throwsFormatException);
      },
    );
  });

  test('scheduled workout is automatic, partial cannot satisfy it and custom task blocks closure', () {
    const date = '2026-12-01';
    final record = newDaily(date);
    final schedules = <Json>[
      {'id': 'p1', 'date': date, 'name': 'حصة اليوم'},
    ];
    final sessions = <Json>[
      {'id': 's1', 'localDate': date, 'scheduleId': 'p1', 'status': 'partial'},
    ];
    expect(
      dailyTasks(
        date,
        record,
        schedules,
        sessions,
      ).firstWhere((t) => t.id == 'workout_p1').done,
      false,
    );
    sessions.first['status'] = 'completed';
    record['checks'] = ['plan', 'warmup', 'review'];
    expect(dailyReady(dailyTasks(date, record, schedules, sessions)), true);
    record['custom'] = [
      {'id': 'a', 'title': 'خاصة', 'done': false},
    ];
    expect(dailyReady(dailyTasks(date, record, schedules, sessions)), false);
    expect(
      dailyReady(
        dailyTasks('2026-12-02', newDaily('2026-12-02'), schedules, sessions),
      ),
      false,
    );
  });
}
