import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../core/load_guide.dart';
import '../../core/model.dart';
import '../../data/repository.dart';
import '../music/music_model.dart';
import '../nutrition/nutrition_model.dart';
import '../nutrition/nutrition_validation.dart';
import '../progress/progress_model.dart';

const maxBackupBytes = 256 * 1024 * 1024;
const maxJsonBytes = 64 * 1024 * 1024;

class BackupPreview {
  final Directory stage;
  final List<Json> rows;
  final bool full;
  BackupPreview(this.stage, this.rows, this.full);
  int count(String kind) =>
      rows.where((r) => r['_kind'] == kind && r['_deleted'] != true).length;
}

String csvCell(dynamic value) {
  var text = (value ?? '').toString();
  if (value is String && RegExp(r'^[\s]*[=+@-]').hasMatch(text)) {
    text = "'$text";
  }
  return '"${text.replaceAll('"', '""')}"';
}

void validDate(dynamic value) {
  if (value is! String ||
      !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value) ||
      dateKey(DateTime.parse(value)) != value) {
    throw const FormatException('تاريخ غير صالح.');
  }
}

bool intRange(dynamic value, int min, int max) =>
    value is int && value >= min && value <= max;
void validEquipmentProfile(Json r) {
  if (r['exerciseId'] != null && r['exerciseId'] is! String) {
    throw const FormatException('مرجع حركة غير صالح.');
  }
  if (r['equipmentId'] is! String ||
      !['unknown', 'available', 'unavailable'].contains(r['availability']) ||
      [
        'model',
        'seat',
        'pad',
        'grip',
      ].any((k) => r[k] is! String || (r[k] as String).length > 300) ||
      (r['deviceLabel'] != null &&
          (r['deviceLabel'] is! String ||
              (r['deviceLabel'] as String).length > 300)) ||
      (r['deviceKey'] != null &&
          (r['deviceKey'] is! String ||
              !RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(r['deviceKey']))) ||
      r['images'] is! List ||
      (r['images'] as List).length > 1 ||
      (r['images'] as List).any(
        (v) =>
            v is! String ||
            !RegExp(r'^labels/[A-Za-z0-9_-]{1,150}\.jpg$').hasMatch(v),
      )) {
    throw const FormatException('إعدادات أو صورة جهاز غير صالحة.');
  }
}

void validExercise(Json e) {
  if (e['equipmentInstance'] != null &&
      (e['equipmentInstance'] is! String ||
          !RegExp(r'^[A-Za-z0-9_-]{1,500}$')
              .hasMatch(e['equipmentInstance']))) {
    throw const FormatException('هوية جهاز غير صالحة.');
  }
  if (e['learningUntil'] != null) validDate(e['learningUntil']);
  if (e['equipmentIds'] != null &&
      (e['equipmentIds'] is! List ||
          (e['equipmentIds'] as List).any((v) => v is! String))) {
    throw const FormatException('مراجع أجهزة غير صالحة.');
  }
  for (final field in ['optional', 'enabled']) {
    if (e[field] != null && e[field] is! bool) {
      throw const FormatException('حالة اختيارية غير صالحة.');
    }
  }
  if (e['equipment'] != null) {
    if (e['equipment'] is! List ||
        (e['equipment'] as List).any((v) => v is! Map)) {
      throw const FormatException('بيانات جهاز غير صالحة.');
    }
    for (final tool in maps(e['equipment'])) {
      if (['id', 'nameAr', 'nameEn', 'type'].any((k) => tool[k] is! String)) {
        throw const FormatException('اسم جهاز غير كامل.');
      }
    }
  }
  if (e['equipmentSetup'] != null) {
    if (e['equipmentSetup'] is! List ||
        (e['equipmentSetup'] as List).any((v) => v is! Map)) {
      throw const FormatException('إعداد جهاز غير صالح.');
    }
    for (final p in maps(e['equipmentSetup'])) {
      validEquipmentProfile(p);
    }
  }
  for (final key in [
    'id',
    'name',
    'english',
    'tool',
    'setup',
    'steps',
    'errors',
    'breathing',
    'safety',
    'source',
    'reviewed',
    'equipmentId',
  ]) {
    if (e[key] is! String) throw const FormatException('وصف تمرين غير كامل.');
  }
  if (![
        'machine',
        'total',
        'perHand',
        'body',
        'added',
        'assistance',
      ].contains(e['load']) ||
      !['together', 'separate'].contains(e['mode']) ||
      !['reps', 'seconds'].contains(e['unit']) ||
      !intRange(e['targetSets'], 1, 20) ||
      !intRange(e['min'], 1, 10000) ||
      !intRange(e['max'], 1, 10000) ||
      (e['max'] as int) < (e['min'] as int) ||
      !intRange(e['rest'], 0, 3600)) {
    throw const FormatException('تعريف أداء التمرين غير صالح.');
  }
  for (final key in ['primary', 'secondary', 'alternatives']) {
    if (e[key] is! List || (e[key] as List).any((v) => v is! String)) {
      throw const FormatException('مراجع عضلات أو بدائل غير صالحة.');
    }
  }
  if (e['load'] == 'machine' && (e['equipmentId'] as String).isEmpty) {
    throw const FormatException('معرف الجهاز مفقود.');
  }
  if (e['stepGrams'] != null && !intRange(e['stepGrams'], 1, 100000)) {
    throw const FormatException('درجة الحمل غير صالحة.');
  }
}

