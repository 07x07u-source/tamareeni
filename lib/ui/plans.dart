import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/providers.dart';
import '../core/model.dart';
import '../data/repository.dart';
import '../data/seed.dart';
import '../features/video/machine_media.dart';
import '../data/ppl_plan.dart';
import '../features/progress/training_stats.dart';
import '../data/machine_plan.dart';
import 'equipment.dart';
import 'common.dart';
import 'editorial.dart';
import 'home.dart';
import 'load_guidance.dart';
import 'visuals.dart';

Future<Json?> selectExercise(
  BuildContext context,
  AppData data, {
  List<String>? only,
}) async => showModalBottomSheet<Json>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (c) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.75,
    builder: (c, controller) => ListView(
      controller: controller,
      children: [
        const ListTile(title: Text('اختر تمرينًا')),
        for (final e
            in data
                .of('exercise')
                .where(
                  (e) =>
                      e['archived'] != true &&
                      (only == null || only.contains(e['id'])),
                ))
          ListTile(
            title: Text(e['name'] as String),
            subtitle: Text(
              e['english'] as String,
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.right,
            ),
            trailing: IconButton(
              icon: const Icon(Icons.play_circle_outline),
              tooltip: 'شرح البديل',
              onPressed: () => showExerciseDemo(c, e),
            ),
            onTap: () => Navigator.pop(c, copy(e)),
          ),
      ],
    ),
  ),
);
Future<Json?> editTarget(BuildContext context, Json ex) async {
  final v = await editForm(context, 'هدف التمرين وإعداد الجهاز', [
    FormFieldSpec(
      'sets',
      'مجموعات العمل',
      initial: '${ex['targetSets']}',
      numeric: true,
      required: true,
    ),
    FormFieldSpec(
      'min',
      'أقل عدات / ثوانٍ',
      initial: '${ex['min']}',
      numeric: true,
      required: true,
    ),
    FormFieldSpec(
      'max',
      'أعلى عدات / ثوانٍ',
      initial: '${ex['max']}',
      numeric: true,
      required: true,
    ),
    FormFieldSpec(
      'rest',
      'الراحة بالثواني',
      initial: '${ex['rest']}',
      numeric: true,
      required: true,
    ),
    FormFieldSpec(
      'load',
      'أساس الحمل',
      initial: ex['load'] as String,
      options: basisNames,
    ),
    FormFieldSpec(
      'mode',
      'طريقة الجهات',
      initial: ex['mode'] as String,
      options: const {
        'together': 'باليدين معًا / أداء واحد',
        'separate': 'يمين ويسار منفصلتان',
      },
    ),
    FormFieldSpec(
      'unit',
      'نوع الأداء',
      initial: ex['unit'] as String,
      options: const {'reps': 'عدات', 'seconds': 'ثوانٍ'},
    ),
    FormFieldSpec(
      'equipmentId',
      'اسم الجهاز للمقارنة (مثل: جهاز الصدر 1)',
      initial: ex['equipmentId'] as String? ?? '',
    ),
    FormFieldSpec(
      'equipmentNotes',
      'ضبط المقعد والجهاز',
      initial: ex['equipmentNotes'] as String? ?? '',
    ),
    FormFieldSpec(
      'step',
      'أصغر زيادة متاحة بالكجم (اختياري)',
      initial: ex['stepGrams'] == null ? '' : kg(ex['stepGrams']),
      numeric: true,
    ),
  ]);
  if (v == null) return null;
  final sets = number(v['sets'] as String)!,
      min = number(v['min'] as String)!,
      max = number(v['max'] as String)!,
      rest = number(v['rest'] as String)!;
  if (sets < 1 ||
      sets > 20 ||
      sets % 1 != 0 ||
      min <= 0 ||
      min % 1 != 0 ||
      max % 1 != 0 ||
      max < min ||
      max > 10000 ||
      rest < 0 ||
      rest > 3600 ||
      rest % 1 != 0) {
    throw const FormatException('تحقق من نطاق المجموعات والعدات والراحة.');
  }
  if (v['load'] == 'machine' && (v['equipmentId'] as String).isEmpty) {
    throw const FormatException(
      'اكتب اسمًا ثابتًا للجهاز لتمييزه عن الأجهزة الأخرى؛ هذا ليس الوزن.',
    );
  }
  return {
    ...ex,
    'targetSets': sets.toInt(),
    'min': min.toInt(),
    'max': max.toInt(),
    'rest': rest.toInt(),
    'load': v['load'],
    'loadBasis': v['load'] == 'machine' ? 'stack' : v['load'],
    if (v['load'] != ex['load']) 'loadExample': null,
    'mode': v['mode'],
    'sideMethod': v['mode'] == 'separate' ? 'separate' : 'together',
    'unit': v['unit'],
    'equipmentId': v['equipmentId'],
    'equipmentNotes': v['equipmentNotes'],
    'stepGrams': grams(v['step'] as String),
  };
}

