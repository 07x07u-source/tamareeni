import 'package:timezone/timezone.dart' as tz;

import '../../core/model.dart';
import 'nutrition_model.dart';
import 'nutrition_schedule.dart';

const nutritionKinds = {
  'nutrition_food',
  'nutrition_recipe',
  'nutrition_plan',
  'nutrition_settings',
  'nutrition_product',
  'nutrition_meta',
  'nutrition_occurrence',
  'nutrition_intake',
  'nutrition_fluid',
  'nutrition_supplement',
  'nutrition_draft',
  'nutrition_shopping',
};
void validateNutritionGraph(List<Json> rows) {
  final live = {
    for (final r in rows.where((r) => r['_deleted'] != true)) r['id']: r,
  };
  if (!live.values.any((r) => nutritionKinds.contains(r['_kind']))) return;
  for (final id in [
    'nutrition_meta',
    'nutrition_settings',
    'nutrition_plan',
    'n_product_gainer',
  ]) {
    if (!live.containsKey(id)) {
      throw const FormatException('نسخة التغذية غير كاملة.');
    }
  }
  for (final r in live.values) {
    if (r['_kind'] == 'nutrition_recipe') {
      for (final line in maps(r['ingredients'])) {
        if (live[line['foodId']]?['_kind'] != 'nutrition_food') {
          throw const FormatException('مرجع مكوّن الوصفة مفقود.');
        }
      }
    }
    if (r['_kind'] == 'nutrition_plan') {
      for (final day in (r['weekly'] as Map).values) {
        for (final id in day as List) {
          if (live[id]?['_kind'] != 'nutrition_recipe') {
            throw const FormatException('وصفة خطة الأسبوع مفقودة.');
          }
        }
      }
    }
    if (r['_kind'] == 'nutrition_fluid' && r['source'] != 'manual') {
      final source = live[r['sourceId']];
      if (source == null) {
        throw const FormatException('مصدر المشروب المرتبط مفقود.');
      }
      if (r['source'] == 'food') {
        final expected = beverageContributions(source)
            .where((f) => f['id'] == r['id'])
            .firstOrNull;
        if (expected == null ||
            Q.parse(expected['ml']) != Q.parse(r['ml']) ||
            expected['drink'] != r['drink'] ||
            expected['localDate'] != r['localDate']) {
          throw const FormatException('المشروب لا يطابق مكوّن الوجبة المسجلة.');
        }
      }
    }
  }
}

Q checkedQ(dynamic value, {bool positive = false, Q? maximum}) {
  final q = Q.parse(value);
  if (q < Q.zero ||
      (positive && q == Q.zero) ||
      q > (maximum ?? Q.parse('1000000000'))) {
    throw const FormatException('قيمة تغذية خارج النطاق.');
  }
  return q;
}

void validateNutritionSnapshot(Json snapshot) {
  validateCookingVideos(snapshot['videos'] ?? []);
  final lines = maps(snapshot['ingredients']);
  if (lines.map((l) => l['id']).toSet().length != lines.length) {
    throw const FormatException('معرف مكوّن مكرر.');
  }
  if (lines.length > 80) throw const FormatException('مكونات كثيرة.');
  for (final l in lines) {
    final f = Map<String, dynamic>.from(l['food'] as Map);
    validateNutritionRow({...f, '_kind': 'nutrition_food'});
    if (l['unit'] != f['unit']) {
      throw const FormatException('وحدة غير مطابقة للمرجع.');
    }
    if (l['quantity'] != null) checkedQ(l['quantity']);
  }
  final calculated = recomputeSnapshot(copy(snapshot));
  for (final k in nutrientKeys) {
    if (Q.parse((snapshot['totals'] as Map)[k]) !=
        Q.parse((calculated['totals'] as Map)[k])) {
      throw const FormatException('إجمالي التغذية لا يطابق المكونات.');
    }
  }
  if ((snapshot['unknown'] as List)
          .toSet()
          .difference((calculated['unknown'] as List).toSet())
          .isNotEmpty ||
      (calculated['unknown'] as List)
          .toSet()
          .difference((snapshot['unknown'] as List).toSet())
          .isNotEmpty) {
    throw const FormatException('حالة القيم المجهولة غير مطابقة.');
  }
}

