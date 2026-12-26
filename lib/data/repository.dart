import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';

import '../core/load_guide.dart';
import '../core/model.dart';
import '../features/daily/daily_model.dart';
import '../features/archive/archive_store.dart';
import '../features/nutrition/bootstrap.dart';
import 'database.dart';
import 'seed.dart';
import 'machine_plan.dart';
import 'ppl_catalog.dart';
import 'ppl_plan.dart';

const ids = Uuid();

class AppData {
  final List<Json> rows;
  AppData(this.rows);
  List<Json> of(String kind) => rows
      .where(
        (r) =>
            r['_kind'] == kind &&
            r['_deleted'] != true &&
            r['planArchived'] != true &&
            (kind != 'schedule' || r['status'] != 'skipped'),
      )
      .toList();
  Json? find(String id) {
    for (final r in rows) {
      if (r['id'] == id && r['_deleted'] != true) return r;
    }
    return null;
  }

  Json get profile => find('profile') ?? {};
  Json get settings => find('settings') ?? {};
  List<Json> get days => of('day')
    ..sort(
      (a, b) => weekOffset(a['weekday']).compareTo(weekOffset(b['weekday'])),
    );
  bool get caution {
    final today = dateKey(now());
    if (find('daily_$today')?['recovery'] == true) return true;
    return sessions.reversed
        .where((s) => !active(s) && s['status'] != 'cancelled')
        .take(1)
        .any((s) => setsOf(s).any(strained));
  }

  List<Json> get sessions => of('session')
    ..sort((a, b) => (a['startedAt'] as int).compareTo(b['startedAt'] as int));
  Json? get current {
    for (final s in sessions) {
      if (active(s)) return s;
    }
    return null;
  }

  DateTime now() => tz.TZDateTime.now(
    tz.getLocation(settings['zone'] as String? ?? 'Asia/Riyadh'),
  );
  Json forEquipment(Json exercise) {
    final ex = copy(exercise);
    final setups = <Json>[];
    final keys = <String>[];
    for (final id in List<String>.from(ex['equipmentIds'] as List? ?? [])) {
      if (find('equipment_profile_$id') == null &&
          find('equipment_profile_${id}_${ex['id']}') == null) {
        continue;
      }
      final profile = equipmentSettings(id, exerciseId: ex['id'] as String);
      setups.add(copy(profile));
      if (['machine', 'added', 'assistance'].contains(ex['load']) &&
          ['machine', 'cable'].contains(find(id)?['type']) &&
          (profile['deviceKey'] as String? ?? '').isNotEmpty) {
        keys.add(profile['deviceKey'] as String);
      }
    }
    ex['equipmentSetup'] = setups;
    if (keys.isNotEmpty) ex['equipmentInstance'] = keys.join('_');
    return ex;
  }

  Json equipmentSettings(String id, {String? exerciseId}) {
    final base =
        find('equipment_profile_$id') ??
        {
          'id': 'equipment_profile_$id',
          'equipmentId': id,
          'availability': 'unknown',
          'model': '',
          'deviceLabel': '',
          'seat': '',
          'pad': '',
          'grip': '',
          'images': <String>[],
        };
    if (exerciseId == null) return copy(base);
    final specific = find('equipment_profile_${id}_$exerciseId');
    return {
      ...copy(base),
      ...?specific,
      'id': 'equipment_profile_${id}_$exerciseId',
      'exerciseId': exerciseId,
      'model': base['model'],
      'deviceLabel': base['deviceLabel'] ?? '',
      if (base['deviceKey'] != null) 'deviceKey': base['deviceKey'],
      'images': (specific?['images'] as List? ?? []).isNotEmpty
          ? specific!['images']
          : base['images'],
    };
  }

  List<Json> history(Json ex) => sessions
      .where((s) => !active(s) && s['status'] != 'cancelled')
      .expand(
        (s) => maps(s['exercises'])
            .where((e) => scope(e) == scope(ex))
            .expand(
              (e) => maps(e['sets'])
                  .where(isWork)
                  .map(
                    (set) => {
                      ...confirmedSet(set),
                      'date': s['localDate'],
                      'sessionId': s['id'],
                      'exercise': e,
                    },
                  ),
            ),
      )
      .toList();
}

class Repository {
  final AppDatabase db;
  final Future<Json> Function()? clockSource;
  final ArchiveStore? archive;
  Repository(this.db, {this.clockSource, Directory? archiveRoot})
    : archive = archiveRoot == null ? null : ArchiveStore(db, archiveRoot);
  Future<Json> clock() async {
    if (clockSource != null) return clockSource!();
    final now = DateTime.now().millisecondsSinceEpoch;
    return {'wallMs': now, 'monoMs': now, 'bootMs': 0};
  }

