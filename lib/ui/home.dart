import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/providers.dart';
import '../core/model.dart';
import '../data/repository.dart';
import 'common.dart';
import 'consistency.dart';
import 'daily_tasks.dart';
import 'editorial.dart';
import 'nutrition.dart' show TodayNutritionCard;
import 'visuals.dart';

Widget dataView(WidgetRef ref, Widget Function(AppData) build) => ref
    .watch(dataProvider)
    .when(
      data: build,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, st) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('تعذر قراءة البيانات: $e'),
            TextButton(
              onPressed: () => ref.invalidate(dataProvider),
              child: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      ),
    );
Future<void> openSession(
  BuildContext context,
  WidgetRef ref,
  AppData data,
  Json day, {
  String? scheduleId,
  DateTime? past,
}) async {
  await guard(context, () async {
    final current = data.current;
    if (current != null &&
        DateTime.now().millisecondsSinceEpoch -
                (current['resumedAt'] as int? ?? current['startedAt'] as int) >
            6 * 3600000) {
      final choice = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('حصة قديمة مفتوحة'),
          content: const Text(
            'حدد كيفية التعامل مع الوقت. الاستئناف يستبعد مدة الغياب من وقت الحصة، ويمكنك إنهاؤها بوقت تختاره.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('رجوع'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, 'end'),
              child: const Text('تحديد وقت الإنهاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, 'resume'),
              child: const Text('استئناف الآن'),
            ),
          ],
        ),
      );
      if (choice == null || !context.mounted) return;
      if (choice == 'end') {
        final end = await chooseDateTime(
          context,
          initial: DateTime.fromMillisecondsSinceEpoch(
            current['resumedAt'] as int? ?? current['startedAt'] as int,
          ),
        );
        if (end == null) return;
        if (end.millisecondsSinceEpoch < (current['startedAt'] as int) ||
            end.isAfter(DateTime.now())) {
          throw const FormatException(
            'وقت الإنهاء يجب أن يقع بين بداية الحصة والآن.',
          );
        }
        await ref
            .read(repositoryProvider)
            .sessionStatus(current['id'] as String, 'partial', end: end);
        await ref.read(restProvider).stop();
        if (context.mounted) context.push('/session/${current['id']}');
        return;
      } else {
        await ref.read(repositoryProvider).change(current['id'] as String, (s) {
          s['status'] = 'running';
          s['resumedAt'] = DateTime.now().millisecondsSinceEpoch;
          s['resumedMono'] = null;
        });
      }
    }
    final fresh = await ref.read(repositoryProvider).read();
    final id =
        fresh.current?['id'] as String? ??
        await ref
            .read(repositoryProvider)
            .start(day, scheduleId: scheduleId, pastDate: past);
    if (context.mounted) context.push('/session/$id');
  });
}

Future<DateTime?> chooseDateTime(
  BuildContext context, {
  DateTime? initial,
}) async {
  final now = DateTime.now();
  final base = initial ?? now;
  final date = await showDatePicker(
    context: context,
    initialDate: base,
    firstDate: DateTime(2020),
    lastDate: DateTime(now.year + 3),
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(base),
  );
  return time == null
      ? null
      : DateTime(date.year, date.month, date.day, time.hour, time.minute);
}

