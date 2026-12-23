import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/providers.dart';
import '../core/model.dart';
import '../data/repository.dart';
import '../features/daily/daily_model.dart';
import 'common.dart';
import 'home.dart';

class DailySummary extends StatelessWidget {
  final AppData data;
  const DailySummary({super.key, required this.data});
  @override
  Widget build(BuildContext context) {
    final date = dateKey(data.now());
    final record = data.find('daily_$date') ?? newDaily(date);
    final tasks = dailyTasks(date, record, data.of('schedule'), data.sessions);
    final done = tasks.where((t) => t.done).length;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'مهام اليوم',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Text(
                '$done / ${tasks.length}',
                textDirection: TextDirection.ltr,
                semanticsLabel: 'أكملت $done من ${tasks.length}',
                style: const TextStyle(
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: done / tasks.length,
              minHeight: 6,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            record['closed'] == true && dailyReady(tasks)
                ? 'أحسنت، أغلقت يومك.'
                : tasks
                      .firstWhere(
                        (t) => !t.done,
                        orElse: () =>
                            const DailyTask('', 'جاهز لإغلاق اليوم', '', false),
                      )
                      .title,
          ),
          Wrap(
            spacing: 12,
            children: [
              TextButton.icon(
                onPressed: () => context.push('/tasks'),
                icon: const Icon(Icons.checklist_rounded),
                label: const Text('افتح المهام'),
              ),
              TextButton.icon(
                onPressed: () => context.push('/loads'),
                icon: const Icon(Icons.tune_rounded),
                label: const Text('أحمالي'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class DailyTasksScreen extends ConsumerWidget {
  const DailyTasksScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(calendarPulseProvider);
    return dataView(ref, (data) {
      final date = dateKey(data.now());
      final record = data.find('daily_$date') ?? newDaily(date);
      final tasks = dailyTasks(
        date,
        record,
        data.of('schedule'),
        data.sessions,
      );
      final done = tasks.where((t) => t.done).length;
      final closed = record['closed'] == true && dailyReady(tasks);
      Future<void> update(void Function(Json) edit) =>
          ref.read(repositoryProvider).editDaily(date, edit);
      return PageList(
        title: 'مهام اليوم',
        actions: [
          IconButton(
            tooltip: 'مهمة خاصة لليوم',
            icon: const Icon(Icons.add),
            onPressed: closed
                ? null
                : () => guard(context, () async {
                    final values = await editForm(context, 'مهمة خاصة لليوم', [
                      const FormFieldSpec(
                        'title',
                        'عنوان قصير وواضح',
                        required: true,
                      ),
                    ], save: 'إضافة');
                    if (values == null) return;
                    final title = values['title'] as String;
                    if (title.length > 120) {
                      throw const FormatException(
                        'اختصر عنوان المهمة إلى 120 حرفًا.',
                      );
                    }
                    await update((r) {
                      if ((r['custom'] as List).length >= 12) {
                        throw const FormatException(
                          'الحد 12 مهمة خاصة في اليوم.',
                        );
                      }
                      (r['custom'] as List).add({
                        'id': ids.v4(),
                        'title': title,
                        'done': false,
                      });
                    });
                  }),
          ),
        ],
        children: [
          Text(displayDate(date), style: Theme.of(context).textTheme.bodySmall),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  closed ? 'يومك مكتمل' : '$done من ${tasks.length}',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 16),
                LinearProgressIndicator(
                  value: done / tasks.length,
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(8),
                ),
                const SizedBox(height: 12),
                Text(
                  record['recovery'] == true ? 'يوم تعافٍ اخترته بنفسك' : 'أنهِ المهام لإغلاق اليوم. الحصة تتأكد من سجل التدريب، والبقية بتأكيدك.',
                ),
              ],
            ),
          ),
          for (final task in tasks)
            Panel(
              padding: const EdgeInsets.all(4),
              child: Column(
                children: [
                  if (task.automatic || closed)
                    ListTile(
                      leading: Icon(
                        task.done
                            ? Icons.check_circle_rounded
                            : Icons.sync_rounded,
                        color: task.done
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                        semanticLabel: task.done
                            ? 'مكتملة'
                            : 'تتأكد من سجل الحصة',
                      ),
                      title: Text(task.title),
                      subtitle: Text(
                        '${task.automatic ? 'تلقائي · ' : ''}${task.detail}',
                      ),
                    )
                  else
                    CheckboxListTile(
                      value: task.done,
                      onChanged: closed || task.automatic
                          ? null
                          : (value) => guard(
                              context,
                              () => update((r) {
                                if (task.id.startsWith('custom_')) {
                                  final item = (r['custom'] as List)
                                      .cast<Json>()
                                      .firstWhere(
                                        (t) => 'custom_${t['id']}' == task.id,
                                      );
                                  item['done'] = value;
                                } else {
                                  final checks = Set<String>.from(
                                    r['checks'] as List,
                                  );
                                  value == true
                                      ? checks.add(task.id)
                                      : checks.remove(task.id);
                                  r['checks'] = checks.toList();
                                }
                              }),
                            ),
                      title: Text(task.title),
                      subtitle: Text(task.detail),
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                  if (task.automatic && !task.done)
                    TextButton(
                      onPressed: () {
                        final current = data.current;
                        if (current != null) {
                          context.push('/session/${current['id']}');
                          return;
                        }
                        context.go('/');
                      },
                      child: const Text('افتح التدريب'),
                    ),
                  if (task.id.startsWith('custom_') && !closed)
                    TextButton(
                      onPressed: () => guard(
                        context,
                        () => update(
                          (r) => (r['custom'] as List).removeWhere(
                            (t) => 'custom_${t['id']}' == task.id,
                          ),
                        ),
                      ),
                      child: const Text('حذف المهمة'),
                    ),
                ],
              ),
            ),
          if (closed)
            OutlinedButton.icon(
              icon: const Icon(Icons.edit_outlined),
              label: const Text('إعادة فتح اليوم'),
              onPressed: () =>
                  guard(context, () => update((r) => r['closed'] = false)),
            )
          else
            AsyncButton(
              label: dailyReady(tasks) ? 'إغلاق اليوم' : 'راجع المهام المتبقية',
              icon: Icons.check_circle_outline,
              onPressed: () async {
                if (!dailyReady(tasks)) {
                  message(
                    context,
                    'بقيت ${tasks.where((t) => !t.done).length} مهام. أكملها أولًا أو اختر يوم تعافٍ.',
                  );
                  return;
                }
                await ref
                    .read(repositoryProvider)
                    .editDaily(date, (_) {}, close: true);
              },
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('اليوم للتعافي'),
            subtitle: const Text(
              'يستبدل مهام التدريب بمهام الراحة، ويؤجل اقتراح تغيير الحمل. لا يسجل حصة وهمية.',
            ),
            value: record['recovery'] == true,
            onChanged: closed
                ? null
                : (value) => guard(context, () async {
                    if (value &&
                        !await confirm(
                          context,
                          'اعتبار اليوم للتعافي',
                          'ستبقى حصصك ومواعيدك محفوظة كما هي. ستتغير مهام هذا اليوم فقط.',
                          action: 'يوم تعافٍ',
                        )) {
                      return;
                    }
                    await update((r) => r['recovery'] = value);
                  }),
          ),
          TextButton.icon(
            onPressed: () => guard(context, () async {
              final value = await editForm(context, 'ملاحظتي لليوم', [
                FormFieldSpec(
                  'note',
                  'ملاحظة اختيارية',
                  initial: record['note'] as String,
                ),
              ]);
              if (value != null) {
                if ((value['note'] as String).length > 1000) {
                  throw const FormatException('الحد 1000 حرف.');
                }
                await update((r) => r['note'] = value['note']);
              }
            }),
            icon: const Icon(Icons.notes_rounded),
            label: Text(
              (record['note'] as String).isEmpty
                  ? 'أضف ملاحظة لليوم'
                  : record['note'] as String,
            ),
          ),
        ],
      );
    });
  }
}
