import 'package:timezone/timezone.dart' as tz;

import '../../core/model.dart';
import '../../data/repository.dart';
import 'nutrition_model.dart';
import 'nutrition_schedule.dart';

Json nutritionSettings(AppData data) => data.find('nutrition_settings') ?? {};
String nutritionZone(AppData data) =>
    nutritionSettings(data)['zone'] as String? ?? 'Asia/Riyadh';
DateTime nutritionNow(AppData data) =>
    tz.TZDateTime.now(tz.getLocation(nutritionZone(data)));
bool nutritionTrainingDay(AppData data, String date) {
  if (date.compareTo(data.settings['scheduledThrough'] as String? ?? '') <= 0) {
    return data
        .of('schedule')
        .any((s) => s['date'] == date && s['status'] != 'skipped');
  }
  return data.days.any((d) => d['weekday'] == DateTime.parse(date).weekday);
}

List<Json> mealsFor(AppData data, String date) =>
    data
        .of('nutrition_occurrence')
        .where((r) => r['localDate'] == date)
        .toList()
      ..sort((a, b) => (a['atUtc'] as int).compareTo(b['atUtc'] as int));
List<Json> nutritionFor(AppData data, String kind, String date) =>
    data.of(kind).where((r) => r['localDate'] == date).toList();
Map<String, Json> foodMap(AppData data) => {
  for (final f in data.of('nutrition_food')) f['id'] as String: f,
};
Nutrients actualNutrition(AppData data, String date) => sumNutrition(
  nutritionFor(
    data,
    'nutrition_intake',
    date,
  ).map((r) => Map<String, dynamic>.from(r['snapshot'] as Map)),
);
Q fluidTotal(AppData data, String date, {String? drink}) =>
    nutritionFor(data, 'nutrition_fluid', date)
        .where((r) => drink == null || r['drink'] == drink)
        .fold(Q.zero, (q, r) => q + Q.parse(r['ml']));
({Q known, bool unknown}) creatineTotal(AppData data, String date) {
  var total = nutritionFor(
    data,
    'nutrition_supplement',
    date,
  ).fold(Q.zero, (q, d) => q + Q.parse(d['grams']));
  var unknown = false;
  for (final intake in nutritionFor(data, 'nutrition_intake', date)) {
    for (final line in maps((intake['snapshot'] as Map)['ingredients'])) {
      final food = line['food'] as Map;
      if (!food.containsKey('creatineGrams')) continue;
      if (food['creatineGrams'] == null) {
        unknown = true;
      } else if (line['quantity'] != null) {
        total =
            total +
            Q.parse(food['creatineGrams']) *
                Q.parse(line['quantity']) /
                Q.parse(food['basis']);
      }
    }
  }
  return (known: total, unknown: unknown);
}

class NutritionRepository {
  final Repository repo;
  NutritionRepository(this.repo);
  Future<void> ensureDay(String date) => repo.db.transaction(() async {
    final data = await repo.read();
    final plan = data.find('nutrition_plan')!;
    final zone = nutritionZone(data);
    final weekly = plan['resolvedWeekly'] as Map;
    final snapshots = maps(weekly['${DateTime.parse(date).weekday}']);
    final times =
        plan[nutritionTrainingDay(data, date) ? 'trainingTimes' : 'restTimes']
            as Map;
    for (var i = 0; i < mealSlots.length; i++) {
      final id = mealOccurrenceId(date, mealSlots[i]);
      if (data.rows.any((r) => r['id'] == id)) continue;
      final time = times[mealSlots[i]] as String;
      await repo.put('nutrition_occurrence', {
        'id': id,
        'localDate': date,
        'zone': zone,
        'time': time,
        'atUtc': wallTime(date, time, zone).millisecondsSinceEpoch,
        'slot': mealSlots[i],
        'snapshot': snapshots[i],
        'revision': 1,
        'logRevision': 0,
        'prepared': false,
        'skipped': false,
        'trainingDay': nutritionTrainingDay(data, date),
        'timeCustom': false,
      });
    }
  });
  Future<void> ensureHorizon() async {
    final data = await repo.read();
    final now = nutritionNow(data);
    for (var i = 0; i < 9; i++) {
      await ensureDay(dateKey(DateTime(now.year, now.month, now.day + i)));
    }
    await repo.db.transaction(() async {
      final current = await repo.read();
      final zone = nutritionZone(current);
      final today = dateKey(nutritionNow(current));
      final plan = current.find('nutrition_plan')!;
      for (final o in current.of('nutrition_occurrence')) {
        if ((o['localDate'] as String).compareTo(today) < 0 ||
            consumedServings(o['id'], current.of('nutrition_intake')) >
                Q.zero) {
          continue;
        }
        final training = nutritionTrainingDay(current, o['localDate']);
        final time = o['timeCustom'] == true || o['trainingDay'] == training
            ? o['time']
            : (plan[training ? 'trainingTimes' : 'restTimes']
                  as Map)[o['slot']];
        if (o['zone'] != zone || o['time'] != time) {
          await updateMeal(
            o['id'],
            time: time,
            zone: zone,
            timeCustom: o['timeCustom'] == true,
          );
        }
        if (o['trainingDay'] != training) {
          await repo.change(o['id'], (r) => r['trainingDay'] = training);
        }
      }
    });
  }