  Json decode(StoredRecord r) => {
    ...jsonDecode(r.payload) as Json,
    'id': r.id,
    '_kind': r.kind,
    '_updated': r.updated,
    '_deleted': r.deleted,
  };
  Stream<AppData> watch() => db
      .select(db.records)
      .watch()
      .map((rows) => AppData(rows.map(decode).toList()));
  Future<AppData> read() async =>
      AppData((await db.select(db.records).get()).map(decode).toList());
  Future<Json?> timer() async {
    final r =
        await (db.select(db.records)
              ..where((r) => r.id.equals('timer') & r.deleted.equals(false)))
            .getSingleOrNull();
    return r == null ? null : decode(r);
  }

  Future<Json> get(String id) async => decode(
    await (db.select(db.records)..where((r) => r.id.equals(id))).getSingle(),
  );
  Future<void> put(
    String kind,
    Json body, {
    bool deleted = false,
    int? updated,
  }) async {
    final clean = copy(body)..removeWhere((k, v) => k.startsWith('_'));
    final refs = archive == null
        ? null
        : jsonEncode(await archive!.captureReferences(clean));
    await db
        .into(db.records)
        .insertOnConflictUpdate(
          RecordsCompanion.insert(
            id: body['id'] as String,
            kind: kind,
            status: Value(body['status'] as String? ?? ''),
            payload: jsonEncode(clean),
            updated: updated ?? DateTime.now().millisecondsSinceEpoch,
            deleted: Value(deleted),
            groupKey: Value(
              body['groupKey'] as String? ?? body['occurrenceId'] as String?,
            ),
            dateKey: Value(body['localDate'] as String?),
            archiveFiles: refs == null ? const Value.absent() : Value(refs),
          ),
        );
  }