class PlansScreen extends ConsumerWidget {
  const PlansScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => dataView(
    ref,
    (data) => PageList(
      title: 'تماريني',
      children: [
        const EditorialBanner('training', height: 144),
        const Text('اختر حصتك'),
        TrainingDayGrid(
          days: data.days
            ..sort(
              (a, b) =>
                  weekOffset(a['weekday'] as int)
                      .compareTo(weekOffset(b['weekday'] as int)),
            ),
          onSelected: (day) => context.push('/day/${day['id']}'),
        ),
        ListTile(
          leading: const Icon(Icons.bedtime_outlined),
          title: const Text('السبت · راحة واستشفاء'),
          onTap: () => context.push('/recovery'),
        ),
        ListTile(
          leading: const Icon(Icons.tune),
          title: const Text('التدرج للمبتدئين'),
          subtitle: Text(
            data.settings['ramp'] == true
                ? 'الأسبوع ${rampWeek(data.settings, data.now())}'
                : 'اختياري · ابدأ بمجموعة واحدة',
          ),
          onTap: () => context.push('/ramp'),
        ),
        ListTile(
          title: const Text('مكتبة التمارين'),
          subtitle: Text(
            '${data.of('exercise').where((e) => e['archived'] != true).length} تمرينًا وبديلًا محليًا',
          ),
          leading: const Icon(Icons.search),
          trailing: const Icon(Icons.chevron_left),
          onTap: () => context.push('/library'),
        ),
        ListTile(
          title: const Text('خريطة العضلات'),
          subtitle: const Text('الاستهداف المباشر والمشاركة المساعدة'),
          leading: const Icon(Icons.accessibility_new),
          trailing: const Icon(Icons.chevron_left),
          onTap: () => context.push('/muscles'),
        ),
        for (final saved
            in data.of('trainingTemplate').where((r) => r['day'] is Map))
          DetailFold(
            title: 'الخطة السابقة · ${(saved['day'] as Map)['name']}',
            children: [
              const Text(
                'نسخة محفوظة للقراءة. الحصص المسجلة والجارية تحتفظ بخطتها ونتائجها.',
              ),
              for (final e in maps((saved['day'] as Map)['exercises']))
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    '${e['name']}\n${e['english']}\n${targetText(e)} · ${e['rest']} ثانية راحة\n${e['tool']} · ${basisNames[e['load']]}',
                  ),
                ),
            ],
          ),
      ],
    ),
  );
}

class DayScreen extends ConsumerWidget {
  final String id;
  const DayScreen({super.key, required this.id});
  @override
  Widget build(BuildContext context, WidgetRef ref) => dataView(ref, (data) {
    final day = data.find(id);
    if (day == null) {
      return const PageList(
        title: 'اليوم',
        children: [Empty('لم يعد هذا اليوم متاحًا.')],
      );
    }
    final exercises = maps(day['exercises']);
    Future<void> save(List<Json> list) async {
      await ref.read(repositoryProvider).change(id, (d) {
        for (final e in list) {
          e['slotId'] ??= ids.v4();
        }
        d['exercises'] = list;
        d['version'] = (d['version'] as int) + 1;
      });
    }

    return PageList(
      title: day['name'] as String,
      actions: [
        IconButton(
          tooltip: 'تحرير اليوم',
          icon: const Icon(Icons.edit_outlined),
          onPressed: () => guard(context, () async {
            final v = await editForm(context, 'إعداد اليوم', [
              FormFieldSpec(
                'name',
                'الاسم',
                initial: day['name'] as String,
                required: true,
              ),
              FormFieldSpec(
                'weekday',
                'اليوم الأسبوعي',
                initial: '${day['weekday']}',
                options: {
                  for (final i in trainingWeek)
                    if (i != recoveryWeekday ||
                        day['templateId'] != pplTemplate)
                      '$i': weekdays[i],
                },
              ),
            ]);
            if (v == null) return;
            await ref
                .read(repositoryProvider)
                .moveDay(id, v['name'], int.parse(v['weekday']));
          }),
        ),
      ],
      bottom: AsyncButton(
        label: data.current == null
            ? 'ابدأ حصة إضافية'
            : 'استئناف الحصة المحفوظة',
        icon: Icons.play_arrow,
        onPressed: () => openSession(context, ref, data, day),
      ),
      children: [
        DayBanner(
          day: day,
          compact: true,
          eyebrow: weekdays[day['weekday'] as int],
        ),
        const DetailFold(
          title: 'إحماء سريع · 5–7 دقائق',
          icon: Icons.directions_walk,
          children: [
            Text(
              'الإحماء: 5–7 دقائق مشي أو دراجة سهلة، ثم 1–2 مجموعة تمهيدية خفيفة لأول تمرين. مجموعات الإحماء منفصلة عن العمل.',
            ),
          ],
        ),
        ...exercises.asMap().entries.map((entry) {
          final i = entry.key, e = entry.value;
          final old = data.history(e);
          return Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    GestureDetector(
                      onTap: () => showExerciseDemo(context, e),
                      child: ExerciseThumb(e['id'] as String),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        e['name'] as String,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'خيارات التمرين',
                      onSelected: (choice) => guard(context, () async {
                        if (choice == 'edit') {
                          final edited = await editTarget(context, e);
                          if (edited != null) {
                            exercises[i] = edited;
                            await save(exercises);
                          }
                        }
                        if (choice == 'up' && i > 0) {
                          final p = exercises.removeAt(i);
                          exercises.insert(i - 1, p);
                          await save(exercises);
                        }
                        if (choice == 'down' && i < exercises.length - 1) {
                          final p = exercises.removeAt(i);
                          exercises.insert(i + 1, p);
                          await save(exercises);
                        }
                        if (choice == 'remove' && exercises.length > 1) {
                          exercises.removeAt(i);
                          await save(exercises);
                        }
                        if (choice == 'replace' && context.mounted) {
                          final replacement = await selectExercise(
                            context,
                            data,
                          );
                          if (replacement != null) {
                            if (exercises.any(
                              (e) => e['id'] == replacement['id'],
                            )) {
                              throw const FormatException(
                                'التمرين موجود في اليوم.',
                              );
                            }
                            exercises[i] = alternative(e, replacement);
                            await save(exercises);
                          }
                        }
                      }),
                      itemBuilder: (c) => [
                        const PopupMenuItem(
                          value: 'edit',
                          child: Text('الأهداف والجهاز'),
                        ),
                        const PopupMenuItem(
                          value: 'replace',
                          child: Text('استبدال بنسخة منفصلة'),
                        ),
                        if (i > 0)
                          const PopupMenuItem(
                            value: 'up',
                            child: Text('نقل للأعلى'),
                          ),
                        if (i < exercises.length - 1)
                          const PopupMenuItem(
                            value: 'down',
                            child: Text('نقل للأسفل'),
                          ),
                        if (exercises.length > 1)
                          const PopupMenuItem(
                            value: 'remove',
                            child: Text('إزالة من اليوم'),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(targetText(e)),
                EquipmentSummary(e),
                if (e['optional'] == true)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('تفعيل الإضافة الاختيارية للحصص القادمة'),
                    subtitle: const Text(
                      'بعد تعلمها بمقاومة خفيفة. تركها لا يخفض إنجاز اليوم الأساسي.',
                    ),
                    value: e['enabled'] == true,
                    onChanged: (v) => guard(context, () async {
                      exercises[i]['enabled'] = v;
                      await save(exercises);
                    }),
                  ),
                Text('راحة ${restText(e)} ثانية · ${basisNames[e['load']]}'),
                if (old.isNotEmpty)
                  Text(
                    'آخر أداء: ${performance(old.last, e)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                TextButton(
                  onPressed: () => context.push('/exercise/${e['id']}'),
                  child: const Text('شاهد الحركة والتقدم'),
                ),
              ],
            ),
          );
        }),
        OutlinedButton.icon(
          onPressed: () => guard(context, () async {
            final e = await selectExercise(context, data);
            if (e == null) return;
            if (exercises.any((x) => x['id'] == e['id'])) {
              throw const FormatException('التمرين موجود في اليوم.');
            }
            exercises.add(e);
            await save(exercises);
          }),
          icon: const Icon(Icons.add),
          label: const Text('إضافة تمرين'),
        ),
      ],
    );
  });
}

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});
  @override
  ConsumerState<LibraryScreen> createState() => _LibraryState();
}

