import 'package:timezone/timezone.dart' as tz;

import '../../core/model.dart';
import '../../data/repository.dart';
import 'nutrition_model.dart';
import '../session/workout_alerts.dart';
import 'nutrition_repository.dart';
import 'nutrition_schedule.dart';

// Leave one slot for the running rest timer and one for an explicit test.
// The native bridge checks capacity again against other pending requests.
const iosPlanLimit = 62;

/// Weekly alarms recur in the selected training zone. Nutrition is occurrence-
/// based so logging one meal never disables the same slot on a later day.
Json iosReminderPlan(AppData data, DateTime instant) {
  final settings = nutritionSettings(data);
  final zone = nutritionZone(data);
  final location = tz.getLocation(zone);
  final now = tz.TZDateTime.from(instant, location);
  final weekly = <String, Json>{};
  final pending = <String, Json>{};
  final sound = data.settings['sound'] != false;
  bool quiet(DateTime at) =>
      settings['quietPolicy'] != 'allow' &&
      quietAt(at, zone, settings['quietStart'], settings['quietEnd']);

  if (data.settings['reminders'] == true) {
    final trainingZone = data.settings['zone'] as String;
    final local = tz.TZDateTime.from(now, tz.getLocation(trainingZone));
    for (final reminder
        in data.of('reminder').where((r) => r['enabled'] == true)) {
      if (reminder['type'] == 'workout' &&
          data.settings['activeTemplate'] == pplTemplate) {
        continue;
      }
      final hour = reminder['hour'] as int, minute = reminder['minute'] as int;
      for (final day in (reminder['days'] as List).cast<int>().toSet()) {
        final delta = (day - local.weekday) % 7;
        final date = DateTime.utc(local.year, local.month, local.day + delta);
        final time = clockText(hour * 60 + minute);
        var at = wallTime(dateKey(date), time, trainingZone);
        if (!at.isAfter(now)) {
          at = wallTime(
            dateKey(date.add(const Duration(days: 7))),
            time,
            trainingZone,
          );
        }
        if (quiet(at)) continue;
        final weight = reminder['type'] == 'weight';
        final id = 'week_${reminder['type']}_${day}_${hour}_$minute';
        weekly[id] = {
          'id': id,
          'at': at.millisecondsSinceEpoch,
          'weekday': day,
          'hour': hour,
          'minute': minute,
          'zone': trainingZone,
          'sound': sound,
          'title': reminder['name'],
          'body': weight ? 'سجّل قياسك اليوم.' : 'حان موعد حصتك.',
          'route': weight ? '/progress' : '/plans',
        };
      }
    }
  }
  void add(String id, int at, String title, String body, String route) {
    if (at <= now.millisecondsSinceEpoch ||
        quiet(DateTime.fromMillisecondsSinceEpoch(at, isUtc: true))) {
      return;
    }
    pending[id] = {
      'id': id,
      'at': at,
      'title': title,
      'body': body,
      'route': route,
      'sound': sound,
    };
  }

  for (final event in workoutAlerts(data, instant)) {
    if (!quiet(DateTime.fromMillisecondsSinceEpoch(event['at']))) {
      pending[event['id']] = event;
    }
  }
  final logs = data.of('nutrition_intake');
  // Include yesterday for a follow-up crossing midnight.
  for (var i = -1; i < 9; i++) {
    final date = dateKey(DateTime.utc(now.year, now.month, now.day + i));
    if (settings['mealReminders'] == true) {
      for (final meal in mealsFor(data, date)) {
        final minutes = settings['leadMinutes'] as int? ?? 30;
        final name = meal['snapshot']['name'] as String;
        for (final event in mealNotificationPreview(
          meal,
          logs,
          settings,
          now,
        )) {
          if (event['status'] != 'scheduled') continue;
          final stage = event['stage'];
          if (stage == 'prepare' && minutes == 0) continue;
          final title = switch (stage) {
            'prepare' => 'باقي $minutes دقيقة على $name',
            'follow' => 'هل سجّلت $name؟',
            _ => 'حان موعد $name',
          };
          add(
            'meal_${date}_${meal['slot']}_$stage',
            event['atUtc'],
            title,
            stage == 'prepare'
                ? 'افتح مكونات الوجبة.'
                : 'سجّل الكمية التي تناولتها.',
            '/nutrition/meal/${Uri.encodeComponent(meal['id'])}',
          );
        }
      }
    }
    if (i < 0) continue;
    if (settings['waterReminders'] == true) {
      final target =
          (settings['waterTargetMl'] as int) +
          (settings['useTrainingExtra'] == true &&
                  nutritionTrainingDay(data, date)
              ? settings['trainingExtraMl'] as int
              : 0);
      if (fluidTotal(data, date, drink: 'water') < Q.parse('$target')) {
        for (final time in (settings['waterTimes'] as List).cast<String>()) {
          final at = wallTime(date, time, zone);
          if (quietAt(at, zone, settings['sleep'], settings['wake'])) continue;
          add(
            'water_${date}_${clockMinutes(time)}',
            at.millisecondsSinceEpoch,
            'وقت الماء',
            'سجّل ما شربته.',
            '/nutrition/water?date=$date',
          );
        }
      }
    }
    if (settings['creatineReminder'] == true &&
        nutritionFor(
          data,
          'nutrition_supplement',
          date,
        ).every((r) => r['type'] != 'creatine')) {
      final at = wallTime(date, settings['creatineTime'], zone);
      add(
        'creatine_$date',
        at.millisecondsSinceEpoch,
        'متابعة الكرياتين',
        'راجع سجل اليوم قبل إضافة جرعة.',
        '/nutrition/water?date=$date',
      );
    }
  }
  int byTime(Json a, Json b) {
    final t = (a['at'] as int).compareTo(b['at'] as int);
    return t == 0 ? (a['id'] as String).compareTo(b['id'] as String) : t;
  }

  final repeating = weekly.values.toList()..sort(byTime);
  final timed = pending.values.toList()..sort(byTime);
  // Normal UI produces at most 14 weekly requests. Bound unusual imports.
  final kept = [...repeating.take(14), ...timed].take(iosPlanLimit).toList();
  final last = kept.where((e) => e['weekday'] == null).lastOrNull;
  final end = last == null
      ? null
      : tz.TZDateTime.fromMillisecondsSinceEpoch(location, last['at']);
  return {
    'events': kept,
    'deferred': timed.length + repeating.length - kept.length,
    if (end != null)
      'through': '${dateKey(end)} ${clockText(end.hour * 60 + end.minute)}',
  };
}