void validateRows(List<Json> rows, {bool full = false}) {
  if (rows.length > 50000) {
    throw const FormatException('عدد السجلات أكبر من الحد المدعوم.');
  }
  final ids = <String>{};
  var ongoing = 0;
  const kinds = {
    'profile',
    'settings',
    'exercise',
    'day',
    'schedule',
    'session',
    'measurement',
    'photo',
    'reminder',
    'loadPlan',
    'daily',
    'music',
    'equipment',
    'equipmentProfile',
    'trainingTemplate',
  };
  for (final r in rows) {
    if (r['id'] is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{1,200}$').hasMatch(r['id'] as String) ||
        !ids.add(r['id'] as String) ||
        !(kinds.contains(r['_kind']) || nutritionKinds.contains(r['_kind'])) ||
        r['_updated'] is! int) {
      throw const FormatException('معرفات مكررة أو نوع سجل غير مدعوم.');
    }
    if (r['_deleted'] == true) continue;
    if (nutritionKinds.contains(r['_kind'])) {
      validateNutritionRow(r);
      continue;
    }
    switch (r['_kind']) {
      case 'equipment':
        if (r['nameAr'] is! String ||
            r['nameEn'] is! String ||
            r['type'] is! String ||
            r['aliases'] is! List ||
            (r['aliases'] as List).any((v) => v is! String)) {
          throw const FormatException('تعريف جهاز غير صالح.');
        }
      case 'equipmentProfile':
        validEquipmentProfile(r);
      case 'trainingTemplate':
        if (r['templateId'] is! String ||
            (r['day'] != null && r['day'] is! Map)) {
          throw const FormatException('نسخة قالب غير صالحة.');
        }
      case 'music':
        validateMusicRecord(r);
      case 'loadPlan':
        if (r['origin'] == 'recommendation' &&
            (!RegExp(r'^[a-f0-9]{64}$')
                    .hasMatch(r['basedOnFingerprint'] as String? ?? '') ||
                r['basedOn'] is! List ||
                !intRange((r['basedOn'] as List).length, 1, 2))) {
          throw const FormatException('مصادر قبول الحمل غير صالحة.');
        }
        if (r['exerciseId'] is! String ||
            r['exerciseName'] is! String ||
            r['equipmentId'] is! String ||
            !['machine', 'total', 'perHand', 'added'].contains(r['load']) ||
            !['together', 'separate'].contains(r['mode']) ||
            r['unit'] != 'reps' ||
            !intRange(r['targetSets'], 1, 20) ||
            !intRange(r['min'], 1, 10000) ||
            !intRange(r['max'], 1, 10000) ||
            r['min'] > r['max'] ||
            !intRange(r['grams'], 1, 2000000) ||
            !intRange(r['stepGrams'], 1, 100000) ||
            (r['maxGrams'] != null &&
                !intRange(r['maxGrams'], r['grams'] as int, 2000000)) ||
            r['acceptedAt'] is! int ||
            !['manual', 'recommendation'].contains(r['origin']) ||
            r['basedOn'] is! List ||
            (r['basedOn'] as List).length > 2 ||
            (r['basedOn'] as List).any((v) => v is! String)) {
          throw const FormatException('خطة حمل غير صالحة.');
        }
        final target = {...r, 'id': r['exerciseId']};
        if (r['scope'] != scope(target) || r['id'] != loadPlanId(target)) {
          throw const FormatException('نطاق حمل غير متطابق.');
        }
      case 'daily':
        if ((r['walkMinutes'] != null &&
                !intRange(r['walkMinutes'], 0, 1440)) ||
            (r['sleepMinutes'] != null &&
                !intRange(r['sleepMinutes'], 0, 1440)) ||
            (r['lightActivity'] != null && r['lightActivity'] is! String)) {
          throw const FormatException('سجل نشاط غير صالح.');
        }
        validDate(r['date']);
        if (r['id'] != 'daily_${r['date']}' ||
            r['closed'] is! bool ||
            r['recovery'] is! bool ||
            r['checks'] is! List ||
            (r['checks'] as List).any(
              (v) => !['plan', 'warmup', 'rest', 'review'].contains(v),
            ) ||
            r['custom'] is! List ||
            (r['custom'] as List).length > 12 ||
            r['note'] is! String ||
            (r['note'] as String).length > 1000) {
          throw const FormatException('مهام يومية غير صالحة.');
        }
        final taskIds = <String>{};
        for (final task in maps(r['custom'])) {
          if (task['id'] is! String ||
              !RegExp(r'^[A-Za-z0-9_-]{1,80}$')
                  .hasMatch(task['id'] as String) ||
              !taskIds.add(task['id'] as String) ||
              task['title'] is! String ||
              (task['title'] as String).trim().isEmpty ||
              (task['title'] as String).length > 120 ||
              task['done'] is! bool) {
            throw const FormatException('مهمة خاصة غير صالحة.');
          }
        }
      case 'profile':
        if (r['id'] != 'profile' ||
            r['name'] is! String ||
            !intRange(r['age'], 1, 120) ||
            r['height'] is! num ||
            (r['height'] as num) < 50 ||
            (r['height'] as num) > 250 ||
            !intRange(r['referenceGrams'], 1, 1000000) ||
            r['level'] is! String ||
            r['goal'] is! String ||
            (r['targetGrams'] != null &&
                !intRange(r['targetGrams'], 1, 1000000))) {
          throw const FormatException('ملف شخصي غير صالح.');
        }
      case 'exercise':
        validExercise(r);
      case 'schedule':
        validDate(r['date']);
        validDate(r['originalDate']);
        if (r['dayId'] is! String ||
            r['name'] is! String ||
            r['zone'] is! String ||
            !intRange(r['hour'], 0, 23) ||
            !intRange(r['minute'], 0, 59)) {
          throw const FormatException('موعد غير صالح.');
        }
        tz.getLocation(r['zone'] as String);
      case 'reminder':
        if (r['name'] is! String ||
            r['enabled'] is! bool ||
            !['workout', 'weight'].contains(r['type']) ||
            r['days'] is! List ||
            (r['days'] as List).any((d) => !intRange(d, 1, 7)) ||
            !intRange(r['hour'], 0, 23) ||
            !intRange(r['minute'], 0, 59)) {
          throw const FormatException('تذكير غير صالح.');
        }
      case 'session':
        if (![
              'running',
              'paused',
              'completed',
              'partial',
              'cancelled',
            ].contains(r['status']) ||
            r['startedAt'] is! int ||
            r['localDate'] is! String) {
          throw const FormatException('حصة غير صالحة.');
        }
        validDate(r['localDate']);
        if (r['name'] is! String ||
            !intRange(r['elapsedMs'], 0, 315360000000) ||
            r['zone'] is! String ||
            r['exercises'] is! List ||
            (r['exercises'] as List).length > 100) {
          throw const FormatException('بيانات حصة غير مكتملة.');
        }
        tz.getLocation(r['zone'] as String);
        if (active(r)) ongoing++;
        final setIds = <String>{};
        for (final ex in maps(r['exercises'])) {
          validExercise(ex);
          if (ex['id'] is! String ||
              ex['name'] is! String ||
              ex['targetSets'] is! int) {
            throw const FormatException('نسخة تمرين غير صالحة.');
          }
          for (final s in maps(ex['sets'])) {
            for (final key in [
              'grams',
              'leftGrams',
              'value',
              'right',
              'left',
              'rir',
            ]) {
              if (s[key] != null &&
                  !intRange(
                    s[key],
                    0,
                    ['grams', 'leftGrams'].contains(key)
                        ? 2000000
                        : key == 'rir'
                        ? 10
                        : 10000,
                  )) {
                throw const FormatException('قيمة مجموعة غير صالحة.');
              }
            }
            if (s['note'] is! String) {
              throw const FormatException('ملاحظة مجموعة غير صالحة.');
            }
            if (s['id'] is! String ||
                !setIds.add(s['id'] as String) ||
                ![
                  'planned',
                  'draft',
                  'completed',
                  'skipped',
                ].contains(s['status']) ||
                !['work', 'warmup'].contains(s['type'])) {
              throw const FormatException('مجموعة غير صالحة.');
            }
            if (s['status'] == 'completed' && !setValid(s, ex)) {
              throw const FormatException('نتيجة مكتملة ناقصة.');
            }
            if (s['completedSides'] != null) {
              if (ex['mode'] != 'separate' ||
                  s['completedSides'] is! List ||
                  (s['completedSides'] as List).any(
                    (side) => !['right', 'left'].contains(side),
                  ) ||
                  (s['completedSides'] as List).toSet().length !=
                      (s['completedSides'] as List).length) {
                throw const FormatException('حالات الجهات غير صالحة.');
              }
              for (final side in s['completedSides'] as List) {
                if (!setValid({...s, 'right': s[side], 'left': s[side]}, ex)) {
                  throw const FormatException('جهة مؤكدة ناقصة.');
                }
              }
              if ((s['completedSides'] as List).isNotEmpty &&
                  !['draft', 'completed'].contains(s['status'])) {
                throw const FormatException(
                  'حالة المجموعة لا تتفق مع الجهات المؤكدة.',
                );
              }
              if (s['status'] == 'completed' &&
                  (s['completedSides'] as List).length != 2) {
                throw const FormatException('المجموعة الثنائية لم تكتمل.');
              }
            }
          }
        }
      case 'photo':
        validDate(r['date']);
        if (r['pose'] != null && !photoPoseNames.containsKey(r['pose'])) {
          throw const FormatException('زاوية صورة غير صالحة.');
        }
        if (r['note'] is! String) {
          throw const FormatException('ملاحظة صورة غير صالحة.');
        }
        if (!RegExp(r'^photos/[a-zA-Z0-9_-]+\.jpg$')
            .hasMatch(r['file'] as String? ?? '')) {
          throw const FormatException('مسار صورة غير صالح.');
        }
      case 'settings':
        for (final key in [
          'firstLead',
          'secondLead',
          'followMinutes',
          'summaryMinutes',
        ]) {
          if (r[key] != null &&
              !intRange(
                r[key],
                key == 'summaryMinutes' ? 0 : 1,
                key == 'summaryMinutes' ? 1439 : 360,
              )) {
            throw const FormatException('وقت تذكير غير صالح.');
          }
        }
        if (r['pplStart'] != null) validDate(r['pplStart']);
        if (r['rampStart'] != null) validDate(r['rampStart']);
        if ((r['rampCap'] != null && !intRange(r['rampCap'], 1, 3)) ||
            (r['thirdSlots'] != null && r['thirdSlots'] is! List)) {
          throw const FormatException('تدرج غير صالح.');
        }
        if (r['zone'] is! String || r['startDate'] is! String) {
          throw const FormatException('إعدادات غير صالحة.');
        }
        if (r['id'] != 'settings' ||
            !['dark', 'light', 'system'].contains(r['theme'])) {
          throw const FormatException('إعدادات مظهر غير صالحة.');
        }
        validDate(r['startDate']);
        tz.getLocation(r['zone'] as String);
        if (r['scheduledThrough'] != null) validDate(r['scheduledThrough']);
      case 'day':
        if (r['name'] is! String ||
            r['weekday'] is! int ||
            (r['weekday'] as int) < 1 ||
            (r['weekday'] as int) > 7 ||
            maps(r['exercises']).isEmpty) {
          throw const FormatException('يوم تدريبي غير صالح.');
        }
        if (!intRange(r['version'], 1, 2147483647) ||
            !intRange(r['hour'], 0, 23) ||
            !intRange(r['minute'], 0, 59)) {
          throw const FormatException('إصدار أو وقت اليوم غير صالح.');
        }
        final exercises = maps(r['exercises']);
        if (exercises.map((e) => e['id']).toSet().length != exercises.length) {
          throw const FormatException('تمرين مكرر في اليوم.');
        }
        for (final ex in exercises) {
          validExercise(ex);
        }
      case 'measurement':
        validDate(r['date']);
        if (r['date'] is! String ||
            r['value'] is! num ||
            (r['value'] as num) <= 0) {
          throw const FormatException('قياس غير صالح.');
        }
        if (!(r['value'] as num).isFinite ||
            (r['value'] as num) > 1000 ||
            ![
              'weight',
              'chest',
              'arm',
              'forearm',
              'waist',
              'thigh',
              'calf',
            ].contains(r['type']) ||
            r['unit'] != (r['type'] == 'weight' ? 'kg' : 'cm') ||
            r['note'] is! String) {
          throw const FormatException('وحدة أو نوع قياس غير صالح.');
        }
    }
  }
  final live = {
    for (final r in rows.where((r) => r['_deleted'] != true))
      r['id'] as String: r,
  };
  validateNutritionGraph(rows);
  if (ongoing > 1 ||
      live['profile']?['_kind'] != 'profile' ||
      live['settings']?['_kind'] != 'settings') {
    throw const FormatException('ملف غير كامل أو يحتوي أكثر من حصة جارية.');
  }
  for (final r in rows.where((r) => r['_deleted'] != true)) {
    if (r['_kind'] == 'session' &&
        r['scheduleId'] != null &&
        live[r['scheduleId']]?['_kind'] != 'schedule') {
      throw const FormatException('موعد الحصة مفقود.');
    }
    if (r['_kind'] == 'schedule' && live[r['dayId']]?['_kind'] != 'day') {
      throw const FormatException('مرجع يوم مفقود.');
    }
    if (r['_kind'] == 'day') {
      for (final ex in maps(r['exercises'])) {
        if (live[ex['id']]?['_kind'] != 'exercise') {
          throw const FormatException('مرجع تمرين اليوم مفقود.');
        }
      }
    }
  }
}

