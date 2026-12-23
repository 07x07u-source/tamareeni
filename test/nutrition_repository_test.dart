import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamareeni/core/model.dart';
import 'package:tamareeni/data/database.dart';
import 'package:tamareeni/data/repository.dart';
import 'package:tamareeni/features/backup/backup_service.dart';
import 'package:tamareeni/features/nutrition/nutrition_model.dart';
import 'package:tamareeni/features/nutrition/nutrition_repository.dart';
import 'package:timezone/data/latest.dart' as tz;

void main() {
  late AppDatabase db;
  late Repository repo;
  late NutritionRepository nutrition;
  late Directory root;
  setUp(() async {
    tz.initializeTimeZones();
    root = await Directory.systemTemp.createTemp('tamareeni_nutrition_');
    db = AppDatabase(NativeDatabase(File('${root.path}/db.sqlite')));
    repo = Repository(db);
    nutrition = NutritionRepository(repo);
    await repo.seed();
    await repo.ensureSchedules();
    await nutrition.ensureDay('2026-12-01');
  });
  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });
  Json meal(AppData d, String slot) =>
      mealsFor(d, '2026-12-01').firstWhere((m) => m['slot'] == slot);
  test('idempotent seed preserves existing profile, workout schedule, weights and actual history', () async {
    await repo.change('profile', (p) {
      p['name'] = 'اسم محفوظ';
      p['referenceGrams'] = 62000;
    });
    await repo.put('measurement', {
      'id': 'old_weight',
      'type': 'weight',
      'date': '2026-11-30',
      'value': 62,
      'unit': 'kg',
      'note': '',
    });
    final before = await repo.read();
    await repo.seed();
    final after = await repo.read();
    expect(after.rows.length, before.rows.length);
    expect(after.profile['name'], 'اسم محفوظ');
    expect(after.find('old_weight')!['value'], 62);
    expect(after.of('nutrition_intake'), isEmpty);
    expect(after.of('nutrition_fluid'), isEmpty);
    expect(after.of('day').length, 4);
  });
  test('two half shakes add up; duplicated operation and deleted-action replay never double food or fluids', () async {
    var d = await repo.read();
    final m = meal(d, 'home_shake');
    final half = scaleSnapshot(
      Map<String, dynamic>.from(m['snapshot'] as Map),
      Q.parse('0.5'),
    );
    for (final id in ['first', 'first', 'second']) {
      await nutrition.logMeal(
        operationId: id,
        occurrenceId: m['id'],
        snapshot: half,
        servings: Q.parse('0.5'),
        mixingWater: Q.parse('75'),
      );
    }
    d = await repo.read();
    expect(actualNutrition(d, '2026-12-01')['kcal'], Q.parse('605.8'));
    expect(fluidTotal(d, '2026-12-01', drink: 'milk'), Q.parse('250'));
    expect(fluidTotal(d, '2026-12-01', drink: 'water'), Q.parse('150'));
    expect(mealStatus(m, d.of('nutrition_intake')), 'full');
    await nutrition.deleteIntake('first');
    await nutrition.logMeal(
      operationId: 'first',
      occurrenceId: m['id'],
      snapshot: half,
      servings: Q.parse('0.5'),
    );
    d = await repo.read();
    expect(d.of('nutrition_intake').length, 1);
    expect(fluidTotal(d, '2026-12-01', drink: 'milk'), Q.parse('125'));
    await nutrition.deleteIntake('first', undo: true);
    expect(
      fluidTotal(await repo.read(), '2026-12-01', drink: 'milk'),
      Q.parse('250'),
    );
  });
  test('preparing and skipping never create intake; partial prevents replacing an entire meal', () async {
    var d = await repo.read();
    final m = meal(d, 'breakfast');
    await nutrition.updateMeal(m['id'], prepared: true);
    expect((await repo.read()).of('nutrition_intake'), isEmpty);
    await nutrition.logMeal(
      operationId: 'part',
      occurrenceId: m['id'],
      snapshot: scaleSnapshot(
        Map<String, dynamic>.from(m['snapshot'] as Map),
        Q.parse('0.5'),
      ),
      servings: Q.parse('0.5'),
    );
    expect(
      () => nutrition.updateMeal(
        m['id'],
        snapshot: Map<String, dynamic>.from(m['snapshot'] as Map),
      ),
      throwsFormatException,
    );
  });
  test('atomic correction replaces milk contributions instead of appending and keeps original date', () async {
    final d = await repo.read();
    final m = meal(d, 'breakfast');
    final full = Map<String, dynamic>.from(m['snapshot'] as Map);
    await nutrition.logMeal(
      operationId: 'food',
      occurrenceId: m['id'],
      snapshot: full,
      servings: Q.one,
    );
    final noMilk = scaleSnapshot(
      full,
      Q.one,
      overrides: {'line_breakfast_2': Q.zero},
    );
    await nutrition.logMeal(
      operationId: 'unused',
      editingId: 'food',
      occurrenceId: m['id'],
      snapshot: noMilk,
      servings: Q.one,
      localDate: '2026-12-02',
    );
    final after = await repo.read();
    expect(after.of('nutrition_intake').length, 1);
    expect(after.find('food')!['localDate'], '2026-12-01');
    expect(fluidTotal(after, '2026-12-01', drink: 'milk'), Q.zero);
    expect(actualNutrition(after, '2026-12-01')['kcal'], Q.parse('393'));
    await nutrition.deleteIntake('food');
    await nutrition.deleteIntake('food', undo: true);
    expect(
      fluidTotal(await repo.read(), '2026-12-01', drink: 'milk'),
      Q.zero,
      reason: 'Undo must not revive milk removed by an earlier correction.',
    );
  });
  test('stale dialog detects a notification action before logging another full meal', () async {
    final d = await repo.read();
    final m = meal(d, 'lunch');
    final s = Map<String, dynamic>.from(m['snapshot'] as Map);
    await nutrition.logMeal(
      operationId: 'native',
      occurrenceId: m['id'],
      snapshot: s,
      servings: Q.one,
    );
    expect(
      () => nutrition.logMeal(
        operationId: 'stale',
        occurrenceId: m['id'],
        snapshot: s,
        servings: Q.one,
        expectedConsumed: Q.zero,
      ),
      throwsFormatException,
    );
  });
  test('recipe and food edits cannot change old snapshots; explicit plan update refreshes future only', () async {
    var d = await repo.read();
    final m = meal(d, 'home_shake');
    final s = Map<String, dynamic>.from(m['snapshot'] as Map);
    await nutrition.logMeal(
      operationId: 'history',
      occurrenceId: m['id'],
      snapshot: s,
      servings: Q.one,
    );
    final oats = copy(d.find('n_food_oats')!);
    (oats['nutrients'] as Map)['kcal'] = '500';
    await nutrition.saveFood(oats);
    await nutrition.savePlan(d.find('nutrition_plan')!);
    d = await repo.read();
    expect(actualNutrition(d, '2026-12-01')['kcal'], Q.parse('605.8'));
    expect((d.find(m['id'])!['snapshot'] as Map)['display']['kcal'], '606');
  });
  test(
    'creatine mixing water counts once and deletion removes linked water',
    () async {
      final id = await nutrition.creatine(
        Q.parse('3'),
        waterMl: Q.parse('250'),
        date: '2026-12-01',
      );
      expect(fluidTotal(await repo.read(), '2026-12-01'), Q.parse('250'));
      await nutrition.deleteSupplement(id);
      expect(fluidTotal(await repo.read(), '2026-12-01'), Q.zero);
    },
  );
  test('actual training-day schedules override template weekdays after moving appointment', () async {
    final d = await repo.read();
    final dates = d.of('schedule');
    final s = dates.first;
    final date = s['date'];
    expect(nutritionTrainingDay(d, date), true);
    await repo.change(s['id'], (r) => r['date'] = '2099-01-01');
    final after = await repo.read();
    expect(
      nutritionTrainingDay(after, date),
      dates.any((r) => r['id'] != s['id'] && r['date'] == date),
    );
  });
  test('new backups include nutrition and local labels; JSON explicitly omits image files', () async {
    await Directory('${root.path}/labels').create();
    await File('${root.path}/labels/local.jpg').writeAsBytes([1, 2, 3]);
    await repo.change(
      'n_product_gainer',
      (p) => p['images'] = ['labels/local.jpg'],
    );
    final backup = BackupService(repo, root);
    final full = await backup.export();
    final preview = await backup.inspect(full);
    expect(preview.rows.any((r) => r['_kind'] == 'nutrition_food'), true);
    await backup.restore(preview);
    final d = await repo.read();
    expect((d.find('n_product_gainer')!['images'] as List).length, 1);
    final json = await backup.export(type: 'json');
    final doc = jsonDecode(await json.readAsString());
    expect(doc['version'], 2);
    final jp = await backup.inspect(json);
    expect(
      (jp.rows.firstWhere((r) => r['id'] == 'n_product_gainer')['images']
          as List),
      isEmpty,
    );
    await jp.stage.delete(recursive: true);
  });
  test('legacy schema-2 JSON restores without dropping workouts and seeds templates only', () async {
    final d = await repo.read();
    final old = d.rows
        .where((r) => !r['_kind'].toString().startsWith('nutrition_'))
        .toList();
    final file = File('${root.path}/legacy.json');
    await file.writeAsString(
      jsonEncode({
        'format': 'tamareeni',
        'version': 1,
        'schema': 2,
        'records': old,
      }),
    );
    final backup = BackupService(repo, root);
    final preview = await backup.inspect(file);
    await backup.restore(preview);
    final restored = await repo.read();
    expect(restored.of('day').length, 4);
    expect(restored.of('nutrition_food').length, 21);
    expect(restored.of('nutrition_intake'), isEmpty);
  });
  test('CSV includes frozen nutrition and fluid values and escapes spreadsheet formulas', () async {
    final d = await repo.read();
    final m = meal(d, 'home_shake');
    await nutrition.logMeal(
      operationId: 'csv_food',
      occurrenceId: m['id'],
      snapshot: scaleSnapshot(
        Map<String, dynamic>.from(m['snapshot'] as Map),
        Q.parse('0.5'),
      ),
      servings: Q.parse('0.5'),
      note: '=1+1',
    );
    final file = await BackupService(repo, root).export(type: 'csv');
    final text = await file.readAsString();
    expect(text, contains('"kcal"'));
    expect(text, contains('"302.9"'));
    expect(text, contains('"10.834"'));
    expect(text, contains("'=1+1"));
    expect(text, contains('nutrition_fluid'));
  });
}
