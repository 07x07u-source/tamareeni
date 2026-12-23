import 'dart:convert';

import '../../core/model.dart';
import 'cooking_catalog.dart';
import 'nutrition_model.dart';
import 'seed_data.g.dart';

final nutritionSeed = jsonDecode(nutritionSeedJson) as Json;
List<Json> nutritionSeedRows() {
  final rows = <Json>[];
  final sources = {
    for (final source in maps(nutritionSeed['sources'])) source['id']: source,
  };
  for (final raw in maps(nutritionSeed['foods'])) {
    rows.add({
      '_kind': 'nutrition_food',
      'id': 'n_food_${raw['id']}',
      'key': raw['id'],
      'name': raw['name_ar'],
      'state': raw['measurement_state'],
      'unit': raw['unit'],
      'basis': raw['basis_quantity'],
      'nutrients': raw['nutrients_per_basis'],
      'source': sources[raw['source_id']],
      'sourceRecordId': raw['source_record_id'],
      'beverage': raw['id'] == 'milk' ? 'milk' : 'none',
      'version': 1,
    });
  }
  for (final raw in maps(nutritionSeed['meal_templates'])) {
    final ingredients = maps(raw['ingredients']);
    rows.add({
      '_kind': 'nutrition_recipe',
      'id': 'n_recipe_${raw['id']}',
      'key': raw['id'],
      'name': raw['name_ar'],
      'slot': raw['slot_type'],
      'version': 1,
      'ingredients': [
        for (var i = 0; i < ingredients.length; i++)
          {
            'id': 'line_${raw['id']}_$i',
            'foodId': 'n_food_${ingredients[i]['food_id']}',
            'quantity': ingredients[i]['quantity'],
            'unit': ingredients[i]['unit'],
            'note': ingredients[i]['portion_note_ar'],
          },
      ],
      'preparation': raw['preparation_ar'],
      'steps': [raw['preparation_ar']],
      'tools': raw['id'] == 'home_shake'
          ? ['ميزان مطبخ', 'كوب قياس', 'خلاط']
          : ['ميزان مطبخ', 'كوب قياس', 'أدوات التحضير المناسبة'],
      'videos': cookingVideos[raw['id']] ?? <Json>[],
      'mixingWaterOptional': raw['optional_mixing_water_ml'] != null,
    });
  }
  final weekly = {
    for (final day in maps(nutritionSeed['weekly_template']))
      '${day['iso_weekday']}': [
        for (final id in day['meal_template_ids'] as List) 'n_recipe_$id',
      ],
  };
  final times = <String, dynamic>{
    for (final v in maps(
      (nutritionSeed['suggested_schedule'] as Map)['meal_times'],
    ))
      v['slot_type'] as String: v['local_time'],
  };
  rows.add({
    '_kind': 'nutrition_plan',
    'id': 'nutrition_plan',
    'version': 1,
    'weekly': weekly,
    'trainingTimes': times,
    'restTimes': copy(times),
    'effectiveFrom': '2026-12-01',
  });
  rows.add({
    '_kind': 'nutrition_settings',
    'id': 'nutrition_settings',
    'zoneMode': 'device',
    'zone': 'Asia/Riyadh',
    'wake': '07:00',
    'sleep': '23:00',
    'quietStart': '23:00',
    'quietEnd': '07:00',
    'quietPolicy': 'suppress',
    'waterTargetMl': 2000,
    'trainingExtraMl': 500,
    'useTrainingExtra': false,
    'goalGrams': 75000,
    'referenceGrams': 54000,
    'referenceDate': '2026-11-23',
    'mealReminders': false,
    'leadMinutes': 30,
    'mealFlags': {
      for (final slot in mealSlots)
        slot: {'prepare': true, 'start': true, 'follow': false},
    },
    'waterReminders': false,
    'waterTimes': ['09:30', '12:30', '16:00', '19:00'],
    'creatineReminder': false,
    'creatineTime': '15:00',
    'creatineGrams': '3',
    'creatineStartedDate': null,
    'hour24': true,
  });
  rows.add({
    '_kind': 'nutrition_product',
    'id': 'n_product_gainer',
    'name': 'MASS FOOD SUPPLEMENT ADVANCED GAINER FORMULA',
    'company': '',
    'basisGrams': null,
    'scoopGrams': null,
    'nutrients': {for (final k in nutrientKeys) k: null},
    'creatineGrams': null,
    'labelBasis': 'powder',
    'labelMilkMl': null,
    'instructions': '',
    'images': <String>[],
    'version': 1,
  });
  rows.add({
    '_kind': 'nutrition_meta',
    'id': 'nutrition_meta',
    'dataset': nutritionSeed['dataset_id'],
    'version': 1,
    'referenceProfile': nutritionSeed['reference_profile'],
    'sources': nutritionSeed['sources'],
    'waterReference': nutritionSeed['fluid_plan'],
    'groceryReference': nutritionSeed['weekly_grocery_reference'],
  });
  final foods = {
    for (final row in rows.where((r) => r['_kind'] == 'nutrition_food'))
      row['id'] as String: row,
  };
  final recipes = {
    for (final row in rows.where((r) => r['_kind'] == 'nutrition_recipe'))
      row['id'] as String: row,
  };
  rows.firstWhere((r) => r['id'] == 'nutrition_plan')['resolvedWeekly'] = {
    for (final day in weekly.entries)
      day.key: [
        for (final id in day.value) recipeSnapshot(recipes[id]!, foods),
      ],
  };
  return rows;
}
