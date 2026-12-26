import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/providers.dart';
import '../core/model.dart';
import '../data/ppl_plan.dart';
import '../data/repository.dart';
import '../data/seed.dart';
import '../features/progress/training_stats.dart';
import 'common.dart';
import 'home.dart';
import 'nutrition.dart' show TodayNutritionCard;

String focusText(Json day) =>
    maps(day['exercises'])
        .expand((e) => e['primary'] as List? ?? [])
        .toSet()
        .map((k) => muscles[k] ?? k)
        .join('، ');
String durationEstimate(Json day, AppData data) {
  final now = data.now(), caution = data.caution;
  final items = maps(day['exercises']);
  int seconds = 300 + items.length * 45;
  for (final e in items) {
    final n = trainingSets(e, data.settings, now, caution: caution);
    seconds +=
        n * (40 * (e['mode'] == 'separate' ? 2 : 1) + (e['rest'] as int));
  }
  return '${items.length} تمارين · نحو ${(seconds / 60).round()} دقيقة';
}

class RampPage extends ConsumerWidget {
  const RampPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => dataView(ref, (data) {
    final repo = ref.read(repositoryProvider);
    final s = data.settings;
    final today = data.now();
    final w = rampWeek(s, today), caution = data.caution;
    final enabled = s['ramp'] == true;
    final slots = List<String>.from(s['thirdSlots'] ?? []);
    Future<void> update(void Function(Json) edit) =>
        guard(context, () => repo.change('settings', edit));
    return PageList(
      title: 'التدرج للمبتدئين',
      children: [
        const Text(rampHint),
        SwitchListTile.adaptive(
          title: const Text('تفعيل التدرج'),
          subtitle: Text(
            enabled
                ? 'الأسبوع $w · التغيير للحصص الجديدة'
                : 'الخطة الكاملة متاحة. يمكنك تقليل المجموعات في أي وقت.',
          ),
          value: enabled,
          onChanged: (v) => update((p) {
            p['ramp'] = v;
            p['rampStart'] ??= dateKey(today);
            if (!v) {
              p['pausedWeek'] = w;
            } else if (p['pausedWeek'] != null) {
              p['rampStart'] = dateKey(
                DateTime(
                  today.year,
                  today.month,
                  today.day - 7 * ((p.remove('pausedWeek') as int) - 1),
                ),
              );
            }
          }),
        ),
        const Text(
          'الأول مجموعة واحدة، والثاني مجموعتان كحد أقصى. في الثالث والرابع اختر الحركات الجاهزة لمجموعة ثالثة. من الخامس أكّد استعدادك قبل تطبيق الحجم الكامل.',
        ),
        if (enabled) ...[
          if (caution)
            const Text(
              'سجلك الأخير يشير إلى ألم أو إجهاد أو حاجة للراحة. خذ وقتًا للاستشفاء. يبقى الحد مجموعة واحدة.',
            ),
          ListTile(
            title: const Text('بداية التدرج'),
            subtitle: Text(s['rampStart'] ?? dateKey(today)),
            trailing: const Icon(Icons.calendar_month),
            onTap: () async {
              final date = await showDatePicker(
                context: context,
                initialDate: today,
                firstDate: DateTime(2020),
                lastDate: today,
              );
              if (date != null) {
                await update((p) {
                  p['rampStart'] = dateKey(date);
                  p['fullReady'] = false;
                  p['thirdSlots'] = <String>[];
                });
              }
            },
          ),
          const Text('الحد الأعلى لمجموعات العمل لكل تمرين'),
          Wrap(
            spacing: 8,
            children: [
              for (final n in [1, 2, 3])
                ChoiceChip(
                  label: Text('$n'),
                  selected: (s['rampCap'] ?? 3) == n,
                  onSelected: (_) => update((p) => p['rampCap'] = n),
                ),
            ],
          ),
          if (w >= 5)
            SwitchListTile.adaptive(
              title: const Text('مستعد للخطة الكاملة'),
              value: s['fullReady'] == true,
              onChanged: caution
                  ? null
                  : (v) => update((p) => p['fullReady'] = v),
            ),
          for (final d in data.days)
            ExpansionTile(
              title: Text(d['name']),
              children: [
                for (final e in maps(d['exercises']))
                  ListTile(
                    title: Text(e['name']),
                    subtitle: Text(
                      'مجموعات العمل · ${trainingSets(e, s, today, caution: caution)}',
                    ),
                    trailing: w >= 3 && w <= 4 && e['targetSets'] >= 3
                        ? Checkbox(
                            value: slots.contains(e['slotId']),
                            onChanged: caution
                                ? null
                                : (v) => update((p) {
                                    if (v == true) {
                                      slots.add(e['slotId']);
                                    } else {
                                      slots.remove(e['slotId']);
                                    }
                                    p['thirdSlots'] = slots.toSet().toList();
                                  }),
                          )
                        : null,
                  ),
              ],
            ),
        ],
        const Section('راحة المجموعات'),
        SwitchListTile.adaptive(
          title: const Text('تشغيل المؤقت تلقائيًا'),
          subtitle: const Text(
            'يبدأ عند الحد الأدنى للراحة. عدّل الزمن من أهداف التمرين أو أثناء العد.',
          ),
          value: s['autoRest'] != false,
          onChanged: (v) => update((p) => p['autoRest'] = v),
        ),
        ListTile(
          title: const Text('أيام التدريب والأوقات'),
          trailing: const Icon(Icons.schedule),
          onTap: () => context.push('/setup'),
        ),
      ],
    );
  });
}