class _LibraryState extends ConsumerState<LibraryScreen> {
  String query = '', muscle = '', tool = '';
  bool favorites = false;
  @override
  Widget build(BuildContext context) => dataView(ref, (data) {
    final all = data
        .of('exercise')
        .where((e) => e['archived'] != true)
        .toList();
    final list = all
        .where(
          (e) =>
              searchMatches(e, query) &&
              (muscle.isEmpty ||
                  (e['primary'] as List).contains(muscle) ||
                  (e['secondary'] as List).contains(muscle)) &&
              (tool.isEmpty || e['tool'] == tool) &&
              (!favorites || e['favorite'] == true),
        )
        .toList();
    return PageList(
      title: 'مكتبة التمارين',
      actions: [
        IconButton(
          tooltip: 'إضافة تمرين مخصص',
          icon: const Icon(Icons.add),
          onPressed: () => guard(context, () async {
            final v = await editForm(context, 'تمرين مخصص', [
              const FormFieldSpec('name', 'الاسم العربي', required: true),
              const FormFieldSpec('english', 'الاسم الإنجليزي'),
              FormFieldSpec(
                'muscle',
                'العضلة الأساسية',
                initial: 'chest',
                options: muscles,
              ),
              const FormFieldSpec('tool', 'الأداة', required: true),
              const FormFieldSpec(
                'toolEnglish',
                'الأداة بالإنجليزية (اختياري)',
              ),
              const FormFieldSpec(
                'setup',
                'ضبط الجهاز أو وضع الجسم',
                required: true,
              ),
              const FormFieldSpec('steps', 'خطوات الأداء', required: true),
              const FormFieldSpec('errors', 'الأخطاء الشائعة', required: true),
            ]);
            if (v == null || !context.mounted) return;
            final ex = {
              ...copy(all.first),
              'id': ids.v4(),
              'name': v['name'],
              'english': v['english'],
              'exerciseNameAr': v['name'],
              'exerciseNameEn': v['english'],
              'equipmentIds': <String>[],
              'equipment': <Json>[],
              'toolEnglish': v['toolEnglish'],
              'templateId': null,
              'optional': false,
              'enabled': true,
              'loadBasis': 'total',
              'loadExample': null,
              'primary': [v['muscle']],
              'secondary': <String>[],
              'tool': v['tool'],
              'setup': v['setup'],
              'steps': v['steps'],
              'errors': v['errors'],
              'alternatives': <String>[],
              'source': 'محتوى أضافه المستخدم',
              'reviewed': dateKey(data.now()),
              'favorite': false,
              'notes': '',
              'equipmentNotes': '',
              'equipmentId': '',
              'load': 'total',
              'custom': true,
            };
            final target = await editTarget(context, ex);
            if (target != null) {
              await ref.read(repositoryProvider).put('exercise', target);
            }
          }),
        ),
      ],
      children: [
        OutlinedButton.icon(
          onPressed: () => context.push('/equipment'),
          icon: const Icon(Icons.fitness_center),
          label: const Text('دليل الأجهزة والأدوات'),
        ),
        TextField(
          decoration: const InputDecoration(
            labelText: 'ابحث بالعربية أو الإنجليزية',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (v) => setState(() => query = v),
        ),
        Wrap(
          spacing: 8,
          children: [
            FilterChip(
              label: const Text('المفضلة'),
              selected: favorites,
              onSelected: (v) => setState(() => favorites = v),
            ),
            ActionChip(
              label: Text(muscle.isEmpty ? 'كل العضلات' : muscles[muscle]!),
              onPressed: () async {
                final v = await editForm(context, 'تصنيف العضلة', [
                  FormFieldSpec(
                    'value',
                    'العضلة',
                    initial: muscle,
                    options: {'': 'كل العضلات', ...muscles},
                  ),
                ]);
                if (v != null) setState(() => muscle = v['value'] as String);
              },
            ),
            ActionChip(
              label: Text(tool.isEmpty ? 'كل الأدوات' : tool),
              onPressed: () async {
                final v = await editForm(context, 'تصنيف الأداة', [
                  FormFieldSpec(
                    'value',
                    'الأداة',
                    initial: tool,
                    options: {
                      '': 'كل الأدوات',
                      for (final e in all)
                        e['tool'] as String: e['tool'] as String,
                    },
                  ),
                ]);
                if (v != null) setState(() => tool = v['value'] as String);
              },
            ),
          ],
        ),
        Text('${list.length} تمرينًا'),
        if (list.isEmpty)
          const Empty('لا توجد تمارين مطابقة. جرّب كلمة أقصر أو عدّل التصنيف.')
        else
          ...list.map(
            (e) => Panel(
              padding: EdgeInsets.zero,
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                leading: ExerciseThumb(e['id'] as String, size: 64),
                title: Text(e['name'] as String),
                subtitle: Text(
                  '${e['english']}\n${equipmentAr(e)}\n${equipmentEn(e)}',
                ),
                trailing: IconButton(
                  tooltip: 'المفضلة',
                  icon: Icon(
                    e['favorite'] == true ? Icons.star : Icons.star_outline,
                    color: e['favorite'] == true
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  onPressed: () => ref
                      .read(repositoryProvider)
                      .change(
                        e['id'] as String,
                        (r) => r['favorite'] = r['favorite'] != true,
                      ),
                ),
                onTap: () => context.push('/exercise/${e['id']}'),
              ),
            ),
          ),
      ],
    );
  });
}

class ExerciseScreen extends ConsumerStatefulWidget {
  final String id;
  const ExerciseScreen({super.key, required this.id});
  @override
  ConsumerState<ExerciseScreen> createState() => _ExerciseState();
}

class _ExerciseState extends ConsumerState<ExerciseScreen> {
  int range = 0;
  int tab = 0;
  String? selectedScope;
  @override
  void didUpdateWidget(covariant ExerciseScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) {
      tab = 0;
      range = 0;
      selectedScope = null;
    }
  }