  Future<void> saveSettings(Json settings) =>
      repo.put('nutrition_settings', settings);
  Future<void> updateMeal(
    String id, {
    String? time,
    String? zone,
    Json? snapshot,
    bool? prepared,
    bool? skipped,
    bool timeCustom = true,
  }) => repo.db.transaction(() async {
    final data = await repo.read();
    final row = copy(data.find(id)!);
    if (snapshot != null &&
        consumedServings(id, data.of('nutrition_intake')) > Q.zero) {
      throw const FormatException(
        'هذه الوجبة مسجلة جزئيًا. صحّح التسجيل الموجود أولًا، أو عدّل خطة يوم لاحق.',
      );
    }
    if (time != null) {
      clockMinutes(time);
      row['time'] = time;
      row['timeCustom'] = timeCustom;
    }
    if (zone != null) {
      tz.getLocation(zone);
      row['zone'] = zone;
    }
    if (time != null || zone != null) {
      row['atUtc'] = wallTime(
        row['localDate'] as String,
        row['time'] as String,
        row['zone'] as String,
      ).millisecondsSinceEpoch;
    }
    if (snapshot != null) row['snapshot'] = snapshot;
    if (prepared != null) row['prepared'] = prepared;
    if (skipped != null) row['skipped'] = skipped;
    row['revision'] = (row['revision'] as int) + 1;
    await repo.put('nutrition_occurrence', row);
  });
  Future<void> savePlan(
    Json plan, {
    bool applyToday = false,
  }) => repo.db.transaction(() async {
    final data = await repo.read();
    final foods = foodMap(data);
    final recipes = {for (final r in data.of('nutrition_recipe')) r['id']: r};
    plan = copy(plan);
    plan['version'] = (plan['version'] as int? ?? 0) + 1;
    plan['resolvedWeekly'] = {
      for (final e in (plan['weekly'] as Map).entries)
        e.key: [
          for (final id in e.value as List) recipeSnapshot(recipes[id]!, foods),
        ],
    };
    final today = dateKey(nutritionNow(data));
    plan['effectiveFrom'] = applyToday
        ? today
        : dateKey(DateTime.parse(today).add(const Duration(days: 1)));
    await repo.put('nutrition_plan', plan);
    for (final occurrence in data.of('nutrition_occurrence')) {
      final date = occurrence['localDate'] as String;
      if (date.compareTo(plan['effectiveFrom'] as String) < 0 ||
          occurrence['custom'] == true ||
          consumedServings(occurrence['id'], data.of('nutrition_intake')) >
              Q.zero) {
        continue;
      }
      final index = mealSlots.indexOf(occurrence['slot']);
      final snap = maps(
        (plan['resolvedWeekly'] as Map)['${DateTime.parse(date).weekday}'],
      )[index];
      final times =
          plan[nutritionTrainingDay(data, date) ? 'trainingTimes' : 'restTimes']
              as Map;
      await updateMeal(
        occurrence['id'],
        time: times[occurrence['slot']],
        snapshot: snap,
        timeCustom: false,
      );
    }
  });
  Future<String> logMeal({
    required String operationId,
    String? occurrenceId,
    required Json snapshot,
    required Q servings,
    String? localDate,
    String? zone,
    int? atUtc,
    String note = '',
    Q? mixingWater,
    String? editingId,
    int? expectedRevision,
    Q? expectedConsumed,
  }) => repo.db.transaction(() async {
    final data = await repo.read();
    // Includes tombstones: replaying an old action never resurrects deleted food.
    if (editingId == null && data.rows.any((r) => r['id'] == operationId)) {
      return operationId;
    }
    if (servings <= Q.zero || servings > Q.parse('20')) {
      throw const FormatException('اختر حصة أكبر من صفر وحتى 20.');
    }
    final occurrence = occurrenceId == null ? null : data.find(occurrenceId);
    if (occurrenceId != null && occurrence == null) {
      throw const FormatException('الوجبة لم تعد موجودة.');
    }
    if (expectedConsumed != null &&
        consumedServings(occurrenceId!, data.of('nutrition_intake')) !=
            expectedConsumed) {
      throw const FormatException(
        'تغيّر تسجيل هذه الوجبة أثناء فتح الصفحة. راجع الكمية الحالية ثم أعد فتح التسجيل.',
      );
    }
    if (mixingWater != null &&
        (mixingWater < Q.zero || mixingWater > Q.parse('5000'))) {
      throw const FormatException('كمية ماء الخلط غير صالحة.');
    }
    final prior = editingId == null ? null : data.find(editingId);
    if (editingId != null && prior == null) {
      throw const FormatException('التسجيل المراد تصحيحه غير موجود.');
    }
    if (prior != null &&
        expectedRevision != null &&
        prior['revision'] != expectedRevision) {
      throw const FormatException(
        'تغيّر هذا التسجيل. افتحه مجددًا قبل التصحيح.',
      );
    }
    final requestedDate =
        prior?['localDate'] ??
        localDate ??
        occurrence?['localDate'] ??
        dateKey(nutritionNow(data));
    if ((requestedDate as String).compareTo(dateKey(nutritionNow(data))) > 0) {
      throw const FormatException(
        'يمكن تحضير وجبة مستقبلية، لكن تسجيل الأكل الفعلي يكون لليوم أو ليوم سابق.',
      );
    }
    if (atUtc != null &&
        atUtc > DateTime.now().millisecondsSinceEpoch + 60000) {
      throw const FormatException('وقت الأكل الفعلي لا يكون في المستقبل.');
    }
    final row = <String, dynamic>{
      'id': editingId ?? operationId,
      'occurrenceId': occurrenceId,
      'groupKey': occurrenceId,
      'localDate':
          prior?['localDate'] ??
          localDate ??
          occurrence?['localDate'] ??
          dateKey(nutritionNow(data)),
      'zone':
          prior?['zone'] ?? zone ?? occurrence?['zone'] ?? nutritionZone(data),
      'atUtc':
          atUtc ?? prior?['atUtc'] ?? DateTime.now().millisecondsSinceEpoch,
      'snapshot': copy(snapshot),
      'servings': servings.decimal,
      'note': note,
      'mixingWaterMl': mixingWater?.decimal,
      'revision': (prior?['revision'] as int? ?? 0) + 1,
    };
    final frozen = Map<String, dynamic>.from(row['snapshot'] as Map);
    if (maps(frozen['ingredients']).any((l) => l['quantity'] == null)) {
      throw const FormatException('حدد كمية كل مكوّن قبل الحفظ.');
    }
    if (prior != null) {
      for (final fluid
          in data
              .of('nutrition_fluid')
              .where((r) => r['sourceId'] == editingId)) {
        await repo.put('nutrition_fluid', fluid, deleted: true);
      }
    }
    await repo.put('nutrition_intake', row);
    for (final fluid in beverageContributions(row)) {
      await repo.put('nutrition_fluid', fluid);
    }
    if (mixingWater != null && mixingWater > Q.zero) {
      await repo.put('nutrition_fluid', {
        'id': 'fluid_${row['id']}_mix',
        'sourceId': row['id'],
        'groupKey': row['id'],
        'source': 'mixing',
        'drink': 'water',
        'ml': mixingWater.decimal,
        'localDate': row['localDate'],
        'zone': row['zone'],
        'atUtc': row['atUtc'],
      });
    }
    if (occurrence != null) {
      await repo.change(occurrenceId!, (o) {
        o['logRevision'] = (o['logRevision'] as int? ?? 0) + 1;
        o['skipped'] = false;
      });
    }
    return row['id'];
  });
  Future<void> deleteIntake(String id, {bool undo = false}) =>
      repo.db.transaction(() async {
        final data = await repo.read();
        final row = data.rows.firstWhere((r) => r['id'] == id);
        await repo.put('nutrition_intake', row, deleted: !undo);
        for (final fluid in data.rows.where(
          (r) => r['_kind'] == 'nutrition_fluid' && r['sourceId'] == id,
        )) {
          await repo.put('nutrition_fluid', fluid, deleted: true);
        }
        if (undo) {
          for (final f in beverageContributions(row)) {
            await repo.put('nutrition_fluid', f);
          }
          final mixing = row['mixingWaterMl'] == null
              ? Q.zero
              : Q.parse(row['mixingWaterMl']);
          if (mixing > Q.zero) {
            await repo.put('nutrition_fluid', {
              'id': 'fluid_${row['id']}_mix',
              'sourceId': row['id'],
              'groupKey': row['id'],
              'source': 'mixing',
              'drink': 'water',
              'ml': mixing.decimal,
              'localDate': row['localDate'],
              'zone': row['zone'],
              'atUtc': row['atUtc'],
            });
          }
        }
        if (row['occurrenceId'] != null &&
            data.find(row['occurrenceId']) != null) {
          await repo.change(
            row['occurrenceId'],
            (o) => o['logRevision'] = (o['logRevision'] as int? ?? 0) + 1,
          );
        }
      });
  Future<String> water(
    Q ml, {
    String? date,
    int? atUtc,
    String? id,
    String drink = 'water',
  }) async {
    if (ml <= Q.zero || ml > Q.parse('5000')) {
      throw const FormatException('أدخل كمية بين 1 و5000 مل.');
    }
    final data = await repo.read();
    id ??= 'n_fluid_${ids.v4()}';
    final old = data.find(id);
    if (old != null && old['source'] != 'manual') {
      throw const FormatException('عدّل المشروب من تسجيل الوجبة المرتبط به.');
    }
    await repo.put('nutrition_fluid', {
      'id': id,
      'ml': ml.decimal,
      'drink': drink,
      'source': 'manual',
      'localDate': old?['localDate'] ?? date ?? dateKey(nutritionNow(data)),
      'zone': old?['zone'] ?? nutritionZone(data),
      'atUtc': atUtc ?? old?['atUtc'] ?? DateTime.now().millisecondsSinceEpoch,
    });
    return id;
  }