class BackupService {
  final Repository repo;
  final Directory root;
  BackupService(this.repo, this.root);
  Future<File> export({String type = 'full', bool photos = true}) async {
    final data = await repo.read();
    final rows = data.rows
        .map(copy)
        .where(
          (r) =>
              r['_kind'] != 'timer' &&
              (type == 'full' && photos || r['_kind'] != 'photo'),
        )
        .toList();
    final folder = await Directory(p.join(root.path, 'exports'))
        .create(recursive: true);
    final path = p.join(
      folder.path,
      'tamareeni_${DateTime.now().millisecondsSinceEpoch}_${ids.v4()}.${type == 'full' ? 'tamareeni' : type}',
    );
    final rootPath = root.path;
    await Isolate.run(() async {
      if (type != 'full' || !photos) {
        for (final row in rows) {
          rewriteLabels(row, {}, omit: true);
        }
      }
      if (type == 'csv') {
        final out = File(path).openWrite(encoding: utf8);
        out.write('\uFEFF');
        out.writeln(
          [
            'kind',
            'date',
            'session',
            'exercise',
            'device',
            'basis',
            'setType',
            'status',
            'kg',
            'repsOrSeconds',
            'right',
            'left',
            'unit',
            'RIR',
            'note',
            'measurement',
            'measurementValue',
            'rightConfirmed',
            'leftConfirmed',
            'foodName',
            'servings',
            'kcal',
            'protein_g',
            'carbs_g',
            'fat_g',
            'fiber_g',
            'fluidMl',
            'supplementGrams',
            'unknownNutrients',
            'exerciseNameEn',
            'equipmentNamesAr',
            'equipmentNamesEn',
            'equipmentIds',
            'templateId',
            'optional',
            'loadBasis',
            'comparisonScope',
            'leftKgIfDifferent',
          ].map(csvCell).join(','),
        );
        for (final s in rows.where(
          (r) => r['_kind'] == 'session' && r['_deleted'] != true,
        )) {
          for (final e in maps(s['exercises'])) {
            for (final set in maps(e['sets'])) {
              out.writeln(
                [
                  'set',
                  s['localDate'],
                  s['id'],
                  e['name'],
                  e['equipmentId'],
                  e['load'],
                  set['type'],
                  set['status'],
                  set['grams'] == null ? null : (set['grams'] as num) / 1000,
                  set['value'],
                  set['right'],
                  set['left'],
                  e['unit'],
                  set['rir'],
                  set['note'],
                  null,
                  null,
                  e['mode'] == 'separate'
                      ? confirmedSides(set).contains('right')
                      : null,
                  e['mode'] == 'separate'
                      ? confirmedSides(set).contains('left')
                      : null,
                  ...List<Object?>.filled(10, null),
                  e['exerciseNameEn'] ?? e['english'],
                  e['tool'],
                  e['toolEnglish'],
                  (e['equipmentIds'] as List? ?? []).join('|'),
                  s['templateId'],
                  e['optional'] == true,
                  e['loadBasis'] ?? e['load'],
                  scope(e),
                  set['leftGrams'] == null
                      ? null
                      : (set['leftGrams'] as num) / 1000,
                ].map(csvCell).join(','),
              );
            }
          }
        }
        for (final r in rows.where(
          (r) => r['_kind'] == 'measurement' && r['_deleted'] != true,
        )) {
          out.writeln(
            [
              'measurement',
              r['date'],
              null,
              null,
              null,
              null,
              null,
              null,
              null,
              null,
              null,
              null,
              r['unit'],
              null,
              r['note'],
              r['type'],
              r['value'],
              null,
              null,
              ...List<Object?>.filled(10, null),
              ...List<Object?>.filled(9, null),
            ].map(csvCell).join(','),
          );
        }
        for (final row in rows.where(
          (r) =>
              r['_deleted'] != true &&
              [
                'nutrition_intake',
                'nutrition_fluid',
                'nutrition_supplement',
              ].contains(r['_kind']),
        )) {
          final cells = List<Object?>.filled(38, null);
          cells[0] = row['_kind'];
          cells[1] = row['localDate'];
          cells[2] = row['id'];
          cells[14] = row['note'];
          if (row['_kind'] == 'nutrition_intake') {
            final snapshot = Map<String, dynamic>.from(row['snapshot'] as Map);
            final n = Nutrients.fromSnapshot(snapshot);
            cells[19] = snapshot['name'];
            cells[20] = row['servings'];
            for (var i = 0; i < nutrientKeys.length; i++) {
              cells[21 + i] = n.unknown.contains(nutrientKeys[i])
                  ? null
                  : n[nutrientKeys[i]].format(6);
            }
            cells[28] = n.unknown.join('|');
          } else if (row['_kind'] == 'nutrition_fluid') {
            cells[19] = row['drink'];
            cells[26] = Q.parse(row['ml']).format(6);
          } else {
            cells[19] = row['type'];
            cells[27] = row['grams'];
          }
          out.writeln(cells.map(csvCell).join(','));
        }
        await out.flush();
        await out.close();
        return;
      }
      final bytes = utf8.encode(
        jsonEncode({
          'format': 'tamareeni',
          'version': 2,
          'schema': 3,
          'includesPhotos': type == 'full' && photos,
          'records': rows,
        }),
      );
      if (type == 'json') {
        await File(path).writeAsBytes(bytes, flush: true);
        return;
      }
      final checks = <String, String>{
        'data.json': sha256.convert(bytes).toString(),
      };
      final zip = ZipFileEncoder()..create(path);
      try {
        zip.addArchiveFile(ArchiveFile('data.json', bytes.length, bytes));
        for (final r in rows.where(
          (r) => r['_kind'] == 'photo' && r['_deleted'] != true,
        )) {
          final name = r['file'] as String;
          final file = File(p.join(rootPath, name));
          if (!await file.exists()) {
            throw const FileSystemException(
              'صورة أصلية مفقودة؛ تعذر إنشاء نسخة كاملة.',
            );
          }
          checks[name] = (await sha256.bind(file.openRead()).first).toString();
          await zip.addFile(file, name);
        }
        if (photos) {
          for (final name in labelPaths(
            rows.where((r) => r['_deleted'] != true).toList(),
          )) {
            final file = File(p.join(rootPath, name));
            if (!await file.exists()) {
              throw const FileSystemException(
                'صورة ملصق مفقودة؛ تعذر إنشاء نسخة كاملة.',
              );
            }
            checks[name] = (await sha256.bind(file.openRead()).first)
                .toString();
            await zip.addFile(file, name);
          }
        }
        final manifest = utf8.encode(
          jsonEncode({
            'format': 'tamareeni',
            'version': 2,
            'schema': 3,
            'photos': photos,
            'checksums': checks,
          }),
        );
        zip.addArchiveFile(
          ArchiveFile('manifest.json', manifest.length, manifest),
        );
      } finally {
        await zip.close();
      }
    });
    final result = File(path);
    if (repo.archive != null) {
      await repo.archive!.captureFile(
        p.relative(path, from: root.path).replaceAll('\\', '/'),
      );
    }
    return result;
  }