void validateNutritionRow(Json r) {
  void date(dynamic value) {
    if (value is! String ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value) ||
        dateKey(DateTime.parse(value)) != value) {
      throw const FormatException('تاريخ تغذية غير صالح.');
    }
  }

  void time(dynamic value) {
    if (value is! String) throw const FormatException('وقت تغذية غير صالح.');
    clockMinutes(value);
  }

  void zone(dynamic value) {
    if (value is! String) throw const FormatException('منطقة زمنية مفقودة.');
    tz.getLocation(value);
  }

  void nutrients(dynamic map) {
    if (map is! Map) throw const FormatException('ملصق غذائي غير صالح.');
    for (final k in nutrientKeys) {
      if (!map.containsKey(k)) {
        throw const FormatException('القيمة المفقودة يجب أن تكون null.');
      }
      if (map[k] != null) checkedQ(map[k]);
    }
  }

  switch (r['_kind']) {
    case 'nutrition_food':
      if (r['name'] is! String ||
          r['state'] is! String ||
          !['g', 'ml'].contains(r['unit'])) {
        throw const FormatException('طعام غير صالح.');
      }
      checkedQ(r['basis'], positive: true);
      nutrients(r['nutrients']);
      if (r['includedMilkMl'] != null) checkedQ(r['includedMilkMl']);
      if (r['creatineGrams'] != null) {
        checkedQ(r['creatineGrams'], maximum: Q.parse('30'));
      }
    case 'nutrition_recipe':
      validateCookingVideos(r['videos'] ?? []);
      if (r['name'] is! String ||
          r['ingredients'] is! List ||
          (r['ingredients'] as List).length > 80) {
        throw const FormatException('وصفة غير صالحة.');
      }
      for (final line in maps(r['ingredients'])) {
        if (line['foodId'] is! String || !['g', 'ml'].contains(line['unit'])) {
          throw const FormatException('مرجع مكوّن غير صالح.');
        }
        checkedQ(line['quantity']);
      }
    case 'nutrition_plan':
      for (var day = 1; day <= 7; day++) {
        final ids = (r['weekly'] as Map)['$day'];
        final resolved = maps((r['resolvedWeekly'] as Map)['$day']);
        if (ids is! List || ids.length != 5 || resolved.length != 5) {
          throw const FormatException('خطة الأسبوع غير كاملة.');
        }
        for (final snap in resolved) {
          validateNutritionSnapshot(snap);
        }
      }
      for (final k in ['trainingTimes', 'restTimes']) {
        for (final slot in mealSlots) {
          time((r[k] as Map)[slot]);
        }
      }
    case 'nutrition_settings':
      zone(r['zone']);
      if (!['device', 'fixed'].contains(r['zoneMode']) ||
          !['suppress', 'allow'].contains(r['quietPolicy'])) {
        throw const FormatException('إعدادات توقيت غير صالحة.');
      }
      for (final key in [
        'wake',
        'sleep',
        'quietStart',
        'quietEnd',
        'creatineTime',
      ]) {
        time(r[key]);
      }
      checkedQ(r['waterTargetMl'], positive: true, maximum: Q.parse('6000'));
      checkedQ(r['leadMinutes'], maximum: Q.parse('180'));
      if (r['waterTimes'] is! List || (r['waterTimes'] as List).length > 8) {
        throw const FormatException('مواعيد ماء غير صالحة.');
      }
      for (final t in r['waterTimes'] as List) {
        time(t);
      }
      for (final slot in mealSlots) {
        for (final key in ['prepare', 'start', 'follow']) {
          if (((r['mealFlags'] as Map)[slot] as Map)[key] is! bool) {
            throw const FormatException('إعداد تذكير غير صالح.');
          }
        }
      }
    case 'nutrition_occurrence':
      date(r['localDate']);
      zone(r['zone']);
      time(r['time']);
      if (!mealSlots.contains(r['slot']) ||
          r['atUtc'] is! int ||
          r['revision'] is! int) {
        throw const FormatException('موعد وجبة غير صالح.');
      }
      validateNutritionSnapshot(
        Map<String, dynamic>.from(r['snapshot'] as Map),
      );
    case 'nutrition_intake':
      if (r['groupKey'] != r['occurrenceId']) {
        throw const FormatException('نطاق تسجيل الوجبة غير متطابق.');
      }
      date(r['localDate']);
      zone(r['zone']);
      if (r['atUtc'] is! int || r['atUtc'] < 0) {
        throw const FormatException('وقت تسجيل غير صالح.');
      }
      checkedQ(r['servings'], positive: true, maximum: Q.parse('20'));
      validateNutritionSnapshot(
        Map<String, dynamic>.from(r['snapshot'] as Map),
      );
    case 'nutrition_fluid':
      if (r['source'] != 'manual' && r['groupKey'] != r['sourceId']) {
        throw const FormatException('نطاق المشروب غير متطابق.');
      }
      date(r['localDate']);
      zone(r['zone']);
      checkedQ(r['ml'], positive: true, maximum: Q.parse('5000'));
      if (r['atUtc'] is! int ||
          !['water', 'milk', 'other'].contains(r['drink']) ||
          !['manual', 'food', 'mixing', 'supplement'].contains(r['source'])) {
        throw const FormatException('مشروب غير صالح.');
      }
    case 'nutrition_supplement':
      date(r['localDate']);
      zone(r['zone']);
      checkedQ(r['grams'], positive: true, maximum: Q.parse('30'));
      if (r['type'] != 'creatine' || r['atUtc'] is! int) {
        throw const FormatException('مكمل غير صالح.');
      }
    case 'nutrition_product':
      nutrients(r['nutrients']);
      if (r['basisGrams'] != null) checkedQ(r['basisGrams'], positive: true);
      if (!['powder', 'prepared'].contains(r['labelBasis'])) {
        throw const FormatException('حالة ملصق غير صالحة.');
      }
    case 'nutrition_draft':
      if (r['operationId'] is! String || r['lines'] is! Map) {
        throw const FormatException('مسودة غير صالحة.');
      }
    case 'nutrition_shopping':
      if (r['checked'] is! List || (r['checked'] as List).length > 10000) {
        throw const FormatException('قائمة مشتريات غير صالحة.');
      }
    case 'nutrition_meta':
      if (r['dataset'] is! String || r['version'] is! int) {
        throw const FormatException('مصدر تغذية غير صالح.');
      }
  }
  validateLabelPaths(r);
}