  Future<String> creatine(Q grams, {Q? waterMl, String? date, int? atUtc}) =>
      repo.db.transaction(() async {
        if (grams <= Q.zero || grams > Q.parse('30')) {
          throw const FormatException('راجع كمية الكرياتين بالغرام.');
        }
        final data = await repo.read();
        final id = 'n_supp_${ids.v4()}';
        final row = {
          'id': id,
          'type': 'creatine',
          'grams': grams.decimal,
          'localDate': date ?? dateKey(nutritionNow(data)),
          'zone': nutritionZone(data),
          'atUtc': atUtc ?? DateTime.now().millisecondsSinceEpoch,
        };
        await repo.put('nutrition_supplement', row);
        if (waterMl != null && waterMl > Q.zero) {
          await repo.put('nutrition_fluid', {
            'id': 'fluid_${id}_mix',
            'sourceId': id,
            'source': 'supplement',
            'groupKey': id,
            'drink': 'water',
            'ml': waterMl.decimal,
            'localDate': row['localDate'],
            'zone': row['zone'],
            'atUtc': row['atUtc'],
          });
        }
        return id;
      });
  Future<void> deleteSupplement(String id) => repo.db.transaction(() async {
    final data = await repo.read();
    await repo.remove(id);
    for (final f
        in data.of('nutrition_fluid').where((f) => f['sourceId'] == id)) {
      await repo.remove(f['id']);
    }
  });
  Future<void> saveRecipe(Json recipe) async {
    final data = await repo.read();
    recipeSnapshot(recipe, foodMap(data));
    await repo.put('nutrition_recipe', {
      ...recipe,
      'version': (recipe['version'] as int? ?? 0) + 1,
    });
    // Future schedule changes require the user's explicit savePlan action.
  }