  Future<BackupPreview> inspect(File file) async {
    if (await file.length() > maxBackupBytes) {
      throw const FormatException('الحد الأقصى للنسخة 256 ميجابايت.');
    }
    final stage = await Directory(p.join(root.path, 'restore_${ids.v4()}'))
        .create();
    try {
      final result = await Isolate.run(() async {
        tzdata.initializeTimeZones();
        final header = await file.open();
        final first = await header.read(2);
        await header.close();
        final zip = first.length == 2 && first[0] == 80 && first[1] == 75;
        Json doc;
        if (!zip) {
          if (await file.length() > maxJsonBytes) {
            throw const FormatException('ملف JSON أكبر من 64 ميجابايت.');
          }
          doc = jsonDecode(await file.readAsString()) as Json;
        } else {
          final input = InputFileStream(file.path);
          try {
            final archive = ZipDecoder().decodeStream(input, verify: true);
            if (archive.length > 1002) {
              throw const FormatException('عدد ملفات النسخة كبير.');
            }
            var total = 0;
            final names = <String>{};
            for (final item in archive) {
              final name = item.name;
              if (!names.add(name) ||
                  item.isSymbolicLink ||
                  !item.isFile ||
                  !(name == 'manifest.json' ||
                      name == 'data.json' ||
                      RegExp(r'^(photos|labels)/[a-zA-Z0-9_-]+\.jpg$')
                          .hasMatch(name))) {
                throw const FormatException(
                  'ملف أو مسار غير مسموح داخل النسخة.',
                );
              }
              total += item.size;
              if (total > maxBackupBytes ||
                  item.size >
                      (name.endsWith('.json')
                          ? maxJsonBytes
                          : 32 * 1024 * 1024) ||
                  (name.endsWith('.json') && item.size > maxJsonBytes)) {
                throw const FormatException(
                  'حجم الملفات بعد الفك أكبر من الحد.',
                );
              }
              final target = File(p.join(stage.path, name));
              await target.parent.create(recursive: true);
              final output = OutputFileStream(target.path);
              try {
                item.writeContent(output);
              } finally {
                await output.close();
              }
            }
            final manifest = jsonDecode(
              await File(p.join(stage.path, 'manifest.json')).readAsString(),
            ) as Json;
            if (manifest['format'] != 'tamareeni' ||
                !((manifest['version'] == 1 && manifest['schema'] == 2) ||
                    (manifest['version'] == 2 && manifest['schema'] == 3))) {
              throw const FormatException('تنسيق أو إصدار غير مدعوم.');
            }
            final checks = Map<String, dynamic>.from(
              manifest['checksums'] as Map,
            );
            if (checks.keys.toSet().difference(names).isNotEmpty ||
                names.difference({
                  ...checks.keys,
                  'manifest.json',
                }).isNotEmpty) {
              throw const FormatException('ملفات مفقودة أو إضافية.');
            }
            for (final entry in checks.entries) {
              final actual =
                  (await sha256
                          .bind(File(p.join(stage.path, entry.key)).openRead())
                          .first)
                      .toString();
              if (actual != entry.value) {
                throw const FormatException('فشل التحقق من سلامة النسخة.');
              }
            }
            doc = jsonDecode(
              await File(p.join(stage.path, 'data.json')).readAsString(),
            ) as Json;
          } finally {
            await input.close();
          }
        }
        if (doc['format'] != 'tamareeni' ||
            !((doc['version'] == 1 && doc['schema'] == 2) ||
                (doc['version'] == 2 && doc['schema'] == 3))) {
          throw const FormatException('تنسيق أو إصدار غير مدعوم.');
        }
        final rows = maps(doc['records']);
        validateRows(rows, full: zip);
        for (final name in labelPaths(
          rows.where((r) => r['_deleted'] != true).toList(),
        )) {
          if (!zip || !await File(p.join(stage.path, name)).exists()) {
            throw const FormatException('صورة ملصق غير مضمنة في النسخة.');
          }
        }
        for (final r in rows.where(
          (r) => r['_kind'] == 'photo' && r['_deleted'] != true,
        )) {
          if (!zip ||
              !await File(p.join(stage.path, r['file'] as String)).exists()) {
            throw const FormatException('ملف الصورة غير مضمن فعليًا.');
          }
          final actual =
              (await sha256
                      .bind(
                        File(p.join(stage.path, r['file'] as String))
                            .openRead(),
                      )
                      .first)
                  .toString();
          if (r['sha256'] != null && r['sha256'] != actual) {
            throw const FormatException('بصمة سجل الصورة لا تطابق محتواه.');
          }
          r['sha256'] = actual;
        }
        return {'rows': rows, 'full': zip};
      });
      return BackupPreview(stage, maps(result['rows']), result['full'] as bool);
    } catch (_) {
      await stage.delete(recursive: true);
      rethrow;
    }
  }

