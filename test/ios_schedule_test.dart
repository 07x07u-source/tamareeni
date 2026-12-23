import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamareeni/core/model.dart';
import 'package:tamareeni/data/database.dart';
import 'package:tamareeni/data/repository.dart';
import 'package:tamareeni/features/nutrition/ios_schedule.dart';
import 'package:tamareeni/features/nutrition/nutrition_repository.dart';
import 'package:tamareeni/features/nutrition/nutrition_model.dart';
import 'package:tamareeni/features/nutrition/nutrition_schedule.dart';
import 'package:timezone/data/latest.dart' as tz;

void main() {
  const date = '2026-11-29', zone = 'Asia/Riyadh';
  final now = DateTime.utc(2026, 11, 29, 3);
  late AppDatabase db;
  late Repository repo;
  late NutritionRepository food;
  Future<List<Json>> events() async =>
      maps(iosReminderPlan(await repo.read(), now)['events']);
  setUp(() async {
    tz.initializeTimeZones();
    db = AppDatabase(NativeDatabase.memory());
    repo = Repository(db);
    await repo.seed();
    food = NutritionRepository(repo);
    await food.ensureDay(date);
  });
  tearDown(() async => db.close());
  Future<void> enable() async {
    await repo.change('nutrition_settings', (s) {
      s['mealReminders'] = true;
      s['waterReminders'] = true;
      s['creatineReminder'] = true;
      for (final flags in (s['mealFlags'] as Map).values) {
        flags['follow'] = true;
      }
    });
  }

  test('opt in only, Sunday first without changing a training date', () async {
    expect(await events(), isEmpty);
    expect(dateKey(weekStart(DateTime(2026, 12, 5))), date);
    expect(
      (await repo.read()).days.map((d) => d['weekday']),
      unorderedEquals([6, 1, 3, 5]),
    );
  });
  test(
    'prepare, start, follow-up, food logged cancellation and undo',
    () async {
      await enable();
      final meal = mealsFor(await repo.read(), date).first;
      final before = await events();
      final rows = before
          .where((r) => r['route'] == '/nutrition/meal/${meal['id']}')
          .toList();
      expect(rows.map((r) => r['at']), [
        for (final offset in [-30, 0, 30])
          (meal['atUtc'] as int) + offset * 60000,
      ]);
      await food.logMeal(
        operationId: 'breakfast-today',
        occurrenceId: meal['id'],
        snapshot: meal['snapshot'],
        servings: Q.parse('1'),
      );
      expect(
        (await events()).where((r) => r['route'] == rows.first['route']),
        isEmpty,
      );
      await food.deleteIntake('breakfast-today');
      expect(await events(), equals(before));
    },
  );
  test(
    'limit, deterministic deduplication, rolling refills, 14 weekly alarms',
    () async {
      await enable();
      for (var i = 1; i < 9; i++) {
        await food.ensureDay(dateKey(DateTime.utc(2026, 11, 29 + i)));
      }
      await repo.change('settings', (s) => s['reminders'] = true);
      for (final kind in ['weight', 'workout']) {
        await repo.put('reminder', {
          'id': 'reminder_$kind',
          'type': kind,
          'name': kind,
          'enabled': true,
          'days': [1, 2, 3, 4, 5, 6, 7, 7],
          'hour': 10,
          'minute': 20,
        });
      }
      final data = await repo.read();
      final plan = iosReminderPlan(data, now);
      final rows = maps(plan['events']);
      expect(rows.length, 62);
      expect(rows.map((r) => r['id']).toSet(), hasLength(62));
      expect(rows.where((r) => r['weekday'] != null), hasLength(14));
      expect(plan['deferred'], greaterThan(0));
      final timed = rows.skip(14).map((r) => r['at'] as int).toList();
      expect(timed, orderedEquals(timed.toList()..sort()));
      final next = maps(
        iosReminderPlan(data, now.add(const Duration(days: 1)))['events'],
      );
      expect(next.last['at'], greaterThan(timed.last));
      expect(iosReminderPlan(data, now), equals(plan));
    },
  );
  test(
    'water, creatine, custom sleep and cross-midnight quiet hours',
    () async {
      await enable();
      await repo.change('nutrition_settings', (s) {
        s['waterTimes'] = ['06:50', '10:00', '10:00', '20:01', '22:00'];
        s['quietStart'] = '20:00';
        s['quietEnd'] = '07:30';
      });
      final rows = await events();
      expect(rows.where((r) => r['id'].startsWith('water_')), hasLength(9));
      expect(rows.any((r) => r['id'] == 'creatine_$date'), isTrue);
      expect(
        rows.any(
          (r) => quietAt(
            DateTime.fromMillisecondsSinceEpoch(r['at']),
            zone,
            '20:00',
            '07:30',
          ),
        ),
        isFalse,
      );
      await food.water(Q.parse('2000'), date: date);
      await food.creatine(Q.parse('3'), date: date);
      final after = await events();
      expect(after.where((r) => r['id'].startsWith('water_')), hasLength(8));
      expect(after.where((r) => r['id'].startsWith('creatine_')), hasLength(8));
      expect(
        after.any(
          (r) =>
              r['id'].startsWith('water_${date}_') ||
              r['id'] == 'creatine_$date',
        ),
        isFalse,
      );
    },
  );
  test(
    'lead zero is one reminder and a prepared meal suppresses only preparation',
    () async {
      await enable();
      final m = mealsFor(await repo.read(), date).first;
      await food.updateMeal(m['id'], prepared: true);
      expect(
        (await events()).where(
          (r) => r['route'] == '/nutrition/meal/${m['id']}',
        ),
        hasLength(2),
      );
      await repo.change('nutrition_settings', (s) => s['leadMinutes'] = 0);
      expect(
        (await events()).any((r) => r['id'].endsWith('_prepare')),
        isFalse,
      );
    },
  );
}