class RecoveryPage extends ConsumerWidget {
  const RecoveryPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => dataView(ref, (data) {
    ref.watch(calendarPulseProvider);
    final now = data.now(), today = dateKey(now);
    final start = weekStart(now);
    final stats = TrainingStats(data, dateKey(start), today);
    final r = data.find('daily_$today');
    final recent =
        data.of('measurement').where((x) => x['type'] == 'weight').toList()
          ..sort((a, b) => (a['date'] as String).compareTo(b['date']));
    final sunday = data.days
        .where((d) => d['weekday'] == DateTime.sunday)
        .firstOrNull;
    return PageList(
      title: 'الراحة والاستشفاء',
      children: [
        Text(
          displayDate(today),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${stats.complete} حصص مكتملة هذا الأسبوع',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text('${stats.sets} مجموعة عمل · ${stats.reps} عدة'),
              Text(
                stats.sets == 0
                    ? 'لا توجد مجموعات مؤكدة هذا الأسبوع.'
                    : stats.direct.keys
                          .where(
                            (k) => stats.direct[k]! + stats.indirect[k]! > 0,
                          )
                          .map((k) => muscles[k])
                          .join('، '),
              ),
              TextButton(
                onPressed: () => context.push('/training-report'),
                child: const Text('تقرير الأسبوع'),
              ),
            ],
          ),
        ),
        Text(
          data.caution
              ? 'سجّلت حاجة للراحة أو صعوبة في آخر حصة. خذ راحة إضافية عند الحاجة.'
              : 'استند إلى شعورك والنوم المسجل. لا يمكن تحديد جاهزيتك من عدد الحصص وحده.',
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'النوم · ${r?['sleepMinutes'] == null ? 'غير مسجل' : '${(r!['sleepMinutes'] / 60).toStringAsFixed(1)} ساعة'}',
              ),
              Text(
                'المشي · ${r?['walkMinutes'] == null ? 'غير مسجل' : '${r!['walkMinutes']} دقيقة'}',
              ),
              if ((r?['lightActivity'] ?? '') != '') Text(r!['lightActivity']),
              TextButton.icon(
                icon: const Icon(Icons.directions_walk),
                label: const Text('تسجيل النوم والمشي والنشاط الخفيف'),
                onPressed: () => guard(context, () async {
                  final repo = ref.read(repositoryProvider);
                  final form = await editForm(context, 'نشاط اليوم', [
                    FormFieldSpec(
                      'sleep',
                      'ساعات النوم',
                      initial: r?['sleepMinutes'] == null
                          ? ''
                          : '${r!['sleepMinutes'] / 60}',
                      numeric: true,
                    ),
                    FormFieldSpec(
                      'walk',
                      'دقائق المشي',
                      initial: r?['walkMinutes']?.toString() ?? '',
                      numeric: true,
                    ),
                    FormFieldSpec(
                      'activity',
                      'نشاط خفيف',
                      initial: r?['lightActivity'] ?? '',
                    ),
                  ]);
                  if (form == null) return;
                  int? minutes(String key, int factor) {
                    if (form[key] == '') return null;
                    final n = number(form[key]);
                    if (n == null || n * factor > 1440) {
                      throw const FormatException('تحقق من المدة خلال اليوم.');
                    }
                    return (n * factor).round();
                  }

                  await repo.editDaily(today, (d) {
                    d['sleepMinutes'] = minutes('sleep', 60);
                    d['walkMinutes'] = minutes('walk', 1);
                    d['lightActivity'] = form['activity'];
                  });
                }),
              ),
            ],
          ),
        ),
        ListTile(
          title: Text(
            recent.isEmpty
                ? 'تسجيل وزن الجسم'
                : 'آخر وزن · ${recent.last['value']} كجم',
          ),
          trailing: const Icon(Icons.monitor_weight_outlined),
          onTap: () => context.go('/progress'),
        ),
        TodayNutritionCard(data),
        if (sunday != null)
          ListTile(
            title: Text('الأحد القادم · ${sunday['name']}'),
            subtitle: Text(focusText(sunday)),
            onTap: () => context.push('/day/${sunday['id']}'),
          ),
      ],
    );
  });
}

class DataStatus extends ConsumerWidget {
  const DataStatus({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(archiveProvider);
    final root = ref.watch(repositoryProvider).archive?.root;
    return Column(
      children: [
        if (sync != null)
          ListenableBuilder(
            listenable: sync,
            builder: (c, _) => ListTile(
              title: const Text('المزامنة'),
              subtitle: Text(
                sync.busy
                    ? 'جارٍ الحفظ'
                    : sync.error ?? sync.lastSync ?? 'لم تتأكد المزامنة بعد',
              ),
              onTap: () => context.push('/cloud'),
            ),
          )
        else
          ListTile(
            title: const Text('المزامنة'),
            subtitle: const Text('السجل محلي'),
            onTap: () => context.push('/cloud'),
          ),
        if (root != null)
          FutureBuilder<DateTime?>(
            future: lastBackup(root),
            builder: (c, s) => ListTile(
              title: const Text('آخر نسخة محلية كاملة'),
              subtitle: Text(
                s.hasError
                    ? 'تعذرت القراءة'
                    : s.connectionState == ConnectionState.waiting
                    ? 'جارٍ التحقق'
                    : s.data == null
                    ? 'لا توجد نسخة محلية'
                    : displayDate(dateKey(s.data!)),
              ),
              onTap: () => context.push('/backup'),
            ),
          ),
      ],
    );
  }

  Future<DateTime?> lastBackup(Directory root) async {
    final dir = Directory('${root.path}/exports');
    DateTime? last;
    if (await dir.exists()) {
      await for (final f in dir.list(followLinks: false)) {
        if (f is File && f.path.endsWith('.tamareeni')) {
          final m = await f.lastModified();
          if (last == null || m.isAfter(last)) last = m;
        }
      }
    }
    return last;
  }
}