  Future<void> saveFood(Json food) async {
    final basis = Q.input(food['basis']?.toString());
    if (basis == null || basis <= Q.zero) {
      throw const FormatException('الكمية المرجعية يجب أن تكون أكبر من صفر.');
    }
    for (final value in (food['nutrients'] as Map).values) {
      if (value != null && Q.parse(value) < Q.zero) {
        throw const FormatException('القيم الغذائية لا تكون سالبة.');
      }
    }
    final old = (await repo.read()).find(food['id']);
    if (old != null &&
        (old['unit'] != food['unit'] || old['state'] != food['state'])) {
      throw const FormatException(
        'أنشئ مرجعًا جديدًا عند تغيير الوحدة أو حالة الطهي.',
      );
    }
    await repo.put('nutrition_food', {
      ...food,
      'version': (food['version'] as int? ?? 0) + 1,
    });
  }

  List<Json> shopping(AppData data, String start, int days, Q people) {
    final totals = <String, Json>{};
    final plan = data.find('nutrition_plan')!;
    for (var i = 0; i < days; i++) {
      final date = dateKey(DateTime.parse(start).add(Duration(days: i)));
      final actual = mealsFor(data, date);
      final snapshots = actual.isEmpty
          ? maps(
              (plan['resolvedWeekly']
                  as Map)['${DateTime.parse(date).weekday}'],
            )
          : actual
                .where((m) => m['skipped'] != true)
                .map((m) => Map<String, dynamic>.from(m['snapshot'] as Map));
      for (final snapshot in snapshots) {
        for (final line in maps(snapshot['ingredients'])) {
          if (line['quantity'] == null) continue;
          final food = Map<String, dynamic>.from(line['food'] as Map);
          final key = '${food['id']}|${food['unit']}|${food['state']}';
          final entry = totals.putIfAbsent(
            key,
            () => {
              'id': key,
              'food': food,
              'quantity': '0',
              'unit': food['unit'],
            },
          );
          entry['quantity'] =
              (Q.parse(entry['quantity']) + Q.parse(line['quantity']) * people)
                  .decimal;
        }
      }
    }
    return totals.values.toList();
  }
}
