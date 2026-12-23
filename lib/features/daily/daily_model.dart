import '../../core/model.dart';

Json newDaily(String date) => {
  'id': 'daily_$date',
  'date': date,
  'checks': <String>[],
  'custom': <Json>[],
  'recovery': false,
  'closed': false,
  'note': '',
};

class DailyTask {
  final String id, title, detail;
  final bool done, automatic;
  const DailyTask(
    this.id,
    this.title,
    this.detail,
    this.done, {
    this.automatic = false,
  });
}

List<DailyTask> dailyTasks(
  String date,
  Json record,
  List<Json> schedules,
  List<Json> sessions,
) {
  final plans = schedules
      .where((p) => p['_deleted'] != true && p['date'] == date)
      .toList();
  final today = sessions
      .where(
        (s) =>
            s['_deleted'] != true &&
            s['localDate'] == date &&
            s['status'] != 'cancelled',
      )
      .toList();
  final checks = Set<String>.from(record['checks'] as List? ?? []);
  final training =
      record['recovery'] != true && (plans.isNotEmpty || today.isNotEmpty);
  final tasks = <DailyTask>[];
  if (training) {
    tasks.add(
      DailyTask(
        'plan',
        'راجع خطة الحصة والأحمال',
        'افتح تمرين اليوم وافهم الوزن والعدات المطلوبة.',
        checks.contains('plan'),
      ),
    );
    tasks.add(
      DailyTask(
        'warmup',
        'أنهِ الإحماء المناسب لك',
        'تأكيد شخصي بعد الإحماء، دون احتسابه مجموعة عمل.',
        checks.contains('warmup'),
      ),
    );
    for (final plan in plans) {
      tasks.add(
        DailyTask(
          'workout_${plan['id']}',
          'أكمل ${plan['name']}',
          'يتأكد تلقائيًا من الحصة المرتبطة؛ الجزئية لا تُعد مكتملة.',
          sessions.any(
            (s) =>
                s['_deleted'] != true &&
                s['scheduleId'] == plan['id'] &&
                s['status'] == 'completed',
          ),
          automatic: true,
        ),
      );
    }
    for (final session in today.where(
      (s) =>
          s['scheduleId'] == null ||
          !plans.any((p) => p['id'] == s['scheduleId']),
    )) {
      tasks.add(
        DailyTask(
          'extra_${session['id']}',
          'أنهِ الحصة الإضافية',
          session['name'] as String,
          session['status'] == 'completed',
          automatic: true,
        ),
      );
    }
  } else {
    tasks.add(
      DailyTask(
        'rest',
        'التزم بيوم الراحة',
        'الراحة جزء من الخطة، ولا تحتاج حصة لإغلاق هذا اليوم.',
        checks.contains('rest'),
      ),
    );
    tasks.add(
      DailyTask(
        'plan',
        'راجع موعدك القادم',
        'جهّز نفسك لليوم التالي دون إضافة تدريب اليوم.',
        checks.contains('plan'),
      ),
    );
  }
  tasks.add(
    DailyTask(
      'review',
      'راجع سجل يومك',
      'تأكد من حفظ ما سجلته ومن اكتمال الخطوات المطلوبة.',
      checks.contains('review'),
    ),
  );
  for (final task in maps(record['custom'])) {
    tasks.add(
      DailyTask(
        'custom_${task['id']}',
        task['title'] as String,
        'مهمة أضفتها لهذا اليوم',
        task['done'] == true,
      ),
    );
  }
  return tasks;
}

bool dailyReady(List<DailyTask> tasks) =>
    tasks.isNotEmpty && tasks.every((t) => t.done);