  Future<void> change(String id, void Function(Json) edit) =>
      db.transaction(() async {
        final body = await get(id);
        edit(body);
        await put(body['_kind'] as String, body);
      });
  Future<void> saveEquipmentProfile(
    String equipmentId,
    Json patch, {
    String? exerciseId,
  }) => db.transaction(() async {
    final data = await read();
    if (data.find(equipmentId)?['_kind'] != 'equipment') {
      throw const FormatException('جهاز غير معروف.');
    }
    if (exerciseId != null &&
        !(data.find(exerciseId)?['equipmentIds'] as List? ?? []).contains(
          equipmentId,
        )) {
      throw const FormatException('هذه الأداة ليست ضمن الحركة.');
    }
    if (patch['availability'] != null &&
        ![
          'unknown',
          'available',
          'unavailable',
        ].contains(patch['availability'])) {
      throw const FormatException('حالة توفر غير صالحة.');
    }
    for (final key in ['model', 'deviceLabel', 'seat', 'pad', 'grip']) {
      if (patch[key] != null &&
          (patch[key] is! String || (patch[key] as String).length > 300)) {
        throw const FormatException('ملاحظة جهاز غير صالحة.');
      }
    }
    final old = data.equipmentSettings(equipmentId, exerciseId: exerciseId);
    final update = {
      ...old,
      for (final key in [
        'availability',
        'model',
        'deviceLabel',
        'seat',
        'pad',
        'grip',
      ])
        if (patch.containsKey(key)) key: patch[key],
    };
    if (exerciseId == null &&
        (update['model'] != old['model'] ||
            update['deviceLabel'] != old['deviceLabel'])) {
      update['deviceKey'] = ids.v4();
    }
    if (exerciseId != null) {
      update.remove('deviceKey');
      update['model'] = '';
      update['deviceLabel'] = '';
    }
    await put('equipmentProfile', update);
  });
  Future<void> remove(String id) => db.transaction(() async {
    final r = await get(id);
    await put(r['_kind'] as String, r, deleted: true);
  });
  Future<bool> _exists(String id) async =>
      (await (db.select(db.records)
            ..where((r) => r.id.equals(id) & r.deleted.equals(false)))
          .getSingleOrNull()) !=
      null;
  Future<void> seed() => db.transaction(() async {
    await _seedBase();
    await upgradeMachinePlan();
    await upgradePpl();
    if (!await _exists('nutrition_meta')) {
      for (final row in nutritionSeedRows()) {
        await put(row['_kind'] as String, row);
      }
    }
  });
  // The Records schema already stores versioned JSON. The marker, archive
  // snapshots and activation share one transaction, including on old imports.
  Future<void> upgradePpl() => db.transaction(() async {
    if (await _exists('training_$pplTemplate')) return;
    final data = await read();
    final now = data.now(), today = dateKey(now);
    final linked = data.sessions.map((s) => s['scheduleId']).toSet();
    final old = data.days.where((d) => d['templateId'] != pplTemplate).toList();
    for (final day in old) {
      await put('trainingTemplate', {
        'id': 'training_v2_${day['id']}',
        'templateId': day['templateId'] ?? machineTemplate,
        'day': copy(day),
        'savedAt': now.millisecondsSinceEpoch,
      });
      await put('day', {...day, 'planArchived': true});
    }
    final appointments =
        data
            .of('schedule')
            .where(
              (p) =>
                  old.any((d) => d['id'] == p['dayId']) &&
                  (p['date'] as String).compareTo(today) >= 0,
            )
            .toList()
          ..sort((a, b) => (a['date'] as String).compareTo(b['date']));
    for (final p in appointments.where((p) => !linked.contains(p['id']))) {
      await put('schedule', {...p, 'planArchived': true});
    }
    for (final t in pplEquipment) {
      if (data.find(t['id']) == null) await put('equipment', t);
    }
    final defaults = {for (final ex in machineExercises()) ex['id']: ex};
    final catalog = <String, Json>{};
    for (final ex in pplExercises()) {
      final prior = data.find(ex['id']);
      if (prior != null) {
        final original = defaults[ex['id']];
        for (final key in ['name', 'setup', 'steps', 'errors']) {
          final value = prior[key];
          if (value is String &&
              value.trim().isNotEmpty &&
              original?[key] != value) {
            ex[key] = value;
            if (key == 'name') ex['exerciseNameAr'] = value;
          }
        }
        for (final k in [
          'favorite',
          'equipmentId',
          'stepGrams',
          'stepsByScope',
          'plannedGrams',
          'notes',
          'equipmentNotes',
          'archived',
        ]) {
          if (prior.containsKey(k)) ex[k] = prior[k];
        }
      }
      catalog[ex['id']] = ex;
      await put('exercise', ex);
    }
    final preferences = data
        .of('reminder')
        .where((r) => r['type'] == 'workout' && r['enabled'] == true);
    for (final day in pplDays) {
      if (data.find(day['id']) != null) continue;
      final weekday = day['weekday'];
      final previous = old.where((d) => d['weekday'] == weekday).firstOrNull;
      final saved = preferences
          .where((r) => (r['days'] as List).contains(weekday))
          .firstOrNull;
      final timing =
          saved ?? previous ?? preferences.firstOrNull ?? old.firstOrNull;
      final slots = maps(day['slots']);
      await put('day', {
        'id': day['id'],
        'name': day['name'],
        'weekday': weekday,
        'templateId': pplTemplate,
        'version': 3,
        'hour': timing?['hour'] ?? 18,
        'minute': timing?['minute'] ?? 0,
        'learning': rampHint,
        'warmup': warmupNote,
        'exercises': [
          for (final slot in slots) {...catalog[slot['id']]!, ...slot},
        ],
      });
    }
    if (data.find('settings') == null) {
      await put('settings', {
        'id': 'settings',
        'theme': 'system',
        'zone': 'Asia/Riyadh',
        'startDate': today,
        'reminders': false,
        'notifications': false,
      });
    }
    if (data.profile.containsKey('targetGrams') &&
        data.profile['targetGrams'] == null) {
      await change('profile', (p) => p['targetGrams'] = 75000);
    }
    await change('settings', (s) {
      s['activeTemplate'] = pplTemplate;
      s['pplStart'] = today;
      s.remove('scheduledThrough');
    });
    await put('trainingTemplate', {
      'id': 'training_$pplTemplate',
      'templateId': pplTemplate,
      'appliedAt': now.millisecondsSinceEpoch,
      'days': pplDays.map((d) => d['id']).toList(),
    });
    await ensureSchedules();
    final after = await read();
    for (final appointment
        in after.of('schedule').where((p) => p['templateId'] == pplTemplate)) {
      final prior = appointments
          .where((a) => a['date'] == appointment['date'])
          .firstOrNull;
      if (prior == null) continue;
      final d = after.find(appointment['dayId']);
      final saved = preferences
          .where((r) => (r['days'] as List).contains(d?['weekday']))
          .firstOrNull;
      if (linked.contains(prior['id'])) {
        await put('schedule', {...appointment, 'planArchived': true});
      } else if (saved == null ||
          prior['hour'] != data.find(prior['dayId'])?['hour'] ||
          prior['minute'] != data.find(prior['dayId'])?['minute']) {
        await put('schedule', {
          ...appointment,
          'hour': prior['hour'],
          'minute': prior['minute'],
        });
      }
    }
  });

