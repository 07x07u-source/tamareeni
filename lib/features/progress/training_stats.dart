import '../../core/model.dart';
import '../../data/repository.dart';
import '../../data/seed.dart';
import '../../data/ppl_plan.dart';

String fromPeriod(DateTime now, int period) {
  if (period == 0) return '';
  final end = DateTime.utc(now.year, now.month, now.day);
  if (period == 180 || period == 365) {
    final month = now.month - (period == 180 ? 6 : 12);
    final last = DateTime.utc(now.year, month + 1, 0).day;
    return dateKey(DateTime.utc(now.year, month, now.day.clamp(1, last) + 1));
  }
  return dateKey(end.subtract(Duration(days: period - 1)));
}

class TrainingStats {
  int complete = 0,
      sets = 0,
      reps = 0,
      seconds = 0,
      movements = 0,
      planned = 0,
      attended = 0;
  double tonnage = 0;
  final durations = <int>[];
  final direct = {for (final id in muscles.keys) id: 0},
      indirect = {for (final id in muscles.keys) id: 0};
  final best = <String, Json>{};
  final records = <Json>[];
  final log = <Json>[];
  final last = <String, String>{};
  String get adherence =>
      planned == 0 ? '—' : '${(attended * 100 / planned).round()}%';
  String get duration =>
      durations.isEmpty ? '—' : '${(average(durations)! / 60000).round()} د';
  TrainingStats(
    AppData data,
    String start,
    String end, {
    bool includeCurrent = false,
  }) {
    bool inPeriod(String date) =>
        date.compareTo(start) >= 0 && date.compareTo(end) <= 0;
    final commitments = data
        .of('schedule')
        .where((s) => inPeriod(s['originalDate']))
        .map((p) => p['id'])
        .toSet();
    planned = commitments.length;
    final attendance = <String>{};
    final previous = <String, int>{};
    final history = data.sessions
      ..sort((a, b) {
        final byDate = (a['localDate'] as String).compareTo(b['localDate']);
        return byDate == 0
            ? (a['startedAt'] as int).compareTo(b['startedAt'])
            : byDate;
      });
    for (final s in history) {
      final date = s['localDate'] as String;
      final included = inPeriod(date);
      if (included) log.add(s);
      if (s['status'] == 'cancelled' || (!includeCurrent && active(s))) {
        continue;
      }
      if (s['status'] == 'completed' && commitments.contains(s['scheduleId'])) {
        attendance.add(s['scheduleId']);
      }
      if (date.compareTo(end) > 0) continue;
      if (included) {
        if (s['status'] == 'completed') {
          complete++;
          if ((s['manual'] != true || s['durationKnown'] == true) &&
              s['elapsedMs'] is int) {
            durations.add(s['elapsedMs']);
          }
        }
      }
      for (final ex in maps(s['exercises'])) {
        final rows = maps(ex['sets']).where(isWork).map(confirmedSet).toList();
        if (rows.isEmpty) continue;
        final id = scope(ex);
        for (final k in ['primary', 'secondary']) {
          final group = k == 'primary' ? direct : indirect;
          for (final m in ex[k] as List? ?? []) {
            last[m] = date;
            if (included) group[m] = (group[m] ?? 0) + rows.length;
          }
        }
        if (included) {
          movements++;
          sets += rows.length;
        }
        int? highest;
        for (final row in rows) {
          final count =
              (ex['mode'] == 'separate'
                      ? (row['right'] ?? 0) + (row['left'] ?? 0)
                      : row['value'] ?? 0)
                  as int;
          if (included) {
            if (ex['unit'] == 'seconds') {
              seconds += count;
            } else {
              reps += count;
            }
            tonnage += volume(row, ex) ?? 0;
            final weight = topWeight(row);
            if (hasLoad(ex) &&
                weight != null &&
                (best[id]?['grams'] ?? -1) < weight) {
              best[id] = {
                'name': ex['name'],
                'id': ex['id'],
                'grams': weight,
                'exercise': ex,
                'date': date,
              };
            }
          }
          if (row['status'] != 'completed' ||
              strained(row) ||
              ex['load'] == 'assistance') {
            continue;
          }
          final score = hasLoad(ex)
              ? topWeight(row)
              : ex['mode'] == 'separate'
              ? (row['left'] < row['right'] ? row['left'] : row['right']) as int
              : count;
          if (score != null && (highest == null || score > highest)) {
            highest = score;
          }
        }
        if (highest != null && highest > (previous[id] ?? -1)) {
          if (previous.containsKey(id) && included && !active(s)) {
            records.add({
              'id': ex['id'],
              'sessionId': s['id'],
              'name': ex['name'],
              'date': date,
              'value': hasLoad(ex)
                  ? '${kg(highest)} كجم'
                  : '$highest ${ex['unit'] == 'seconds' ? 'ث' : 'عدة'}',
            });
          }
          previous[id] = highest;
        }
      }
    }
    attended = attendance.length;
  }
}