  @override
  Widget build(BuildContext context) => dataView(ref, (data) {
    final ex = data.find(widget.id);
    if (ex == null) {
      return const PageList(
        title: 'التمرين',
        children: [Empty('التمرين مؤرشف أو غير موجود.')],
      );
    }
    final history = data.sessions
        .where((s) => !active(s) && s['status'] != 'cancelled')
        .expand(
          (s) => maps(s['exercises'])
              .where((e) => e['id'] == widget.id)
              .expand(
                (e) => maps(e['sets'])
                    .where(isWork)
                    .map(
                      (set) => {
                        ...confirmedSet(set),
                        'date': s['localDate'],
                        'sessionId': s['id'],
                        'exercise': e,
                      },
                    ),
              ),
        )
        .toList();
    final current = data.forEquipment(ex);
    final scopes = <String, Json>{
      for (final r in history)
        scope(r['exercise'] as Json): r['exercise'] as Json,
      scope(current): current,
    };
    final chosen = selectedScope ?? scope(current);
    final scoped = history
        .where((r) => scope(r['exercise'] as Json) == chosen)
        .toList();
    final base = scopes[chosen] ?? ex;
    final planned = data.days
        .expand((d) => maps(d['exercises']))
        .where((e) => scope(data.forEquipment(e)) == scope(base))
        .toList();
    final actual = {
      ...base,
      if (planned.isNotEmpty) 'min': planned.first['min'],
      if (planned.isNotEmpty) 'max': planned.first['max'],
      'targetSets': planned.isEmpty
          ? base['targetSets']
          : planned.map((e) => e['targetSets'] as int).reduce(math.max),
      'stepGrams':
          (ex['stepsByScope'] as Map?)?[scope(base)] ??
          (planned.isNotEmpty ? planned.first['stepGrams'] : base['stepGrams']),
    };
    final now = data.now();
    final here = now, since = fromPeriod(here, range), todayKey = dateKey(here);
    final filtered = scoped
        .where(
          (r) =>
              (r['date'] as String).compareTo(since) >= 0 &&
              (r['date'] as String).compareTo(todayKey) <= 0,
        )
        .toList();
    final maxLoad = scoped
        .where((r) => r['grams'] != null)
        .fold<Json?>(
          null,
          (best, s) =>
              best == null || topWeight(s)! > topWeight(best)! ? s : best,
        );
    final totals = <String, Json>{};
    for (final row in filtered) {
      final snapshot = row['exercise'] as Json;
      if ((snapshot['volumePolicy'] ?? 'legacy') !=
          (actual['volumePolicy'] ?? 'legacy')) {
        continue;
      }
      final v = volume(row, snapshot);
      if (v == null) continue;
      final key = row['sessionId'] as String;
      totals.putIfAbsent(
        key,
        () => {'date': row['date'], 'sessionId': key, 'total': 0.0},
      );
      totals[key]!['total'] = (totals[key]!['total'] as num) + v;
    }
    final bestAtLast = scoped.isEmpty
        ? <Json>[]
        : scoped
              .where(
                (r) =>
                    r['grams'] == scoped.last['grams'] &&
                    (r['leftGrams'] ?? r['grams']) ==
                        (scoped.last['leftGrams'] ?? scoped.last['grams']),
              )
              .toList();
    String best(String field, List<Json> rows) {
      final values = rows
          .where((r) => r[field] != null)
          .map((r) => r[field] as num)
          .toList();
      return values.isEmpty ? '—' : values.reduce(math.max).toString();
    }

    return PageList(
      title: ex['name'] as String,
      actions: [
        IconButton(
          tooltip: 'تحرير وصف التمرين',
          icon: const Icon(Icons.edit_outlined),
          onPressed: () => guard(context, () async {
            final v = await editForm(context, 'تحرير الشرح', [
              FormFieldSpec(
                'name',
                'الاسم',
                initial: ex['name'] as String,
                required: true,
              ),
              FormFieldSpec(
                'setup',
                'الضبط',
                initial: ex['setup'] as String,
                required: true,
              ),
              FormFieldSpec(
                'steps',
                'الأداء',
                initial: ex['steps'] as String,
                required: true,
              ),
              FormFieldSpec(
                'errors',
                'الأخطاء',
                initial: ex['errors'] as String,
                required: true,
              ),
            ]);
            if (v != null) {
              await ref
                  .read(repositoryProvider)
                  .change(widget.id, (r) => r.addAll(v));
            }
          }),
        ),
        IconButton(
          tooltip: 'المفضلة',
          icon: Icon(ex['favorite'] == true ? Icons.star : Icons.star_outline),
          onPressed: () => ref
              .read(repositoryProvider)
              .change(widget.id, (e) => e['favorite'] = e['favorite'] != true),
        ),
      ],
      children: [
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(
              value: 0,
              icon: Icon(Icons.play_circle_outline),
              label: Text('الحركة'),
            ),
            ButtonSegment(
              value: 1,
              icon: Icon(Icons.show_chart),
              label: Text('أدائي'),
            ),
          ],
          selected: {tab},
          onSelectionChanged: (s) => setState(() => tab = s.first),
        ),
        if (tab == 0) ...[
          if (ex['templateId'] == pplTemplate &&
              !machinePhotoIds.contains(ex['id'])) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(15),
                  child: SizedBox.square(
                    dimension: MediaQuery.textScalerOf(context).scale(14) > 20
                        ? 60
                        : 86,
                    child: ExercisePoster(ex['id']),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(child: EquipmentSummary(ex, load: false)),
              ],
            ),
            Text(
              'تسجيل الوزن: ${loadHelp(ex)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ] else
            EquipmentSummary(ex),
          if (maps(ex['equipment']).isNotEmpty)
            Wrap(
              spacing: 8,
              children: [
                for (final eq in maps(ex['equipment']))
                  ActionChip(
                    label: Text('إعداد ${eq['nameAr']}'),
                    onPressed: () => context.push(
                      '/equipment/${eq['id']}?exercise=${ex['id']}',
                    ),
                  ),
              ],
            ),
          ExercisePlayer(exercise: ex),
          if (ex['templateId'] == pplTemplate &&
              machinePhotoIds.contains(ex['id']))
            LocalMovementPhotos(ex),
          Text(
            '${['hack_squat_machine', 'smith_machine_bench_press', 'incline_smith_machine_bench_press', 'seated_smith_machine_shoulder_press'].contains(ex['id']) ? 'متوسط · تعلّم الأقفال مع المدرب' : 'مبتدئ'}  ·  ${(ex['primary'] as List).map((k) => muscles[k] ?? k).join('، ')}',
          ),
          Text('${ex['setup']}\n${ex['steps']}'),
          TextButton.icon(
            icon: const Icon(Icons.accessibility_new),
            label: const Text('العضلات المباشرة والمساعدة'),
            onPressed: () => context.push('/muscles?exercise=${ex['id']}'),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  targetText(ex),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Text('راحة ${restText(ex)} ث'),
            ],
          ),
          DetailFold(
            title: 'نصائح الأداء والسلامة',
            icon: Icons.verified_user_outlined,
            children: [
              for (final field in {
                'setup': 'ضبط الوضعية',
                'steps': 'طريقة الأداء',
                'breathing': 'التنفس',
                'errors': 'تجنب',
                'safety': 'متى تتوقف',
              }.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text('${field.value}: ${ex[field.key]}'),
                ),
              Text('الأداة: ${ex['tool']}'),
              Text(ex['loadExample'] as String? ?? loadHelp(ex)),
              if (ex['sourceNote'] != null) Text(ex['sourceNote'] as String),
              Text(ex['templateId'] == pplTemplate ? rampHint : learningNote),
              if ((ex['secondary'] as List).isNotEmpty)
                Text(
                  'عضلات مساعدة: ${(ex['secondary'] as List).map((m) => muscles[m] ?? m).join('، ')}',
                ),
            ],
          ),
          if ((ex['alternatives'] as List).isNotEmpty) const Section('البدائل'),
          if ((ex['alternatives'] as List).isNotEmpty)
            Wrap(
              spacing: 8,
              children: (ex['alternatives'] as List)
                  .map(
                    (id) => ActionChip(
                      label: Text(
                        data.find(id as String)?['name'] as String? ?? id,
                      ),
                      onPressed: () => context.push('/exercise/$id'),
                    ),
                  )
                  .toList(),
            ),
          Section(
            'ملاحظاتي والجهاز',
            action: TextButton(
              onPressed: () => guard(context, () async {
                final v = await editForm(context, 'ملاحظاتي', [
                  FormFieldSpec(
                    'notes',
                    'ملاحظة',
                    initial: ex['notes'] as String? ?? '',
                  ),
                  FormFieldSpec(
                    'equipmentNotes',
                    'ضبط المقعد والجهاز',
                    initial: ex['equipmentNotes'] as String? ?? '',
                  ),
                ]);
                if (v != null) {
                  await ref
                      .read(repositoryProvider)
                      .change(widget.id, (r) => r.addAll(v));
                }
              }),
              child: const Text('تحرير'),
            ),
          ),
          if ('${ex['notes'] ?? ''}${ex['equipmentNotes'] ?? ''}'
              .trim()
              .isNotEmpty)
            Text('${ex['notes']}\n${ex['equipmentNotes']}'),
        ],
        if (tab == 1) ...[
          const Section('الأداء والتقدم'),
          if (scopes.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: chosen,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'نطاق المقارنة'),
              items: scopes.entries
                  .map(
                    (e) => DropdownMenuItem(
                      value: e.key,
                      child: Text(
                        '${e.value['equipmentId'] == '' ? 'بدون جهاز' : e.value['equipmentId']} · ${basisNames[e.value['load']]} · ${e.value['mode'] == 'separate' ? 'جهتان' : 'معًا'}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) => setState(() => selectedScope = v),
            ),
          Wrap(
            spacing: 6,
            children:
                {
                      7: 'أسبوع',
                      30: 'شهر',
                      90: '3 أشهر',
                      180: '6 أشهر',
                      365: 'سنة',
                      0: 'الكل',
                    }.entries
                    .map(
                      (e) => ChoiceChip(
                        label: Text(e.value),
                        selected: range == e.key,
                        onSelected: (_) => setState(() => range = e.key),
                      ),
                    )
                    .toList(),
          ),
          if (scoped.isEmpty)
            const Empty()
          else ...[
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'آخر أداء · ${displayDate(scoped.last['date'])} · ${performance(scoped.last, actual)}',
                  ),
                  if (actual['mode'] == 'separate')
                    Text(
                      'أفضل ${actual['unit'] == 'seconds' ? 'زمن' : 'عدات'}: يمين ${best('right', bestAtLast)} / يسار ${best('left', bestAtLast)} عند الحمل الأخير نفسه.',
                    ),
                  if (actual['mode'] != 'separate')
                    Text(
                      'أفضل ${actual['unit'] == 'seconds' ? 'زمن' : 'عدات'} عند الحمل الأخير نفسه: ${best('value', bestAtLast)}',
                    ),
                  if (maxLoad != null && hasLoad(actual))
                    Text(
                      'أعلى حمل مسجل: ${performance(maxLoad, actual)} · ${displayDate(maxLoad['date'] as String)}',
                    ),
                  const Text(
                    'أعلى حمل وحده لا يثبت تحسنًا شاملًا. الإحماء والمسودات مستبعدة.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
            HistoryChart(
              rows: actual['mode'] == 'separate'
                  ? filtered.where((r) => r['right'] != null).toList()
                  : filtered,
              unit: hasLoad(actual) && actual['unit'] != 'seconds'
                  ? 'كجم'
                  : actual['unit'] == 'seconds'
                  ? 'ثانية'
                  : 'عدة',
              value: (r) => hasLoad(actual) && actual['unit'] != 'seconds'
                  ? (r['grams'] as num? ?? 0) / 1000
                  : (r['value'] as num? ?? r['right'] as num? ?? 0).toDouble(),
              onTap: (r) => context.push('/session/${r['sessionId']}'),
            ),
            if (actual['mode'] == 'separate' &&
                hasLoad(actual) &&
                filtered.any((r) => r['leftGrams'] != null))
              HistoryChart(
                rows: filtered.where((r) => r['left'] != null).toList(),
                unit: 'كجم · يسار',
                value: (r) => ((r['leftGrams'] ?? r['grams']) as num) / 1000,
                onTap: (r) => context.push('/session/${r['sessionId']}'),
              ),
            if (actual['mode'] == 'separate')
              HistoryChart(
                rows: filtered.where((r) => r['left'] != null).toList(),
                unit: '${actual['unit'] == 'seconds' ? 'ثانية' : 'عدة'} · يسار',
                value: (r) => (r['left'] as num? ?? 0).toDouble(),
                onTap: (r) => context.push('/session/${r['sessionId']}'),
              ),
            ...filtered.reversed
                .take(30)
                .map(
                  (r) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(performance(r, actual)),
                    subtitle: Text(
                      '${displayDate(r['date'] as String)} · RIR ${r['rir'] ?? 'غير مسجل'}\n${r['note'] ?? ''}',
                    ),
                    onTap: () => context.push('/session/${r['sessionId']}'),
                  ),
                ),
          ],
          if (totals.isNotEmpty) ...[
            Section(
              actual['volumePolicy'] == 'recorded' &&
                      actual['load'] == 'perHand'
                  ? 'حجم مسجل لكل دامبل في الحصة'
                  : 'حجم الأحمال الخارجية لكل حصة',
            ),
            HistoryChart(
              rows: totals.values.toList(),
              unit: 'كجم·عدة',
              value: (r) => (r['total'] as num).toDouble(),
              onTap: (r) => context.push('/session/${r['sessionId']}'),
            ),
            const Text(
              'مجموعات عمل مؤكدة ضمن نطاق المقارنة نفسه؛ مؤشر حمل، لا قياس لنمو العضلات.',
              style: TextStyle(fontSize: 12),
            ),
          ],
          const Section('مراجعة الحمل'),
          LoadGuideCard(exercise: actual),
        ],
        DetailFold(
          title: 'المصدر والتفاصيل',
          children: [
            Text(
              'المراجعة: ${ex['reviewed']}\n${ex['source']}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        if (ex['custom'] == true)
          TextButton(
            onPressed: () => guard(context, () async {
              if (await confirm(
                context,
                'أرشفة التمرين',
                'يبقى السجل السابق محفوظًا.',
              )) {
                await ref
                    .read(repositoryProvider)
                    .change(widget.id, (e) => e['archived'] = true);
                if (context.mounted) context.pop();
              }
            }),
            child: const Text('أرشفة التمرين'),
          ),
      ],
    );
  });
}

class HistoryChart extends StatelessWidget {
  final List<Json> rows;
  final String unit;
  final double Function(Json) value;
  final void Function(Json)? onTap;
  const HistoryChart({
    super.key,
    required this.rows,
    required this.unit,
    required this.value,
    this.onTap,
  });
  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return Empty('لا توجد بيانات في هذه الفترة · $unit');
    final points = rows
        .map(
          (r) => FlSpot(
            DateTime.parse(r['date'] as String).millisecondsSinceEpoch /
                86400000,
            value(r),
          ),
        )
        .toList();
    final minX = points.first.x, maxX = points.last.x;
    final maxY = points.map((e) => e.y).reduce(math.max);
    final minY = points.map((e) => e.y).reduce(math.min);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(unit),
          const SizedBox(height: 16),
          SizedBox(
            height: 180,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: LineChart(
                LineChartData(
                  minX: minX == maxX ? minX - 1 : minX,
                  maxX: minX == maxX ? maxX + 1 : maxX,
                  minY: math.max(0, minY - (maxY - minY).abs() * 0.2 - 1),
                  maxY: maxY + (maxY - minY).abs() * 0.2 + 1,
                  gridData: FlGridData(
                    getDrawingHorizontalLine: (_) => FlLine(
                      color: Theme.of(context).colorScheme.outlineVariant
                          .withValues(alpha: .45),
                      strokeWidth: .75,
                    ),
                    horizontalInterval: math.max(1.0, mappableInterval(points)),
                    show: true,
                    drawVerticalLine: false,
                  ),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 48,
                        interval: math.max(1.0, mappableInterval(points)),
                        getTitlesWidget: (v, m) => Text(
                          v.toStringAsFixed(v == v.roundToDouble() ? 0 : 1),
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 28,
                        interval: math.max(1, (maxX - minX) / 3),
                        getTitlesWidget: (v, m) {
                          final d = DateTime.fromMillisecondsSinceEpoch(
                            (v * 86400000).round(),
                          );
                          return Text(
                            '${d.day}/${d.month}',
                            style: const TextStyle(fontSize: 11),
                          );
                        },
                      ),
                    ),
                  ),
                  lineBarsData: [
                    LineChartBarData(
                      spots: points,
                      isCurved: false,
                      color: Theme.of(context).colorScheme.primary,
                      barWidth: 2,
                      dotData: FlDotData(show: rows.length <= 5),
                    ),
                  ],
                  lineTouchData: LineTouchData(
                    touchTooltipData: LineTouchTooltipData(
                      fitInsideHorizontally: true,
                      fitInsideVertically: true,
                      getTooltipColor: (_) =>
                          Theme.of(context).colorScheme.inverseSurface,
                      getTooltipItems: (spots) => spots.map((s) {
                        final d = DateTime.fromMillisecondsSinceEpoch(
                          (s.x * 86400000).round(),
                        );
                        return LineTooltipItem(
                          '${d.day}/${d.month}\n${s.y.toStringAsFixed(1)} $unit',
                          TextStyle(
                            fontFamily: 'Cairo',
                            color: Theme.of(context)
                                .colorScheme
                                .onInverseSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        );
                      }).toList(),
                    ),
                    touchCallback: (event, response) {
                      if (event is FlTapUpEvent &&
                          response?.lineBarSpots?.isNotEmpty == true) {
                        onTap?.call(
                          rows[response!.lineBarSpots!.first.spotIndex],
                        );
                      }
                    },
                  ),
                ),
              ),
            ),
          ),
          if (rows.length == 1)
            const Text(
              'نقطة بداية واحدة؛ لا يوجد اتجاه بعد.',
              style: TextStyle(fontSize: 12),
            ),
        ],
      ),
    );
  }
}

