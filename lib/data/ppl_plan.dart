import '../core/model.dart';
import 'machine_plan.dart';
import 'ppl_catalog.dart';
import 'seed.dart';

const rampHint =
    'اترك عدتين أو ثلاثًا في الاحتياط (RIR). ابدأ بحمل يمكنك ضبطه وخذ راحة إضافية عند الحاجة.';
List<Json> pplExercises() {
  final old = {for (final e in machineExercises()) e['id']: e};
  final tools = {
    for (final t in [...machineEquipment(), ...pplEquipment]) t['id']: t,
  };
  final slots = {
    for (final day in pplDays)
      for (final slot in maps(day['slots'])) slot['id']: slot,
  };
  return pplMovements.map((row) {
    final id = row['id'];
    final clip = pplClips[id]!;
    final slot = copy(slots[id] ?? {})..remove('slotId');
    final e = <String, dynamic>{
      'mode': 'together',
      'unit': 'reps',
      'targetSets': 2,
      'min': 10,
      'max': 15,
      'rest': 90,
      'restMax': 120,
      'notes': '',
      'equipmentNotes': '',
      'favorite': false,
      'archived': false,
      'safety': safety,
      ...?old[id],
      ...row,
      ...slot,
      'templateId': pplTemplate,
      'optional': false,
      'enabled': true,
      'addition': false,
      'volumePolicy': 'actual',
      'exerciseNameAr': row['name'],
      'exerciseNameEn': row['english'],
      'reviewed': '2026-12-26',
      'source': 'https://www.youtube.com/watch?v=${clip['youtubeVideoId']}',
      'sourceNote': 'الشرح متاح دون اتصال. قد يختلف تصميم الجهاز. راجع تعليمات الضبط في ناديك.',
    };
    final required = [for (final id in e['equipmentIds']) tools[id]!];
    e['equipment'] = required;
    e['tool'] = required.map((t) => t['nameAr']).join(' + ');
    e['toolEnglish'] = required.map((t) => t['nameEn']).join(' + ');
    e['sideMethod'] = e['mode'];
    e['loadBasis'] = e['load'] == 'machine' ? 'stack' : e['load'];
    e['equipmentId'] ??= ['machine', 'added', 'assistance'].contains(e['load'])
        ? '${id}_default'
        : '';
    e['breathing'] = e['unit'] == 'seconds'
        ? 'تنفس بانتظام طوال الثبات. أنهِ الوقت إذا تغيرت الوضعية.'
        : 'ازفر في الجزء المجهد واستنشق مع العودة البطيئة. جرّب المسار أولًا بمقاومة خفيفة.';
    e['loadExample'] = switch (e['load']) {
      'perHand' =>
        e['mode'] == 'separate'
            ? 'سجّل وزن الدامبل الواحد وعدات كل يد.'
            : 'سجّل وزن دامبل واحد وعدات كل يد دون مضاعفة.',
      'body' =>
        e['unit'] == 'seconds'
            ? 'سجّل زمن الثبات بالثواني.'
            : 'سجّل العدات فقط دون وزن الجسم.',
      'assistance' => 'سجّل مقدار المساعدة. كلما زادت المساعدة خف الحمل عليك.',
      'total' => 'سجّل الوزن الكلي للأداة مرة واحدة.',
      'added' => 'سجّل مجموع الوزن المضاف فقط دون وزن الجهاز أو الجسم.',
      _ =>
        e['pairedCable'] == true ? 'أدخل قراءة جهة واحدة عند تساوي الجهتين.' : 'سجّل قراءة الجهاز بالكيلوجرام. اختر معرّفًا مختلفًا عند تغيير الجهاز.',
    };
    return e;
  }).toList();
}

bool strained(Json set) =>
    set['pain'] == true || set['fatigue'] == true || set['poorForm'] == true;
int rampWeek(Json settings, DateTime now) {
  final start = DateTime.tryParse(settings['rampStart'] as String? ?? '');
  if (start == null) return 1;
  return 1 +
      (DateTime.utc(now.year, now.month, now.day)
              .difference(DateTime.utc(start.year, start.month, start.day))
              .inDays
              .clamp(0, 36500) ~/
          7);
}

int trainingSets(
  Json exercise,
  Json settings,
  DateTime now, {
  bool caution = false,
}) {
  final count = exercise['targetSets'] as int;
  if (exercise['templateId'] != pplTemplate || settings['ramp'] != true) {
    return count;
  }
  final week = rampWeek(settings, now);
  final cap = settings['rampCap'] as int? ?? 3;
  final ready = week >= 5
      ? settings['fullReady'] == true
      : week >= 3 &&
            (settings['thirdSlots'] as List? ?? []).contains(
              exercise['slotId'],
            );
  return count.clamp(
    1,
    (caution || week == 1
            ? 1
            : ready
            ? 3
            : 2)
        .clamp(1, cap),
  );
}

Json alternative(Json original, Json candidate) {
  final replacement = copy(candidate);
  for (final key in [
    'targetSets',
    'rest',
    'restMax',
    'optional',
    'enabled',
    if (original['unit'] == candidate['unit']) ...['min', 'max'],
  ]) {
    if (original.containsKey(key)) replacement[key] = original[key];
  }
  replacement['slotId'] = original['slotId'] ?? original['id'];
  replacement['alternatives'] = <String>{
    original['id'],
    ...List<String>.from(original['alternatives'] ?? []),
    ...List<String>.from(candidate['alternatives'] ?? []),
  }.where((v) => v != candidate['id']).toList();
  replacement['plannedGrams'] = null;
  return replacement;
}