  Future<void> upgradeMachinePlan() => db.transaction(() async {
    if (await _exists('training_$machineTemplate')) return;
    final data = await read();
    final now = data.now();
    final until = dateKey(now.add(const Duration(days: 14)));
    final exercises = machineExercises();
    for (final item in machineEquipment()) {
      await put('equipment', item);
    }
    for (final exercise in exercises) {
      final old = data.find(exercise['id'] as String);
      // Descriptions and targets are upgraded, personal setup and favourites stay.
      if (old != null) {
        for (final key in [
          'favorite',
          'notes',
          'equipmentNotes',
          'equipmentId',
          'stepGrams',
          'plannedGrams',
        ]) {
          if (old.containsKey(key)) exercise[key] = old[key];
        }
      }
      if (exercise['templateId'] == machineTemplate) {
        exercise['learningUntil'] = until;
      }
      await put('exercise', exercise);
    }
    final days = machineDays(exercises);
    for (final day in days) {
      final old = data.find(day['id'] as String);
      if (old != null) {
        await put('trainingTemplate', {
          'id': 'training_previous_${day['id']}',
          'templateId': 'legacy_v1',
          'day': copy(old),
          'savedAt': now.millisecondsSinceEpoch,
        });
        day['version'] = (old['version'] as int? ?? 1) + 1;
        for (final key in ['weekday', 'hour', 'minute']) {
          if (old[key] != null) day[key] = old[key];
        }
      }
      await put('day', day);
      for (final appointment
          in data
              .of('schedule')
              .where(
                (s) =>
                    s['dayId'] == day['id'] &&
                    (s['date'] as String).compareTo(dateKey(now)) >= 0 &&
                    !data.sessions.any((v) => v['scheduleId'] == s['id']),
              )) {
        await put('schedule', {
          ...appointment,
          'planVersion': day['version'],
          'name': day['name'],
        });
      }
    }
    await put('trainingTemplate', {
      'id': 'training_$machineTemplate',
      'templateId': machineTemplate,
      'appliedAt': now.millisecondsSinceEpoch,
      'learningUntil': until,
      'days': days.map((d) => d['id']).toList(),
    });
    // Sessions already contain deep snapshots. No session row is changed here.
  });
  void notifyExternalChange() =>
      db.notifyUpdates({TableUpdate.onTable(db.records)});
  Future<void> _seedBase() => db.transaction(() async {
    if ((await (db.select(db.records)..limit(1)).get()).isNotEmpty) return;
    final ex = seedExercises();
    await put('profile', {
      'id': 'profile',
      'name': 'ياسر',
      'age': 18,
      'height': 174,
      'referenceGrams': 54000,
      'targetGrams': null,
      'level': 'مبتدئ',
      'goal': 'زيادة الوزن وبناء العضلات',
    });
    await put('settings', {
      'id': 'settings',
      'theme': 'dark',
      'zone': 'Asia/Riyadh',
      'zoneMode': 'fixed',
      'startDate': dateKey(tz.TZDateTime.now(tz.getLocation('Asia/Riyadh'))),
      'onboarded': false,
      'sound': true,
      'vibration': true,
      'reduced': false,
      'arabicNumbers': false,
      'reminders': false,
    });
    for (final e in ex) {
      await put('exercise', e);
    }
    for (final d in seedDays(ex)) {
      await put('day', d);
    }
  });
  Future<void> ensureSchedules() => db.transaction(() async {
    final data = await read();
    final now = data.now();
    var start = DateTime.parse(data.settings['startDate'] as String);
    final rollout = DateTime.tryParse(
      data.settings['pplStart'] as String? ?? '',
    );
    if (rollout != null && start.isBefore(rollout)) start = rollout;
    var cursor = data.settings['scheduledThrough'] == null
        ? DateTime(start.year, start.month, start.day)
        : DateTime.parse(data.settings['scheduledThrough'] as String)
              .add(const Duration(days: 1));
    if (cursor.isBefore(start)) cursor = start;
    final end = DateTime(
      now.year,
      now.month,
      now.day,
    ).add(const Duration(days: 35));
    // Bound first setup to ten years, without rewriting any existing appointment.
    if (end.difference(cursor).inDays > 3660) {
      cursor = end.subtract(const Duration(days: 3660));
    }
    final existing = data.rows.map((e) => e['id']).toSet();
    while (!cursor.isAfter(end)) {
      for (final day in data.days.where(
        (d) => d['weekday'] == cursor.weekday,
      )) {
        final id =
            'appointment_${data.settings['scheduleEpoch'] ?? 1}_${day['id']}_${dateKey(cursor)}';
        if (!existing.contains(id)) {
          await put('schedule', {
            'id': id,
            'dayId': day['id'],
            'templateId': day['templateId'],
            'name': day['name'],
            'originalDate': dateKey(cursor),
            'date': dateKey(cursor),
            'hour': day['hour'],
            'minute': day['minute'],
            'zone': data.settings['zone'],
            'planVersion': day['version'],
          });
        }
      }
      cursor = cursor.add(const Duration(days: 1));
    }
    if (data.settings['scheduledThrough'] == null ||
        (data.settings['scheduledThrough'] as String).compareTo(dateKey(end)) <
            0) {
      await change('settings', (s) => s['scheduledThrough'] = dateKey(end));
    }
  });
  Future<String> start(
    Json day, {
    String? scheduleId,
    DateTime? pastDate,
  }) => db.transaction(() async {
    final data = await read();
    if (data.current != null) return data.current!['id'] as String;
    if (scheduleId != null &&
        data.sessions.any(
          (s) => s['scheduleId'] == scheduleId && s['status'] != 'cancelled',
        )) {
      throw StateError('هذا الموعد مرتبط بحصة محفوظة بالفعل.');
    }
    final now = pastDate ?? data.now();
    final latestDay = data.find(day['id'] as String);
    final actualDay =
        pastDate == null &&
            latestDay != null &&
            (latestDay['version'] as int? ?? 0) > (day['version'] as int? ?? 0)
        ? latestDay
        : day;
    final time = await clock();
    final id = ids.v4();
    final caution = data.caution;
    final exercises = maps(actualDay['exercises']).map((e) {
      if (pastDate == null) {
        e['targetSets'] = trainingSets(e, data.settings, now, caution: caution);
      }
      final ex = data.forEquipment(e);
      final plan = data.find(loadPlanId(ex));
      final guide = pastDate == null
          ? loadGuidance(ex, data.sessions, plan: plan, now: now)
          : const LoadGuide(
              'manual',
              'تسجيل سابق',
              'سجل الأداء الفعلي دون تعبئة حمل مقترح.',
            );
      if (plan?['stepGrams'] != null) ex['stepGrams'] = plan!['stepGrams'];
      ex['sets'] = List.generate(
        e['optional'] == true && e['enabled'] != true
            ? 0
            : e['targetSets'] as int,
        (_) => {
          ...newSet(),
          if (guide.startingGrams != null) ...{
            'grams': guide.startingGrams,
            'status': 'draft',
          },
        },
      );
      return ex;
    }).toList();
    await put('session', {
      'id': id,
      'dayId': actualDay['id'],
      'name': actualDay['name'],
      'planVersion': actualDay['version'],
      'templateId': actualDay['templateId'],
      'warmup': actualDay['warmup'],
      'learning': actualDay['learning'],
      'scheduleId': scheduleId,
      'status': 'running',
      'startedAt': now.millisecondsSinceEpoch,
      'resumedAt': time['wallMs'],
      'resumedMono': time['monoMs'],
      'bootMs': time['bootMs'],
      'elapsedMs': 0,
      'zone': data.settings['zone'],
      'localDate': dateKey(now),
      'exercises': exercises,
      'manual': pastDate != null,
    });
    return id;
  });
  Future<void> moveDay(String id, String name, int weekday) =>
      db.transaction(() async {
        final data = await read();
        final origin = await get(id);
        final before = origin['weekday'] as int;
        if (weekday == recoveryWeekday && origin['templateId'] == pplTemplate) {
          throw StateError('السبت مخصص للراحة.');
        }
        final today = dateKey(data.now());
        final occupied = data.sessions.map((s) => s['scheduleId']).toSet();
        for (final d in data.days.where(
          (d) =>
              d['id'] == id || (weekday != before && d['weekday'] == weekday),
        )) {
          final target = d['id'] == id ? weekday : before;
          final nextName = d['id'] == id ? name : d['name'];
          final version = (d['version'] as int) + 1;
          await put('day', {
            ...d,
            'weekday': target,
            'name': nextName,
            'version': version,
          });
          for (final p
              in data
                  .of('schedule')
                  .where(
                    (p) =>
                        p['dayId'] == d['id'] &&
                        !occupied.contains(p['id']) &&
                        (p['date'] as String).compareTo(today) >= 0,
                  )) {
            final original = DateTime.parse(p['date']);
            final start = weekStart(original);
            final moved = target == d['weekday'] || p['moved'] == true
                ? original
                : DateTime(
                    start.year,
                    start.month,
                    start.day + weekOffset(target),
                  );
            await put('schedule', {
              ...p,
              'name': nextName,
              'planVersion': version,
              if (dateKey(moved).compareTo(today) >= 0) 'date': dateKey(moved),
            });
          }
        }
      });
  Future<void> extraRest(String appointmentId) => db.transaction(() async {
    final d = await read();
    if (d.sessions.any((s) => s['scheduleId'] == appointmentId)) {
      throw StateError('هذا الموعد مرتبط بحصة محفوظة.');
    }
    final p = await get(appointmentId);
    await put('schedule', {...p, 'status': 'skipped'});
    if (p['date'] == dateKey(d.now())) {
      await editDaily(p['date'], (day) => day['recovery'] = true);
    }
  });