class MusclesScreen extends ConsumerStatefulWidget {
  final String? exercise;
  const MusclesScreen({super.key, this.exercise});
  @override
  ConsumerState<MusclesScreen> createState() => _MusclesState();
}

class _MusclesState extends ConsumerState<MusclesScreen> {
  String selected = 'chest';
  bool back = false;
  @override
  Widget build(BuildContext context) => dataView(ref, (data) {
    final focus = widget.exercise == null ? null : data.find(widget.exercise!);
    final stats = TrainingStats(
      data,
      dateKey(weekStart(data.now())),
      dateKey(data.now()),
      includeCurrent: true,
    );
    final exercises = data
        .of('exercise')
        .where(
          (e) =>
              (e['primary'] as List).contains(selected) ||
              (e['secondary'] as List).contains(selected),
        )
        .toList();
    final direct = stats.direct[selected] ?? 0,
        assist = stats.indirect[selected] ?? 0,
        last = stats.last[selected];
    final inPlan = data.days
        .expand((d) => maps(d['exercises']))
        .any((e) => (e['primary'] as List).contains(selected));
    return PageList(
      title: 'خريطة العضلات',
      children: [
        if (focus != null)
          Text(
            '${focus['name']} · اللون الأساسي للاستهداف المباشر، والأزرق للمساعدة.',
          ),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('أمام')),
            ButtonSegment(value: true, label: Text('خلف')),
          ],
          selected: {back},
          onSelectionChanged: (s) => setState(() => back = s.first),
        ),
        Panel(
          child: SizedBox(
            height: 360,
            child: LayoutBuilder(
              builder: (c, constraints) => GestureDetector(
                onTapUp: (d) {
                  final x = d.localPosition.dx / constraints.maxWidth * 300,
                      y = d.localPosition.dy / 360 * 500;
                  for (final r in MusclePainter.regions(back)) {
                    if ((r['rect'] as Rect).contains(Offset(x, y))) {
                      setState(() => selected = r['id'] as String);
                      break;
                    }
                  }
                },
                child: CustomPaint(
                  size: const Size(300, 500),
                  painter: MusclePainter(
                    back,
                    selected,
                    Theme.of(context).colorScheme.primary,
                    primary: List<String>.from(focus?['primary'] ?? []),
                    secondary: List<String>.from(focus?['secondary'] ?? []),
                  ),
                ),
              ),
            ),
          ),
        ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: muscles.entries
              .map(
                (e) => ChoiceChip(
                  label: Text(e.value),
                  selected: selected == e.key,
                  onSelected: (_) => setState(() => selected = e.key),
                ),
              )
              .toList(),
        ),
        Section(muscles[selected]!),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('مجموعات مباشرة هذا الأسبوع · $direct'),
              Text(
                'دون مجموعات هذا الأسبوع · ${muscles.keys.where((k) => stats.direct[k] == 0 && stats.indirect[k] == 0).map((k) => muscles[k]).join('، ')}',
              ),
              Text('مشاركة مساعدة: $assist'),
              Text(
                'آخر حصة: ${last == null ? 'لا توجد بيانات بعد' : displayDate(last)}',
              ),
              if (!inPlan)
                const Text(
                  'لا يوجد استهداف مباشر لهذه المنطقة في الخطة الحالية.',
                ),
              const Text(
                'الخريطة لا تقدّر النمو أو التعافي. المشاركة المساعدة لا تعادل مجموعة استهداف مباشر. السكس باك هي العضلة المستقيمة البطنية.',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
        ...exercises.map(
          (e) => ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(e['name'] as String),
            subtitle: Text(
              (e['primary'] as List).contains(selected)
                  ? 'استهداف مباشر'
                  : 'مشاركة مساعدة',
            ),
            onTap: () => context.push('/exercise/${e['id']}'),
          ),
        ),
      ],
    );
  });
}