Future<void> reschedule(
  BuildContext context,
  WidgetRef ref,
  Json appointment,
) async {
  final at = await chooseDateTime(
    context,
    initial: DateTime.parse(appointment['date'] as String).add(
      Duration(
        hours: appointment['hour'] as int,
        minutes: appointment['minute'] as int,
      ),
    ),
  );
  if (at == null) return;
  await ref.read(repositoryProvider).change(appointment['id'] as String, (p) {
    p['date'] = dateKey(at);
    p['hour'] = at.hour;
    p['minute'] = at.minute;
  });
}

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => dataView(ref, (data) {
    ref.watch(calendarPulseProvider);
    final now = data.now();
    final today = dateKey(now);
    final start = weekStart(now);
    final end = start.add(const Duration(days: 7));
    final appointments = data.of('schedule');
    final weekPlans = appointments.where((p) {
      final d = DateTime.parse(p['originalDate'] as String);
      return !d.isBefore(start) && d.isBefore(end);
    }).toList();
    final weekSessions = data.sessions
        .where((s) => weekPlans.any((p) => p['id'] == s['scheduleId']))
        .toList();
    final complete = weekSessions
        .where((s) => s['status'] == 'completed')
        .length;
    final partial = weekSessions.where((s) => s['status'] == 'partial').length;
    final remaining =
        appointments
            .where(
              (p) =>
                  !data.sessions.any(
                    (s) =>
                        s['scheduleId'] == p['id'] &&
                        s['status'] != 'cancelled',
                  ) &&
                  (p['date'] as String).compareTo(today) >= 0,
            )
            .toList()
          ..sort(
            (a, b) => '${a['date']}${a['hour']}'.compareTo(
              '${b['date']}${b['hour']}',
            ),
          );
    final todayPlans = remaining.where((p) => p['date'] == today).toList();
    final next = remaining.isEmpty ? null : remaining.first;
    final selected = todayPlans.isNotEmpty ? todayPlans.first : next;
    final day = selected == null
        ? data.days.first
        : data.find(selected['dayId'] as String)!;
    final weights =
        data.of('measurement').where((r) => r['type'] == 'weight').toList()
          ..sort(
            (a, b) => (a['date'] as String).compareTo(b['date'] as String),
          );
    final wins = achievements(data.sessions, appointments);
    return PageList(
      title: 'تماريني',
      actions: [
        IconButton(
          tooltip: 'موسيقاك',
          onPressed: () => context.push('/music'),
          icon: const Icon(Icons.headphones_rounded),
        ),
        IconButton(
          tooltip: 'ملفي',
          onPressed: () => context.go('/profile'),
          icon: const Icon(Icons.person_outline),
        ),
      ],
      children: [
        Text(
          '${displayDate(today)} · ${data.profile['name']}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const EditorialBanner('training', height: 132),
        if (data.settings['onboarded'] != true)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.tune),
            title: const Text('خصص بداية خطتك'),
            trailing: TextButton(
              onPressed: () => context.push('/setup'),
              child: const Text('إعداد'),
            ),
            onTap: () => context.push('/setup'),
          ),
        DayBanner(
          day: data.current == null
              ? day
              : {
                  ...day,
                  'id': data.current!['dayId'],
                  'name': data.current!['name'],
                  'exercises': data.current!['exercises'],
                },
          eyebrow: data.current != null
              ? 'حصتك محفوظة'
              : todayPlans.isEmpty
              ? 'موعدك القادم'
              : 'تمرين اليوم',
          subtitle: todayPlans.isEmpty && data.current == null
              ? 'اليوم راحة'
              : '${maps(data.current?['exercises'] ?? day['exercises']).length} تمارين',
          action: AsyncButton(
            label: data.current != null
                ? 'متابعة'
                : todayPlans.isEmpty
                ? 'استكشف'
                : 'ابدأ الآن',
            icon: Icons.play_arrow_rounded,
            onPressed: () async {
              if (data.current != null || todayPlans.isNotEmpty) {
                await openSession(
                  context,
                  ref,
                  data,
                  day,
                  scheduleId: todayPlans.isNotEmpty
                      ? selected!['id'] as String
                      : null,
                );
              } else {
                context.push('/day/${day['id']}');
              }
            },
          ),
        ),
        DailySummary(data: data),
        TodayNutritionCard(data),
        ConsistencyCard(
          data: data,
          compact: true,
          onPhotos: () => context.push('/photos'),
        ),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => context.push('/library'),
                icon: const Icon(Icons.play_circle_outline),
                label: const Text('تعلّم الحركات'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => context.push('/muscles'),
                icon: const Icon(Icons.accessibility_new),
                label: const Text('العضلات'),
              ),
            ),
          ],
        ),
        Section(
          'أسبوعك',
          action: Text(
            displayDate(dateKey(start)),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        Panel(
          child: Column(
            children: [
              Row(
                children: [
                  Metric('كاملة / مخططة', '$complete / ${weekPlans.length}'),
                  Metric('حصص جزئية', '$partial'),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: List.generate(7, (i) {
                  final d = start.add(Duration(days: i));
                  final key = dateKey(d);
                  final scheduled = appointments.any((p) => p['date'] == key);
                  final done = data.sessions.any(
                    (s) => s['localDate'] == key && s['status'] == 'completed',
                  );
                  return Expanded(
                    child: Semantics(
                      label:
                          '${weekdays[d.weekday]} ${done
                              ? 'مكتملة'
                              : scheduled
                              ? 'تدريب'
                              : 'راحة'}',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () {
                          final planned = appointments
                              .where((p) => p['date'] == key)
                              .firstOrNull;
                          if (planned != null) {
                            context.push('/day/${planned['dayId']}');
                          } else {
                            message(
                              context,
                              '${weekdays[d.weekday]} · يوم راحة',
                            );
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Column(
                            children: [
                              Text(
                                const [
                                  '',
                                  'ن',
                                  'ث',
                                  'ر',
                                  'خ',
                                  'ج',
                                  'س',
                                  'ح',
                                ][d.weekday],
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 8),
                              Container(
                                width: 28,
                                height: 28,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: done
                                      ? Theme.of(context).colorScheme.primary
                                      : null,
                                  border: Border.all(
                                    color: key == today
                                        ? Theme.of(context).colorScheme.primary
                                        : Theme.of(context)
                                              .colorScheme
                                              .outlineVariant,
                                  ),
                                ),
                                child: done
                                    ? Icon(
                                        Icons.check,
                                        size: 16,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onPrimary,
                                      )
                                    : Text(
                                        shown('${d.day}'),
                                        style: TextStyle(
                                          fontWeight: scheduled
                                              ? FontWeight.w800
                                              : FontWeight.w400,
                                        ),
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
        if (next != null)
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('الموعد القادم'),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(next['name'] as String),
                  subtitle: Text(
                    '${displayDate(next['date'] as String)} · ${next['hour']}:${(next['minute'] as int).toString().padLeft(2, '0')}',
                  ),
                  trailing: IconButton(
                    tooltip: 'إعادة الجدولة',
                    icon: const Icon(Icons.edit_calendar),
                    onPressed: () =>
                        guard(context, () => reschedule(context, ref, next)),
                  ),
                ),
                TextButton(
                  onPressed: () => context.push('/day/${next['dayId']}'),
                  child: const Text('عرض اليوم'),
                ),
              ],
            ),
          ),
        const Section('وزن الجسم'),
        weights.isEmpty
            ? const Empty('ابدأ بأول قياس من «تقدمي».')
            : Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${weights.last['value']} كجم',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    Text(displayDate(weights.last['date'] as String)),
                    Text(
                      'التغير من المرجع: ${((weights.last['value'] as num) - (data.profile['referenceGrams'] as num) / 1000).toStringAsFixed(1)} كجم',
                    ),
                  ],
                ),
              ),
        const Section('الإنجازات'),
        if (wins.isEmpty)
          const Empty('تظهر الإنجازات مع تقدمك الفعلي.')
        else
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: wins.map((w) => Text('✓ $w')).toList(),
            ),
          ),
      ],
    );
  });
}

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});
  @override
  ConsumerState<HistoryScreen> createState() => _HistoryState();
}