  Future<void> restore(
    BackupPreview preview, {
    bool merge = false,
    String conflict = 'reject',
  }) async {
    final current = await repo.read();
    final old = current.rows.where((r) => r['_kind'] != 'timer').toList();
    final incoming = preview.rows;
    final oldLabels = <String, String>{}, newLabels = <String, String>{};
    for (final group in [
      MapEntry(root, old),
      MapEntry(preview.stage, incoming),
    ]) {
      final labelIdentity = identical(group.value, old) ? oldLabels : newLabels;
      for (final name in labelPaths(
        group.value.where((r) => r['_deleted'] != true).toList(),
      )) {
        final file = File(p.join(group.key.path, name));
        if (await file.exists()) {
          labelIdentity[name] =
              'labels/${(await sha256.bind(file.openRead()).first)}.jpg';
        }
      }
    }
    String canonical(Json row, Map<String, String> labelIdentity) {
      final clean = copy(row)..remove('_updated');
      rewriteLabels(clean, labelIdentity);
      if (clean['_kind'] == 'photo' && clean['sha256'] != null) {
        clean.remove('file');
      }
      final ordered = {
        for (final key in clean.keys.toList()..sort()) key: clean[key],
      };
      return jsonEncode(ordered);
    }

    final combined = <String, Json>{
      for (final r in merge ? old : <Json>[]) r['id'] as String: r,
    };
    for (final r in incoming) {
      final id = r['id'] as String;
      final existing = combined[id];
      if (existing != null &&
          canonical(existing, oldLabels) != canonical(r, newLabels)) {
        if (conflict == 'reject') {
          throw const FormatException(
            'توجد بيانات مختلفة بالمعرف نفسه؛ اختر الاحتفاظ بالحالي أو بالمستورد.',
          );
        }
        if (conflict == 'current') continue;
        if (conflict == 'newest') {
          // Imported clocks cannot safely resolve a structural plan conflict,
          // erasure, active workout or multi-row nutrition transaction.
          if (existing['_kind'] != r['_kind'] ||
              r['_deleted'] == true ||
              existing['_deleted'] == true ||
              ![
                'measurement',
                'session',
                'daily',
                'photo',
                'equipmentProfile',
                'loadPlan',
              ].contains(r['_kind']) ||
              active(existing) ||
              active(r) ||
              (existing['_updated'] as int) >= (r['_updated'] as int)) {
            continue;
          }
        }
      }
      if (merge &&
          existing != null &&
          canonical(existing, oldLabels) == canonical(r, newLabels)) {
        continue;
      }
      if (merge &&
          current.settings['activeTemplate'] == pplTemplate &&
          r['_kind'] == 'schedule' &&
          r['templateId'] != pplTemplate &&
          r['_deleted'] != true &&
          (r['date'] as String).compareTo(
                current.settings['pplStart'] ?? dateKey(current.now()),
              ) >=
              0 &&
          !incoming.any(
            (item) => item['_kind'] == 'session' && item['scheduleId'] == id,
          )) {
        combined[id] = {...r, 'planArchived': true};
      } else {
        combined[id] = r;
      }
    }
    validateRows(combined.values.toList(), full: preview.full);
    // Copy new files to unique names first. DB commit is the only publication point.
    await export(
      type: 'full',
      photos: true,
    ); // Automatic recoverable pre-restore snapshot.
    final created = <File>[];
    try {
      final labels = <String, String>{};
      for (final name in labelPaths(
        incoming.where((r) => r['_deleted'] != true).toList(),
      )) {
        final source = File(p.join(preview.stage.path, name));
        final hash = (await sha256.bind(source.openRead()).first).toString();
        final relative = 'labels/$hash.jpg';
        final target = File(p.join(root.path, relative));
        await target.parent.create(recursive: true);
        if (!await target.exists()) {
          await source.copy(target.path);
          created.add(target);
        }
        labels[name] = relative;
      }
      for (final row in combined.values.where(
        (r) => incoming.any((i) => identical(i, r)),
      )) {
        rewriteLabels(row, labels);
      }
      for (final r in combined.values.where(
        (r) =>
            r['_kind'] == 'photo' &&
            r['_deleted'] != true &&
            incoming.any((item) => identical(item, r)),
      )) {
        final source = File(p.join(preview.stage.path, r['file'] as String));
        if (!await source.exists()) continue;
        final hash = (await sha256.bind(source.openRead()).first).toString();
        final name = 'photos/${r['id']}_${hash.substring(0, 16)}.jpg';
        final target = File(p.join(root.path, name));
        await target.parent.create(recursive: true);
        if (!await target.exists()) {
          await source.copy(target.path);
          created.add(target);
        }
        r['file'] = name;
        r['sha256'] = hash;
      }
      await repo.db.transaction(() async {
        // Refuse a stale preview if an alarm or an edit wrote during file staging.
        final live = (await repo.read()).rows.where(
          (r) => r['_kind'] != 'timer',
        );
        final baseline = {for (final r in old) r['id']: r};
        if (live.length != baseline.length ||
            live.any((r) => jsonEncode(baseline[r['id']]) != jsonEncode(r))) {
          throw StateError(
            'تغيرت البيانات أثناء المعاينة. أعد فتح النسخة للمحافظة على آخر تعديل.',
          );
        }
        if (!merge) await repo.db.delete(repo.db.records).go();
        for (final r in combined.values) {
          if (merge && identical(baseline[r['id']], r)) continue;
          await repo.put(
            r['_kind'] as String,
            r,
            deleted: r['_deleted'] == true,
            updated: r['_updated'] as int,
          );
        }
        await repo.seed();
      });
    } catch (_) {
      for (final file in created) {
        if (await file.exists()) await file.delete();
      }
      rethrow;
    }
    await preview.stage.delete(recursive: true);
    await repo.seed();
  }