class MusclePainter extends CustomPainter {
  final bool back;
  final String selected;
  final Color color;
  final List<String> primary, secondary;
  MusclePainter(
    this.back,
    this.selected,
    this.color, {
    this.primary = const [],
    this.secondary = const [],
  });
  static List<Json> regions(bool back) {
    final list = <Json>[];
    void add(String id, double x, double y, double w, double h) {
      list.add({'id': id, 'rect': Rect.fromLTWH(x, y, w, h)});
    }

    add('forearms', 59, 193, 22, 80);
    add('forearms', 219, 193, 22, 80);
    add('calves', 112, 380, 28, 85);
    add('calves', 160, 380, 28, 85);
    if (back) {
      add('rotator_cuff', 106, 123, 19, 16);
      add('rear_delts', 84, 98, 30, 32);
      add('rear_delts', 186, 98, 30, 32);
      add('traps', 125, 82, 50, 50);
      add('mid_back', 127, 135, 46, 50);
      add('lats', 105, 140, 22, 70);
      add('lats', 173, 140, 22, 70);
      add('lower_back', 128, 187, 44, 40);
      add('triceps', 77, 137, 24, 52);
      add('triceps', 199, 137, 24, 52);
      add('glutes', 108, 231, 84, 49);
      add('hamstrings', 108, 284, 33, 85);
      add('hamstrings', 159, 284, 33, 85);
    } else {
      add('front_delts', 85, 98, 28, 36);
      add('side_delts', 77, 106, 15, 37);
      add('front_delts', 187, 98, 28, 36);
      add('side_delts', 208, 106, 15, 37);
      add('chest', 111, 113, 78, 43);
      add('biceps', 80, 142, 22, 46);
      add('biceps', 198, 142, 22, 46);
      add('abs', 131, 167, 38, 67);
      add('obliques', 110, 174, 18, 62);
      add('obliques', 172, 174, 18, 62);
      add('adductors', 141, 279, 18, 59);
      add('quads', 107, 275, 34, 99);
      add('quads', 157, 275, 36, 99);
    }
    return list;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 300, size.height / 500);
    final fill = Paint()..color = const Color(0xFF50534B);
    canvas.drawOval(const Rect.fromLTWH(128, 10, 44, 58), fill);
    final outline = Path()
      ..moveTo(132, 68)
      ..lineTo(168, 68)
      ..lineTo(180, 84)
      ..lineTo(214, 98)
      ..lineTo(230, 160)
      ..lineTo(246, 265)
      ..lineTo(229, 275)
      ..lineTo(208, 190)
      ..lineTo(195, 144)
      ..lineTo(197, 254)
      ..lineTo(200, 301)
      ..lineTo(187, 461)
      ..lineTo(203, 479)
      ..lineTo(163, 479)
      ..lineTo(148, 316)
      ..lineTo(137, 479)
      ..lineTo(98, 479)
      ..lineTo(113, 461)
      ..lineTo(100, 301)
      ..lineTo(103, 254)
      ..lineTo(105, 144)
      ..lineTo(92, 190)
      ..lineTo(71, 275)
      ..lineTo(54, 265)
      ..lineTo(70, 160)
      ..lineTo(86, 98)
      ..lineTo(120, 84)
      ..close();
    canvas.drawPath(outline, fill);
    for (final region in regions(back)) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          region['rect'] as Rect,
          const Radius.circular(8),
        ),
        Paint()
          ..color =
              primary.contains(region['id']) ||
                  (primary.isEmpty && region['id'] == selected)
              ? color
              : secondary.contains(region['id'])
              ? Colors.blueAccent
              : const Color(0xFF808577),
      );
    }
    for (final r in regions(back).where((r) => r['id'] == selected)) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(r['rect'] as Rect, const Radius.circular(8)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant MusclePainter old) =>
      old.primary != primary ||
      old.secondary != secondary ||
      old.back != back ||
      old.selected != selected ||
      old.color != color;
}

double mappableInterval(List<FlSpot> spots) {
  if (spots.isEmpty) return 1;
  final low = spots.map((s) => s.y).reduce(math.min);
  final high = spots.map((s) => s.y).reduce(math.max);
  return ((high - low) / 4).ceilToDouble();
}