class _HistoryState extends ConsumerState<HistoryScreen> {
  DateTime? period;
  String? selected;
  bool weekly = false;
  @override
  Widget build(BuildContext context) => dataView(ref, (data) {
    final month = period ?? data.now();
    final start = weekly ? weekStart(month) : DateTime(month.year, month.month);
    final count = weekly ? 7 : DateTime(month.year, month.month + 1, 0).day;
    final startKey = dateKey(start);
    final endKey = dateKey(
      DateTime(start.year, start.month, start.day + count),
    );
    final sessions = data.sessions.reversed
        .where(
          (s) => selected == null
              ? (s['localDate'] as String).compareTo(startKey) >= 0 &&
                    (s['localDate'] as String).compareTo(endKey) < 0
              : s['localDate'] == selected,
        )
        .toList();
    return PageList(
      title: 'السجل',
      actions: [
        IconButton(
          tooltip: 'إضافة حصة سابقة',
          icon: const Icon(Icons.add),
          onPressed: () => guard(context, () async {
            final at = await chooseDateTime(context);
            if (at == null || !context.mounted) return;
            if (at.isAfter(DateTime.now())) {
              throw const FormatException('اختر وقتًا سابقًا.');
            }
            final day = await showDialog<Json>(
              context: context,
              builder: (c) => SimpleDialog(
                title: const Text('اختر اليوم'),
                children: data.days
                    .map(
                      (d) => SimpleDialogOption(
                        onPressed: () => Navigator.pop(c, d),
                        child: Text(d['name'] as String),
                      ),
                    )
                    .toList(),
              ),
            );
            if (day != null && context.mounted) {
              await openSession(context, ref, data, day, past: at);
            }
          }),
        ),
      ],
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'السابق',
              onPressed: () => setState(() {
                period = weekly
                    ? month.subtract(const Duration(days: 7))
                    : DateTime(month.year, month.month - 1);
                selected = null;
              }),
              icon: const Icon(Icons.chevron_right),
            ),
            Expanded(
              child: Text(
                weekly
                    ? '${displayDate(startKey)} — ${displayDate(dateKey(DateTime(start.year, start.month, start.day + count - 1)))}'
                    : displayMonth(dateKey(month)),
                textAlign: TextAlign.center,
              ),
            ),
            IconButton(
              tooltip: 'التالي',
              onPressed: () => setState(() {
                period = weekly
                    ? month.add(const Duration(days: 7))
                    : DateTime(month.year, month.month + 1);
                selected = null;
              }),
              icon: const Icon(Icons.chevron_left),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('شهري'),
              selected: !weekly,
              onSelected: (_) => setState(() {
                weekly = false;
                selected = null;
              }),
            ),
            ChoiceChip(
              label: const Text('أسبوعي'),
              selected: weekly,
              onSelected: (_) => setState(() {
                weekly = true;
                selected = null;
              }),
            ),
            if (selected != null)
              ActionChip(
                label: Text(weekly ? 'كل الأسبوع' : 'كل الشهر'),
                onPressed: () => setState(() => selected = null),
              ),
          ],
        ),
        Panel(
          padding: const EdgeInsets.all(8),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisExtent:
                  68 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 2),
            ),
            itemCount: count,
            itemBuilder: (c, i) {
              final d = start.add(Duration(days: i));
              final key = dateKey(d);
              final plans = data
                  .of('schedule')
                  .where((p) => p['date'] == key)
                  .toList();
              final actual = data.sessions
                  .where((s) => s['localDate'] == key && !active(s))
                  .toList();
              final state = actual.any((s) => s['status'] == 'completed')
                  ? '✓'
                  : actual.any((s) => s['status'] == 'partial')
                  ? '◐'
                  : plans.isNotEmpty
                  ? key.compareTo(dateKey(data.now())) < 0
                        ? 'فائتة'
                        : 'تدريب'
                  : 'راحة';
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(() => selected = key),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: selected == key
                        ? Border.all(
                            color: Theme.of(context).colorScheme.primary,
                          )
                        : null,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(shown('${d.day}'), maxLines: 1),
                      Text(
                        switch (state) {
                          'فائتة' => '×',
                          'تدريب' => '●',
                          'راحة' => '–',
                          _ => state,
                        },
                        semanticsLabel: state,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 11,
                          color: state == '✓'
                              ? Theme.of(context).colorScheme.primary
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const Text(
          '✓ مكتملة · ◐ جزئية · ● تدريب · × فائتة · – راحة',
          style: TextStyle(fontSize: 12),
        ),
        if (selected != null)
          ...data
              .of('schedule')
              .where((p) => p['date'] == selected)
              .map(
                (p) => Panel(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(p['name'] as String),
                    subtitle: const Text('موعد مخطط'),
                    trailing: IconButton(
                      tooltip: 'إعادة الجدولة',
                      onPressed: () =>
                          guard(context, () => reschedule(context, ref, p)),
                      icon: const Icon(Icons.edit_calendar),
                    ),
                  ),
                ),
              ),
        if (sessions.isEmpty)
          const Empty()
        else
          ...sessions.map(
            (s) => Panel(
              padding: EdgeInsets.zero,
              child: ListTile(
                title: Text(s['name'] as String),
                subtitle: Text(
                  '${displayDate(s['localDate'] as String)} · ${stateNames[s['status']]}${s['scheduleId'] == null ? ' · نشاط إضافي' : ''}',
                ),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => context.push('/session/${s['id']}'),
              ),
            ),
          ),
      ],
    );
  });
}
