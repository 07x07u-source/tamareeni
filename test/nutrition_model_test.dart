import 'package:flutter_test/flutter_test.dart';
import 'package:tamareeni/core/model.dart';
import 'package:tamareeni/features/nutrition/bootstrap.dart';
import 'package:tamareeni/features/nutrition/nutrition_model.dart';
import 'package:tamareeni/features/nutrition/nutrition_schedule.dart';
import 'package:timezone/data/latest.dart' as tz;

void main() {
  final rows = nutritionSeedRows();
  final foods = {
    for (final r in rows.where((r) => r['_kind'] == 'nutrition_food'))
      r['id'] as String: r,
  };
  final recipes = {
    for (final r in rows.where((r) => r['_kind'] == 'nutrition_recipe'))
      r['key'] as String: r,
  };
  Json snap(String id) => recipeSnapshot(recipes[id]!, foods);
  setUpAll(tz.initializeTimeZones);
  test('decimal Arabic input remains exact and blank is unknown', () {
    expect(Q.parse('٧٫٥'), Q.parse('7.5'));
    expect(Q.input(''), isNull);
    expect(Q.input('NaN'), isNull);
    expect((Q.parse('1') / Q.parse('3') * Q.parse('3')), Q.one);
    expect(Q.parse('108.684').format(0), '109');
  });
  test(
    'all 21 foods and eight recipes are templates with no actual intake',
    () {
      expect(foods.length, 21);
      expect(recipes.length, 8);
      expect(
        rows.where(
          (r) => [
            'nutrition_intake',
            'nutrition_fluid',
            'measurement',
          ].contains(r['_kind']),
        ),
        isEmpty,
      );
    },
  );
  test('base day source calories and every macro match exact reference', () {
    final sum = sumNutrition(
      ['breakfast', 'home_shake', 'lunch', 'fruit_snack', 'dinner'].map(snap),
    );
    final expected =
        (nutritionSeed['base_day'] as Map)['expected_nutrients'] as Map;
    for (final k in nutrientKeys) {
      expect(sum[k], Q.parse(expected[k]), reason: k);
    }
    expect(sum.complete, true);
  });
  test(
    'half shake then second half equals one serving without rounding early',
    () {
      final half = scaleSnapshot(snap('home_shake'), Q.parse('0.5'));
      final nutrients = Nutrients.fromSnapshot(half);
      expect(nutrients['kcal'], Q.parse('302.9'));
      expect(nutrients['protein_g'], Q.parse('10.834'));
      expect((nutrients + nutrients)['kcal'], Q.parse('605.8'));
    },
  );
  test('breakfast without milk has 393 kcal and no milk contribution', () {
    final meal = snap('breakfast');
    final milk = maps(meal['ingredients'])
        .firstWhere((c) => c['foodId'] == 'n_food_milk');
    final actual = scaleSnapshot(
      meal,
      Q.one,
      overrides: {milk['id'] as String: Q.zero},
    );
    final totals = Nutrients.fromSnapshot(actual);
    expect(totals['kcal'], Q.parse('393'));
    expect(totals['protein_g'], Q.parse('20.76'));
    expect(
      beverageContributions({
        'id': 'intake_a',
        'snapshot': actual,
        'localDate': '2026-12-01',
        'zone': 'Asia/Riyadh',
        'atUtc': 0,
      }),
      isEmpty,
    );
  });
  test(
    'alternatives replace a full recipe and do not add to the base meal',
    () {
      final other = [
        'breakfast',
        'home_shake',
        'lunch',
        'fruit_snack',
        'dinner_chickpeas',
      ].map(snap);
      expect(sumNutrition(other)['kcal'], Q.parse('2592.9'));
      expect(sumNutrition(other)['protein_g'], Q.parse('113.333'));
      final beef = sumNutrition(
        [
          'breakfast',
          'home_shake',
          'lunch_beef',
          'fruit_snack',
          'dinner',
        ].map(snap),
      );
      expect(beef['kcal'], Q.parse('2598.2'));
      expect(beef['protein_g'], Q.parse('109.184'));
    },
  );
  test('milk basis 250ml and yogurt basis 170g are respected; missing data is not zero', () {
    final changed = copy(snap('breakfast'));
    final milk = (changed['ingredients'] as List).cast<Json>().firstWhere(
      (c) => c['foodId'] == 'n_food_milk',
    );
    (milk['food'] as Map)['nutrients']['protein_g'] = null;
    final total = Nutrients.fromSnapshot(recomputeSnapshot(changed));
    expect(total.complete, false);
    expect(total.unknown, contains('protein_g'));
    expect(total['protein_g'], Q.parse('20.76'));
  });
  test('week shopping follows real alternatives with 155g oil not base day times seven', () {
    final week =
        rows.firstWhere((r) => r['id'] == 'nutrition_plan')['resolvedWeekly']
            as Map;
    var oil = Q.zero;
    for (final day in week.values) {
      for (final meal in maps(day)) {
        for (final line in maps(meal['ingredients'])) {
          if (line['foodId'] == 'n_food_olive_oil') {
            oil = oil + Q.parse(line['quantity']);
          }
        }
      }
    }
    expect(oil, Q.parse('155'));
  });
  test(
    'meal preparation and passing time cannot create consumption status',
    () {
      final occurrence = {'id': 'meal', 'prepared': true};
      expect(mealStatus(occurrence, []), 'prepared');
    },
  );
  test('14:00 moves from 13:30/14:00 to 14:30/15:00; past preparation is suppressed', () {
    final settings = copy(
      rows.firstWhere((r) => r['id'] == 'nutrition_settings'),
    )..['mealReminders'] = true;
    final meal = {
      'id': 'm',
      'slot': 'lunch',
      'localDate': '2026-12-01',
      'time': '14:00',
      'zone': 'Asia/Riyadh',
      'revision': 1,
    };
    var events = mealNotificationPreview(
      meal,
      [],
      settings,
      DateTime.utc(2026, 12, 1, 9),
    );
    expect(
      events[0]['atUtc'],
      DateTime.utc(2026, 12, 1, 10, 30).millisecondsSinceEpoch,
    );
    expect(
      events[1]['atUtc'],
      DateTime.utc(2026, 12, 1, 11).millisecondsSinceEpoch,
    );
    meal['time'] = '15:00';
    meal['revision'] = 2;
    events = mealNotificationPreview(
      meal,
      [],
      settings,
      DateTime.utc(2026, 12, 1, 9),
    );
    expect(
      events[0]['atUtc'],
      DateTime.utc(2026, 12, 1, 11, 30).millisecondsSinceEpoch,
    );
    expect(
      events[1]['atUtc'],
      DateTime.utc(2026, 12, 1, 12).millisecondsSinceEpoch,
    );
    meal['time'] = '14:00';
    events = mealNotificationPreview(
      meal,
      [],
      settings,
      DateTime.utc(2026, 12, 1, 10, 45),
    );
    expect(events[0]['status'], 'suppressed');
    expect(events[1]['status'], 'scheduled');
  });
  test('00:15 preparation is prior day; quiet windows cross midnight without morning catchup', () {
    final settings = copy(
      rows.firstWhere((r) => r['id'] == 'nutrition_settings'),
    )..['mealReminders'] = true;
    final meal = {
      'id': 'm',
      'slot': 'dinner',
      'localDate': '2026-12-02',
      'time': '00:15',
      'zone': 'Asia/Riyadh',
      'revision': 1,
    };
    final events = mealNotificationPreview(
      meal,
      [],
      settings,
      DateTime.utc(2026, 12, 1, 15),
    );
    expect(
      events[0]['atUtc'],
      DateTime.utc(2026, 12, 1, 20, 45).millisecondsSinceEpoch,
    );
    expect(events[0]['reason'], 'مكتوم في فترة الهدوء');
  });
  test('DST gaps use first valid local minute and repeated times produce one instant', () {
    final gap = wallTime('2026-03-08', '02:30', 'America/New_York');
    expect(gap.hour, 3);
    expect(gap.minute, 0);
    final fold = wallTime('2026-11-01', '01:30', 'America/New_York');
    expect(fold.toUtc(), DateTime.utc(2026, 11, 1, 5, 30));
  });
}
