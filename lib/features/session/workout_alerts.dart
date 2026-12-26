import 'package:timezone/timezone.dart' as tz;

import '../../core/model.dart';
import '../../data/repository.dart';
import '../nutrition/nutrition_schedule.dart';

List<Json> workoutAlerts(AppData data, DateTime instant) {
  final pref = data.settings;
  if (pref['reminders'] != true || pref['activeTemplate'] != pplTemplate) {
    return [];
  }
  final zone = pref['zone'] as String;
  final now = tz.TZDateTime.from(instant, tz.getLocation(zone));
  final slots = <String, Json>{};
  final history = data.sessions;
  void add(String key, DateTime at, String title, String body, String route) {
    if (!at.isAfter(now) || at.isAfter(now.add(const Duration(days: 14)))) {
      return;
    }
    if (at.weekday == recoveryWeekday && key != 'summary') return;
    final id = 'ppl_${key}_${at.millisecondsSinceEpoch}';
    slots[id] = {
      'id': id,
      'at': at.millisecondsSinceEpoch,
      'title': title,
      'body': body,
      'route': route,
      'sound': pref['sound'] != false,
    };
  }

  if (pref['weeklySummary'] != false) {
    final recovery = DateTime.utc(
      now.year,
      now.month,
      now.day + (recoveryWeekday - now.weekday) % 7,
    );
    for (final d in [recovery, recovery.add(const Duration(days: 7))]) {
      final start = dateKey(weekStart(d));
      final count = history
          .where(
            (s) =>
                s['status'] == 'completed' &&
                (s['localDate'] as String).compareTo(start) >= 0 &&
                (s['localDate'] as String).compareTo(dateKey(d)) <= 0,
          )
          .length;
      add(
        'summary',
        wallTime(dateKey(d), clockText(pref['summaryMinutes'] ?? 1080), zone),
        'راحة السبت',
        '$count حصص مكتملة هذا الأسبوع. راجع تقدمك واستشفاءك.',
        '/recovery',
      );
    }
  }
  if (pref['pplAlerts'] == false ||
      (pref['pplAlerts'] == null &&
          data.find('reminder_workout')?['enabled'] == false)) {
    return slots.values.toList();
  }
  final byId = {
    for (final s in history)
      if (s['scheduleId'] != null) s['scheduleId']: s,
  };
  for (final p in data.of('schedule')) {
    if (p['templateId'] != pplTemplate) continue;
    final s = byId[p['id']];
    if (s != null && !active(s)) continue;
    final date = p['date'] as String;
    if (data.find('daily_$date')?['recovery'] == true ||
        DateTime.parse(date).weekday == recoveryWeekday) {
      continue;
    }
    final at = wallTime(
      date,
      clockText((p['hour'] as int) * 60 + (p['minute'] as int)),
      zone,
    );
    if (s == null) {
      final offsets = <int>{
        if (pref['leadHour'] != false) pref['firstLead'] ?? 60,
        if (pref['leadHalf'] != false) pref['secondLead'] ?? 30,
        if (pref['startAlert'] != false) 0,
      };
      for (final minutes in offsets) {
        add(
          'training',
          at.subtract(Duration(minutes: minutes)),
          p['name'],
          minutes == 0 ? 'حان موعد التمرين' : 'باقي $minutes دقيقة على التمرين',
          '/plans',
        );
      }
    }
    if (pref['followWorkout'] == true) {
      add(
        'follow',
        at.add(Duration(minutes: pref['followMinutes'] ?? 90)),
        p['name'],
        'هل أكملت تمرين اليوم؟',
        '/',
      );
    }
  }
  return slots.values.toList()
    ..sort((a, b) => (a['at'] as int).compareTo(b['at']));
}