  Future<void> addEquipmentPhoto(
    File source,
    String equipmentId, {
    String? exerciseId,
  }) async {
    final data = await repo.read();
    if (data.find(equipmentId)?['_kind'] != 'equipment') {
      throw const FormatException('جهاز غير معروف.');
    }
    if (await source.length() > 25 * 1024 * 1024) {
      throw const FormatException('اختر صورة أصغر من 25 ميجابايت.');
    }
    final relative = 'labels/equipment_${ids.v4()}.jpg';
    final target = File(p.join(root.path, relative));
    await target.parent.create(recursive: true);
    final sourcePath = source.path, targetPath = target.path;
    try {
      await Isolate.run(() async {
        final decoded = img.decodeImage(await File(sourcePath).readAsBytes());
        if (decoded == null || decoded.width * decoded.height > 48000000) {
          throw const FormatException('تعذر قراءة الصورة أو دقتها كبيرة جدًا.');
        }
        final oriented = img.bakeOrientation(decoded);
        final resized = oriented.width > 1600 || oriented.height > 1600
            ? img.copyResize(
                oriented,
                width: oriented.width >= oriented.height ? 1600 : null,
                height: oriented.height > oriented.width ? 1600 : null,
              )
            : oriented;
        final clean = img.Image.fromBytes(
          width: resized.width,
          height: resized.height,
          bytes: resized.getBytes().buffer,
          numChannels: resized.numChannels,
        );
        await File(targetPath)
            .writeAsBytes(img.encodeJpg(clean, quality: 85), flush: true);
      });
      final latest = (await repo.read()).equipmentSettings(
        equipmentId,
        exerciseId: exerciseId,
      );
      if (exerciseId != null) {
        latest['model'] = '';
        latest['deviceLabel'] = '';
        latest.remove('deviceKey');
      }
      await repo.put('equipmentProfile', {
        ...latest,
        'images': [relative],
      });
    } catch (_) {
      if (await target.exists()) await target.delete();
      rethrow;
    }
  }