  Future<void> setOptional(
    String sessionId,
    String exerciseId,
    bool enabled,
  ) => change(sessionId, (s) {
    if (s['status'] != 'running') throw StateError('استأنف الحصة أولًا.');
    final ex = (s['exercises'] as List).cast<Json>().firstWhere(
      (e) => e['id'] == exerciseId,
    );
    if (ex['optional'] != true) throw const FormatException('هذا تمرين أساسي.');
    if (ex['enabled'] == enabled) return;
    final sets = maps(ex['sets']);
    if (!enabled && sets.any((v) => !pristine(v))) {
      throw StateError('توجد نتائج؛ احتفظ بها ولا تعطل التمرين بعد التسجيل.');
    }
    ex['enabled'] = enabled;
    ex['sets'] = enabled
        ? List.generate(ex['targetSets'] as int, (_) => newSet())
        : <Json>[];
  });
  Future<void> replaceExercise(
    String sessionId,
    String originalId,
    String replacementId, {
    bool permanent = false,
  }) => db.transaction(() async {
    final data = await read(), session = await get(sessionId);
    if (session['status'] != 'running') throw StateError('استأنف الحصة أولًا.');
    final list = maps(session['exercises']);
    final index = list.indexWhere((e) => e['id'] == originalId);
    if (index < 0) throw StateError('التمرين لم يعد موجودًا.');
    final original = list[index];
    if (maps(original['sets']).any(
      (s) =>
          hasConfirmed(s) ||
          strained(s) ||
          (s['effort'] ?? '') != '' ||
          [
            'value',
            'right',
            'left',
            'leftGrams',
            'rir',
          ].any((f) => s[f] != null) ||
          (s['raw_grams'] as String? ?? '').isNotEmpty ||
          (s['note'] as String? ?? '').isNotEmpty,
    )) {
      throw StateError(
        'هناك أداء مسجل، بما فيه جهة واحدة؛ احتفظ به قبل اختيار بديل.',
      );
    }
    if (list.any((e) => e['id'] == replacementId)) {
      throw StateError('البديل موجود في الحصة بالفعل.');
    }
    final base = data.find(replacementId);
    if (base == null || base['_kind'] != 'exercise') {
      throw StateError('البديل غير متاح.');
    }
    if (permanent) {
      final day = await get(session['dayId']);
      final planned = maps(day['exercises']);
      final pos = planned.indexWhere(
        (e) => (e['slotId'] ?? e['id']) == (original['slotId'] ?? originalId),
      );
      if (day['planArchived'] == true ||
          pos < 0 ||
          planned.any((e) => e['id'] == replacementId)) {
        throw StateError('تغيّر موضع التمرين أو أن البديل موجود في الخطة.');
      }
      planned[pos] = alternative(planned[pos], base);
      await put('day', {
        ...day,
        'exercises': planned,
        'version': (day['version'] as int) + 1,
      });
    }
    final replacement = data.forEquipment(alternative(original, base));
    replacement['replacesId'] = originalId;
    replacement['replacesName'] = original['name'];
    replacement['plannedGrams'] = null;
    replacement['sets'] = List.generate(
      replacement['optional'] == true && replacement['enabled'] != true
          ? 0
          : replacement['targetSets'] as int,
      (_) => newSet(),
    );
    list[index] = replacement;
    session['exercises'] = list;
    await put('session', session);
  });
  static Json newSet({String type = 'work'}) => {
    'id': ids.v4(),
    'type': type,
    'status': 'planned',
    'grams': null,
    'value': null,
    'right': null,
    'left': null,
    'rir': null,
    'effort': null,
    'note': '',
    'pain': false,
  };

