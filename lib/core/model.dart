import 'dart:convert';

typedef Json = Map<String, dynamic>;
Json copy(Json value) => jsonDecode(jsonEncode(value)) as Json;
List<Json> maps(dynamic value) => (value as List? ?? [])
    .map((e) => Map<String, dynamic>.from(e as Map))
    .toList();
String dateKey(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
const trainingWeek = [7, 1, 2, 3, 4, 5, 6];
const recoveryWeekday = DateTime.saturday;
int weekOffset(int weekday) => (weekday - DateTime.sunday) % 7;
const pplTemplate = 'ppl_sun_v3';
DateTime weekStart(DateTime date) {
  return DateTime(date.year, date.month, date.day - weekOffset(date.weekday));
}

double? number(String input) {
  var s = input.trim();
  for (var i = 0; i < 10; i++) {
    s = s.replaceAll('٠١٢٣٤٥٦٧٨٩'[i], '$i').replaceAll('۰۱۲۳۴۵۶۷۸۹'[i], '$i');
  }
  s = s.replaceAll('٫', '.').replaceAll(',', '.');
  final n = double.tryParse(s);
  return n != null && n.isFinite && n >= 0 ? n : null;
}

int? grams(String s) {
  final n = number(s);
  return n == null ? null : (n * 1000).round();
}

String kg(dynamic g) => g == null
    ? '—'
    : ((g as num) / 1000)
          .toStringAsFixed(3)
          .replaceFirst(RegExp(r'\.?0+$'), '');
bool active(Json s) => ['running', 'paused'].contains(s['status']);
List<String> confirmedSides(Json set) => List<String>.from(
  set['completedSides'] as List? ??
      (set['status'] == 'completed' ? ['right', 'left'] : []),
);
bool hasConfirmed(Json set) =>
    set['status'] == 'completed' || confirmedSides(set).isNotEmpty;
bool isWork(Json set) =>
    set['type'] == 'work' &&
    (set['status'] == 'completed' ||
        (set['status'] == 'draft' && confirmedSides(set).isNotEmpty));
Json confirmedSet(Json set) => {
  ...set,
  if (set['completedSides'] != null) ...{
    for (final side in ['right', 'left'])
      side: confirmedSides(set).contains(side) ? set[side] : null,
  },
};
bool hasLoad(Json ex) => !['body', 'assistance'].contains(ex['load']);
String scope(Json ex) =>
    '${ex['id']}|${ex['equipmentId'] ?? ''}|${ex['load']}|${ex['mode']}|${ex['unit']}'
    '${(ex['equipmentInstance'] as String? ?? '').isEmpty ? '' : '|${ex['equipmentInstance']}'}';
List<Json> setsOf(Json session) =>
    maps(session['exercises']).expand((e) => maps(e['sets'])).toList();
List<Json> requiredWorkSets(Json session) =>
    maps(session['exercises']).where((e) => e['optional'] != true).expand((e) {
      final work = maps(e['sets']).where((s) => s['type'] == 'work');
      return [pplTemplate, 'machines_dumbbells_v2'].contains(e['templateId'])
          ? work.take(e['targetSets'] as int)
          : work;
    }).toList();
int requiredTotal(Json session) =>
    maps(session['exercises'])
        .where((e) => e['optional'] != true)
        .fold(
          0,
          (sum, e) =>
              sum +
              ([pplTemplate, 'machines_dumbbells_v2'].contains(e['templateId'])
                  ? e['targetSets'] as int
                  : maps(e['sets']).where((s) => s['type'] == 'work').length),
        );
int requiredCompleted(Json session) =>
    requiredWorkSets(session).where((s) => s['status'] == 'completed').length;
bool setValid(Json set, Json ex) {
  if (ex['load'] != 'body' &&
      (set['grams'] == null || (set['grams'] as num) < 0)) {
    return false;
  }
  final fields = ex['mode'] == 'separate' ? ['right', 'left'] : ['value'];
  if (fields.any(
    (k) =>
        set[k] == null ||
        (set[k] as num) <= 0 ||
        (set[k] as num) > 10000 ||
        (set[k] as num) % 1 != 0,
  )) {
    return false;
  }
  if ((set['grams'] as num? ?? 0) > 2000000) return false;
  final left = set['leftGrams'];
  if (left != null &&
      (ex['mode'] != 'separate' ||
          !hasLoad(ex) ||
          left is! int ||
          left < 0 ||
          left > 2000000)) {
    return false;
  }
  final rir = set['rir'];
  return rir == null || (rir is num && rir >= 0 && rir <= 10 && rir % 1 == 0);
}

int? topWeight(Json row) {
  final shared = row['grams'] as int?;
  if (shared == null || row['leftGrams'] == null) return shared;
  final left = row['leftGrams'] as int;
  if (row['left'] == null) return shared;
  return row['right'] == null || left > shared ? left : shared;
}

double? volume(Json set, Json ex) {
  if (!isWork(set) ||
      !hasLoad(ex) ||
      ex['unit'] == 'seconds' ||
      set['grams'] == null) {
    return null;
  }
  final weight = (set['grams'] as num) / 1000;
  // Keep the recorded convention for snapshots made by the previous plan.
  if (ex['volumePolicy'] == 'recorded') {
    return ex['mode'] == 'separate'
        ? null
        : weight * (set['value'] as num? ?? 0);
  }
  final actual = confirmedSet(set);
  if (ex['mode'] == 'separate') {
    final left = (set['leftGrams'] as int? ?? set['grams'] as int) / 1000;
    return weight * (actual['right'] as num? ?? 0) +
        left * (actual['left'] as num? ?? 0);
  }
  if (ex['pairedCable'] == true) {
    return weight * 2 * (set['value'] as num? ?? 0);
  }
  final repetitions =
      (set['value'] as num? ?? 0) * (ex['load'] == 'perHand' ? 2 : 1);
  return weight * repetitions;
}

int elapsedSeconds(Json s, DateTime now, {Json? clock}) {
  var ms = s['elapsedMs'] as int? ?? 0;
  if (s['status'] == 'running' && s['resumedAt'] != null) {
    final sameBoot =
        clock != null &&
        s['resumedMono'] != null &&
        s['bootMs'] == clock['bootMs'];
    ms += sameBoot
        ? (clock['monoMs'] as int) - (s['resumedMono'] as int)
        : now.millisecondsSinceEpoch - (s['resumedAt'] as int);
  }
  return (ms ~/ 1000).clamp(0, 9999999);
}

int restRemaining(
  Json timer, {
  required int wallMs,
  required int monotonicMs,
  required int bootMs,
}) {
  final sameBoot =
      ((timer['bootMs'] as int? ?? -10000000) - bootMs).abs() < 5000;
  final end = sameBoot ? timer['monoEnd'] as int? : timer['wallEnd'] as int?;
  final now = sameBoot ? monotonicMs : wallMs;
  return end == null ? 0 : ((end - now) / 1000).ceil().clamp(0, 3600);
}

double? average(Iterable<num> values) => values.isEmpty
    ? null
    : values.fold<num>(0, (a, b) => a + b) / values.length;
int? suggestedSets(String id, int week) {
  // Volume is reviewed by the user; week three never adds sets automatically.
  return null;
}

List<String> achievements(List<Json> sessions, List<Json> schedules) {
  final complete = sessions.where((s) => s['status'] == 'completed').toList();
  final result = <String>[];
  if (complete.isNotEmpty) result.add('أول حصة مكتملة');
  for (final n in [10, 25, 50, 100]) {
    if (complete.length >= n) result.add('$n حصة مكتملة');
  }
  final weeks = <String, List<Json>>{};
  for (final p in schedules) {
    (weeks[dateKey(weekStart(DateTime.parse(p['originalDate'] as String)))] ??=
            [])
        .add(p);
  }
  for (final plans in weeks.values) {
    if (plans.length >= 4 &&
        plans.every((p) => complete.any((s) => s['scheduleId'] == p['id']))) {
      result.add('أول أسبوع مكتمل');
      result.add(
        plans.length == 4
            ? 'أربع حصص مخططة في أسبوع'
            : '${plans.length} حصص مخططة في أسبوع',
      );
      break;
    }
  }
  final baselines = <String, List<Json>>{};
  var improved = false;
  for (final session in sessions.where(
    (s) => !active(s) && s['status'] != 'cancelled',
  )) {
    for (final ex in maps(session['exercises'])) {
      final key = scope(ex);
      final previous = baselines[key] ?? [];
      for (final set in maps(
        ex['sets'],
      ).where((s) => isWork(s) && s['status'] == 'completed')) {
        if (set['pain'] == true || ex['load'] == 'assistance') continue;
        final fields = ex['mode'] == 'separate' ? ['right', 'left'] : ['value'];
        if (previous.any(
          (old) =>
              fields.every(
                (field) =>
                    (set[field] as num? ?? 0) >= (old[field] as num? ?? 0),
              ) &&
              (set['grams'] ?? 0) == (old['grams'] ?? 0) &&
              (set['leftGrams'] ?? set['grams']) ==
                  (old['leftGrams'] ?? old['grams']) &&
              fields.any(
                (field) =>
                    (set[field] as num? ?? 0) > (old[field] as num? ?? 0),
              ),
        )) {
          improved = true;
        }
      }
      baselines[key] = [
        ...previous,
        ...maps(ex['sets'])
            .where((s) => isWork(s) && s['status'] == 'completed'),
      ];
    }
  }
  if (improved) result.add('تحسن قابل للمقارنة');
  return result;
}
