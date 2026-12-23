import 'package:timezone/timezone.dart' as tz;

import '../../core/model.dart';
import 'nutrition_model.dart';

int clockMinutes(String input) {
  var text = input.trim();
  for (var i = 0; i < 10; i++) {
    text = text
        .replaceAll('٠١٢٣٤٥٦٧٨٩'[i], '$i')
        .replaceAll('۰۱۲۳۴۵۶۷۸۹'[i], '$i');
  }
  if (!RegExp(r'^\d{1,2}:\d{2}$').hasMatch(text)) {
    throw const FormatException('اكتب الوقت مثل 08:00.');
  }
  final parts = text.split(':').map(int.parse).toList();
  if (parts[0] > 23 || parts[1] > 59) {
    throw const FormatException('وقت خارج اليوم.');
  }
  return parts[0] * 60 + parts[1];
}

String clockText(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';
tz.TZDateTime wallTime(String date, String time, String zone) {
  final day = DateTime.parse(date),
      minute = clockMinutes(time),
      location = tz.getLocation(zone);
  var wanted = DateTime.utc(
    day.year,
    day.month,
    day.day,
    minute ~/ 60,
    minute % 60,
  );
  bool matches(tz.TZDateTime a, DateTime b) =>
      a.year == b.year &&
      a.month == b.month &&
      a.day == b.day &&
      a.hour == b.hour &&
      a.minute == b.minute;
  tz.TZDateTime construct(DateTime value) => tz.TZDateTime(
    location,
    value.year,
    value.month,
    value.day,
    value.hour,
    value.minute,
  );
  var candidate = construct(wanted);
  // Gaps go to the first valid local minute, rather than shifting by the gap.
  for (var i = 0; !matches(candidate, wanted) && i < 2880; i++) {
    wanted = wanted.add(const Duration(minutes: 1));
    candidate = construct(wanted);
  }
  if (!matches(candidate, wanted)) {
    throw const FormatException('تعذر حل الموعد في هذه المنطقة.');
  }
  final before = tz.TZDateTime.fromMillisecondsSinceEpoch(
    location,
    candidate.millisecondsSinceEpoch - 21600000,
  ).timeZoneOffset;
  final after = tz.TZDateTime.fromMillisecondsSinceEpoch(
    location,
    candidate.millisecondsSinceEpoch + 21600000,
  ).timeZoneOffset;
  final difference = (before - after).inMilliseconds.abs();
  if (difference > 0) {
    final earlier = tz.TZDateTime.fromMillisecondsSinceEpoch(
      location,
      candidate.millisecondsSinceEpoch - difference,
    );
    if (matches(earlier, wanted)) candidate = earlier;
  }
  return candidate;
}

bool quietAt(DateTime instant, String zone, String start, String end) {
  final local = tz.TZDateTime.from(instant, tz.getLocation(zone));
  final minute = local.hour * 60 + local.minute;
  final a = clockMinutes(start), b = clockMinutes(end);
  if (a == b) return false;
  return a < b ? minute >= a && minute < b : minute >= a || minute < b;
}

String mealOccurrenceId(String date, String slot) => 'n_meal_${date}_$slot';

List<Json> mealNotificationPreview(
  Json occurrence,
  List<Json> intakes,
  Json settings,
  DateTime now, {
  bool notifications = true,
  bool channel = true,
  bool exact = false,
}) {
  final status = mealStatus(occurrence, intakes),
      slot = occurrence['slot'] as String;
  final all = Map<String, dynamic>.from(settings['mealFlags'] as Map? ?? {});
  final flags = Map<String, dynamic>.from(
    occurrence['notify'] as Map? ?? all[slot] as Map? ?? {},
  );
  final start = wallTime(
    occurrence['localDate'] as String,
    occurrence['time'] as String,
    occurrence['zone'] as String,
  );
  return [
    for (final stage in ['prepare', 'start', 'follow'])
      () {
        final offset = stage == 'prepare'
            ? -(settings['leadMinutes'] as int? ?? 30)
            : stage == 'follow'
            ? 30
            : 0;
        final at = start.toUtc().add(Duration(minutes: offset));
        String? reason;
        if (settings['mealReminders'] != true || flags[stage] != true) {
          reason = 'التذكير معطّل';
        } else if (status == 'full' || occurrence['skipped'] == true) {
          reason = 'الوجبة مكتملة أو متجاوزة';
        } else if (stage == 'follow' &&
            consumedServings(occurrence['id'] as String, intakes) > Q.zero) {
          reason = 'يوجد تسجيل؛ المتابعة العامة متوقفة';
        } else if (stage == 'prepare' && occurrence['prepared'] == true) {
          reason = 'جرى تحضير الوجبة';
        } else if (!at.isAfter(now.toUtc())) {
          reason = 'الموعد مضى؛ لا تنبيه بأثر رجعي';
        } else if (!notifications) {
          reason = 'إذن الإشعارات غير متاح';
        } else if (!channel) {
          reason = 'قناة الوجبات معطّلة في النظام';
        } else if (settings['quietPolicy'] != 'allow' &&
            quietAt(
              at,
              occurrence['zone'] as String,
              settings['quietStart'] as String,
              settings['quietEnd'] as String,
            )) {
          reason = 'مكتوم في فترة الهدوء';
        }
        return {
          'id':
              'n_evt_${occurrence['id']}_${stage}_v${occurrence['revision']}_l${occurrence['logRevision'] ?? 0}',
          'occurrenceId': occurrence['id'],
          'localDate': occurrence['localDate'],
          'zone': occurrence['zone'],
          'stage': stage,
          'atUtc': at.millisecondsSinceEpoch,
          'revision': occurrence['revision'],
          'logRevision': occurrence['logRevision'] ?? 0,
          'mode': exact ? 'exact' : 'approximate',
          'status': reason == null ? 'scheduled' : 'suppressed',
          'reason': reason,
        };
      }(),
  ];
}