  // Only untouched work sets can receive a planned load. Never rewrite actual
  // performance, even when one side or an unconfirmed repetition was entered.
  static bool pristine(Json set) =>
      set['type'] == 'work' &&
      ['planned', 'draft'].contains(set['status']) &&
      !hasConfirmed(set) &&
      ['value', 'right', 'left', 'leftGrams', 'rir', 'effort', 'note'].every(
        (k) =>
            (set[k] == null || set[k] == '') &&
            (set['raw_$k'] as String? ?? '').isEmpty,
      ) &&
      !strained(set) &&
      (set['raw_grams'] as String? ?? '').isEmpty;

  Future<int> saveLoad(
    Json exercise,
    int weight,
    int step, {
    int? maximum,
    String? sessionId,
    bool recommended = false,
    List<String> expectedSources = const [],
    bool ready = false,
    bool technique = false,
  }) => db.transaction(() async {
    if (!hasLoad(exercise) ||
        exercise['unit'] != 'reps' ||
        weight <= 0 ||
        weight > 2000000 ||
        step <= 0 ||
        step > 100000 ||
        (maximum != null && (maximum < weight || maximum > 2000000))) {
      throw const FormatException(
        'تحقق من وزن البداية وأصغر زيادة وحد الجهاز بالكيلوجرام.',
      );
    }
    final data = await read();
    Json actual = exercise;
    Json? session;
    if (sessionId != null) {
      session = data.find(sessionId);
      if (session == null || session['status'] != 'running') {
        throw StateError('استأنف الحصة لتعديل الحمل.');
      }
      actual = maps(session['exercises'])
          .firstWhere((e) => e['id'] == exercise['id']);
      if (scope(actual) != scope(exercise)) {
        throw StateError('تغير الجهاز؛ افتح إعداد الحمل من جديد.');
      }
    }
    final recovery =
        data.find('daily_${dateKey(data.now())}')?['recovery'] == true;
    if (recommended) {
      final guide = loadGuidance(
        actual,
        data.sessions,
        plan: data.find(loadPlanId(actual)),
        now: data.now(),
      );
      if (!ready ||
          !technique ||
          recovery ||
          !guide.isChange ||
          guide.candidateGrams != weight ||
          jsonEncode(guide.sessionIds) != jsonEncode(expectedSources)) {
        throw StateError(
          'تغير السجل أو الجاهزية؛ راجع الاقتراح المحدث قبل قبوله.',
        );
      }
      // The caller cannot supply a different progression step or device limit.
      final old = data.find(loadPlanId(actual));
      if (step != (old?['stepGrams'] ?? actual['stepGrams']) ||
          maximum != old?['maxGrams']) {
        throw StateError('تغير إعداد الجهاز؛ راجع الاقتراح.');
      }
    }
    final plan = {
      'id': loadPlanId(actual),
      'scope': scope(actual),
      'exerciseId': actual['id'],
      'equipmentId': actual['equipmentId'] ?? '',
      'equipmentInstance': actual['equipmentInstance'] ?? '',
      'exerciseName': actual['name'],
      'load': actual['load'],
      'mode': actual['mode'],
      'unit': actual['unit'],
      'targetSets': actual['targetSets'],
      'min': actual['min'],
      'max': actual['max'],
      'grams': weight,
      'stepGrams': step,
      'maxGrams': maximum,
      'acceptedAt': DateTime.now().millisecondsSinceEpoch,
      'origin': recommended ? 'recommendation' : 'manual',
      'basedOn': recommended ? expectedSources : <String>[],
      if (recommended)
        'basedOnFingerprint': loadHistoryStamp(
          actual,
          data.sessions,
          expectedSources,
        ),
    };
    await put('loadPlan', plan);
    var applied = 0;
    if (session != null &&
        !recovery &&
        loadGuidance(actual, data.sessions, plan: plan, now: data.now()).kind !=
            'blocked') {
      for (final e in (session['exercises'] as List).cast<Json>()) {
        if (scope(e) != scope(actual)) continue;
        e['stepGrams'] = step;
        for (final set in (e['sets'] as List).cast<Json>()) {
          if (!pristine(set)) continue;
          set['grams'] = weight;
          set['status'] = 'draft';
          set['loadRevision'] = (set['loadRevision'] as int? ?? 0) + 1;
          applied++;
        }
      }
      await put('session', session);
    }
    return applied;
  });