void validateCookingVideos(dynamic videos) {
  if (videos is! List || videos.length > 8) {
    throw const FormatException('مصادر فيديو غير صالحة.');
  }
  for (final v in videos) {
    if (v is! Map ||
        v['id'] is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(v['id']) ||
        [
          'title',
          'channel',
          'language',
        ].any((k) => v[k] is! String || (v[k] as String).length > 1000)) {
      throw const FormatException('رابط شرح أو بيانات ناشر غير صالحة.');
    }
  }
}

void validateLabelPaths(dynamic value) {
  if (value is Map) {
    for (final e in value.entries) {
      if (e.key == 'images') {
        if (e.value is! List ||
            (e.value as List).length > 6 ||
            (e.value as List).any(
              (p) =>
                  p is! String ||
                  !RegExp(r'^labels/[a-zA-Z0-9_-]{1,150}\.jpg$').hasMatch(p),
            )) {
          throw const FormatException('مسار ملصق غير صالح.');
        }
      } else {
        validateLabelPaths(e.value);
      }
    }
  } else if (value is List) {
    for (final v in value) {
      validateLabelPaths(v);
    }
  }
}

Set<String> labelPaths(dynamic value) {
  final paths = <String>{};
  void scan(dynamic v) {
    if (v is Map) {
      for (final e in v.entries) {
        if (e.key == 'images' && e.value is List) {
          paths.addAll((e.value as List).cast<String>());
        } else {
          scan(e.value);
        }
      }
    } else if (v is List) {
      for (final x in v) {
        scan(x);
      }
    }
  }

  scan(value);
  return paths;
}

void rewriteLabels(
  dynamic value,
  Map<String, String> replacements, {
  bool omit = false,
}) {
  if (value is Map) {
    for (final key in value.keys.toList()) {
      if (key == 'images') {
        value[key] = omit
            ? <String>[]
            : [
                for (final path in value[key] as List)
                  replacements[path] ?? path,
              ];
      } else {
        rewriteLabels(value[key], replacements, omit: omit);
      }
    }
  } else if (value is List) {
    for (final v in value) {
      rewriteLabels(v, replacements, omit: omit);
    }
  }
}