  Future<void> addPhoto(
    File source,
    String date,
    String note, {
    String? pose,
  }) async {
    validDate(date);
    if (pose != null && !photoPoseNames.containsKey(pose)) {
      throw const FormatException('اختر زاوية صورة معروفة.');
    }
    if (await source.length() > 25 * 1024 * 1024) {
      throw const FormatException('اختر صورة أصغر من 25 ميجابايت.');
    }
    final id = ids.v4();
    final name = 'photos/$id.jpg';
    final folder = await Directory(p.join(root.path, 'photos'))
        .create(recursive: true);
    final out = p.join(root.path, name);
    final thumb = p.join(folder.path, '${id}_thumb.jpg');
    await Isolate.run(() async {
      final image = img.decodeImage(await source.readAsBytes());
      if (image == null) throw const FormatException('تعذر قراءة الصورة.');
      final upright = img.bakeOrientation(image);
      final resized = upright.width > 1800 || upright.height > 2400
          ? img.copyResize(
              upright,
              width: upright.width > 1800 ? 1800 : null,
              height: upright.width <= 1800 ? 2400 : null,
            )
          : upright;
      // Re-encode pixels into a clean image to omit EXIF and GPS metadata.
      final clean = img.Image.fromBytes(
        width: resized.width,
        height: resized.height,
        bytes: resized.getBytes().buffer,
        numChannels: resized.numChannels,
      );
      await File(out)
          .writeAsBytes(img.encodeJpg(clean, quality: 88), flush: true);
      await File(thumb).writeAsBytes(
        img.encodeJpg(img.copyResize(clean, width: 240), quality: 75),
        flush: true,
      );
    });
    final hash = (await sha256.bind(File(out).openRead()).first).toString();
    await repo.put('photo', {
      'id': id,
      'file': name,
      'sha256': hash,
      'date': date,
      'note': note,
      'pose': ?pose,
    });
  }

  Future<void> removePhoto(Json photo) async {
    final relative = photo['file'] as String;
    if (!RegExp(r'^photos/[a-zA-Z0-9_-]+\.jpg$').hasMatch(relative)) {
      throw const FormatException('مسار صورة غير صالح.');
    }
    await repo.remove(photo['id'] as String);
    // A merged backup can have several records referencing identical bytes.
    if ((await repo.read()).of('photo').any((p) => p['file'] == relative)) {
      return;
    }
    for (final name in [
      relative,
      relative.replaceFirst('.jpg', '_thumb.jpg'),
    ]) {
      final file = File(p.join(root.path, name));
      if (await file.exists()) await file.delete();
    }
  }
}