  Future<void> editDaily(
    String date,
    void Function(Json) edit, {
    bool close = false,
  }) => db.transaction(() async {
    final data = await read();
    if (date != dateKey(data.now())) {
      throw StateError('انتقل إلى مهام اليوم الحالي.');
    }
    final record = copy(data.find('daily_$date') ?? newDaily(date));
    if (record['closed'] == true && !close) record['closed'] = false;
    edit(record);
    if (close) {
      final tasks = dailyTasks(
        date,
        record,
        data.of('schedule'),
        data.sessions,
      );
      if (!dailyReady(tasks)) {
        throw StateError('أكمل المهام المطلوبة، أو اختر يوم تعافٍ صراحةً.');
      }
      record['closed'] = true;
      record['closedAt'] = DateTime.now().millisecondsSinceEpoch;
    }
    await put('daily', record);
  });
  Future<void> editSet(
    String sessionId,
    String exId,
    String setId,
    Json patch, {
    bool complete = false,
  }) => change(sessionId, (s) {
    final ex = (s['exercises'] as List).cast<Json>().firstWhere(
      (e) => e['id'] == exId,
    );
    final set = (ex['sets'] as List).cast<Json>().firstWhere(
      (e) => e['id'] == setId,
    );
    if (complete && set['status'] == 'completed') return;
    final sides = confirmedSides(set).toSet();
    if (!complete && patch.isEmpty) sides.clear();
    if (patch.containsKey('grams') && patch['grams'] != set['grams']) {
      sides.remove('right');
      if (set['leftGrams'] == null) sides.remove('left');
    }
    if (patch.containsKey('leftGrams') &&
        patch['leftGrams'] != set['leftGrams']) {
      sides.remove('left');
    }
    for (final side in ['right', 'left']) {
      if (patch.containsKey(side) && patch[side] != set[side]) {
        sides.remove(side);
      }
    }
    set.addAll(patch);
    if (complete) {
      if (!setValid(set, ex)) {
        throw const FormatException(
          'أدخل الحمل والأداء الصحيح لكل جهة قبل التأكيد.',
        );
      }
      set['status'] = 'completed';
      if (ex['mode'] == 'separate') set['completedSides'] = ['right', 'left'];
    } else {
      set['status'] = 'draft';
      if (ex['mode'] == 'separate') set['completedSides'] = sides.toList();
    }
  });
  Future<void> completeSide(
    String sessionId,
    String exId,
    String setId,
    String side,
    Json patch,
  ) => change(sessionId, (session) {
    if (!['right', 'left'].contains(side)) {
      throw const FormatException('جهة غير صالحة.');
    }
    final ex = (session['exercises'] as List).cast<Json>().firstWhere(
      (e) => e['id'] == exId,
    );
    final set = (ex['sets'] as List).cast<Json>().firstWhere(
      (s) => s['id'] == setId,
    );
    if (ex['mode'] != 'separate') {
      throw const FormatException('هذا التمرين لا يسجل بالجهات.');
    }
    final done = confirmedSides(set).toSet();
    if (done.contains(side)) return;
    set.addAll(patch);
    if (!setValid({...set, 'right': set[side], 'left': set[side]}, ex)) {
      throw const FormatException('أدخل حملًا وأداءً صحيحًا للجهة المختارة.');
    }
    done.add(side);
    set['completedSides'] = done.toList();
    set['status'] = done.length == 2 ? 'completed' : 'draft';
  });
  Future<void> sessionStatus(String id, String status, {DateTime? end}) async {
    final time = await clock();
    await change(id, (s) {
      final now = end ?? DateTime.now();
      s['elapsedMs'] =
          elapsedSeconds(s, now, clock: end == null ? time : null) * 1000;
      s['resumedAt'] = status == 'running' ? now.millisecondsSinceEpoch : null;
      s['resumedMono'] = status == 'running' ? time['monoMs'] : null;
      s['bootMs'] = time['bootMs'];
      if (status == 'completed' &&
          (requiredTotal(s) == 0 || requiredCompleted(s) < requiredTotal(s))) {
        status = 'partial';
      }
      if (status == 'cancelled' && setsOf(s).any(hasConfirmed)) {
        status = 'partial';
      }
      s['status'] = status;
      if (!active(s)) s['endedAt'] = now.millisecondsSinceEpoch;
    });
  }

  Future<void> reset() => db.transaction(() async {
    await db.delete(db.records).go();
    await seed();
  });
}
