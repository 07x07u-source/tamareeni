import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/providers.dart';
import '../core/load_guide.dart';
import '../core/model.dart';
import '../data/repository.dart';
import 'common.dart';
import '../features/progress/training_stats.dart';
import 'ppl.dart';
import 'gym.dart';
import 'home.dart';
import 'load_guidance.dart';
import 'plans.dart';
import 'visuals.dart';
import 'equipment.dart';
import '../data/machine_plan.dart';

class SessionScreen extends ConsumerStatefulWidget {
  final String id;
  const SessionScreen({super.key, required this.id});
  @override
  ConsumerState<SessionScreen> createState() => _SessionState();
}

class _SessionState extends ConsumerState<SessionScreen> {
  Timer? ticker;
  int remaining = 0;
  bool editing = false;
  int exerciseIndex = 0;
  bool restored = false;
  bool ticking = false;
  Future<void> swap(Json ex, AppData data) async {
    final repo = ref.read(repositoryProvider);
    final choice = await selectExercise(
      context,
      data,
      only: List<String>.from(ex['alternatives']),
    );
    if (choice == null || !mounted) return;
    final permanent = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(choice['name']),
              subtitle: const Text(
                'سيبدأ البديل دون نقل أوزان التمرين الأصلي.',
              ),
            ),
            ListTile(
              leading: const Icon(Icons.swap_horiz),
              title: const Text('استبدال لهذه الحصة فقط'),
              onTap: () => Navigator.pop(c, false),
            ),
            ListTile(
              leading: const Icon(Icons.event_repeat),
              title: const Text('استبدال دائم في الخطة'),
              onTap: () => Navigator.pop(c, true),
            ),
          ],
        ),
      ),
    );
    if (permanent != null) {
      await repo.replaceExercise(
        widget.id,
        ex['id'],
        choice['id'],
        permanent: permanent,
      );
    }
  }

  final scroll = ScrollController();
  Json? currentClock;
  void moveExercise(int index) {
    setState(() => exerciseIndex = index);
    unawaited(
      guard(
        context,
        () => ref.read(repositoryProvider).change(widget.id, (s) {
          if (active(s)) s['exerciseIndex'] = index;
        }),
      ),
    );
    HapticFeedback.selectionClick();
    if (!scroll.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      scroll.jumpTo(0);
    } else {
      scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    ticker = Timer.periodic(const Duration(seconds: 1), (_) => tick());
    tick();
  }

  Future<void> tick() async {
    if (ticking || !mounted) return;
    ticking = true;
    try {
      final bridge = ref.read(bridgeProvider), service = ref.read(restProvider);
      final clock = await bridge.clock();
      final left = await service.remaining();
      if (mounted && remaining > 0 && left == 0) {
        final current = ref.read(dataProvider).asData?.value;
        if (current?.find('timer')?['status'] == 'running' &&
            current?.settings['vibration'] != false) {
          HapticFeedback.heavyImpact();
        }
      }
      if (mounted) {
        setState(() {
          remaining = left;
          currentClock = clock;
        });
      }
    } finally {
      ticking = false;
    }
  }

  @override
  void dispose() {
    ticker?.cancel();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => dataView(ref, (data) {
    final session = data.find(widget.id);
    if (session == null) {
      return const PageList(title: 'الحصة', children: [Empty('الحصة محذوفة.')]);
    }
    final ongoing = active(session);
    final canEdit = (ongoing && session['status'] == 'running') || editing;
    final exercises = maps(session['exercises']);
    if (!restored) {
      exerciseIndex = (session['exerciseIndex'] as int? ?? 0).clamp(
        0,
        exercises.isEmpty ? 0 : exercises.length - 1,
      );
      restored = true;
    }
    final timerPaused = data.find('timer')?['status'] == 'paused';
    final finished = exercises.where((e) {
      final work = maps(e['sets']).where((v) => v['type'] == 'work');
      return work.isNotEmpty && work.every((v) => v['status'] == 'completed');
    }).length;
    final completed = requiredCompleted(session);
    final total = requiredTotal(session);
    return PageList(
      controller: scroll,
      title: session['name'] as String,
      actions: [
        IconButton(
          tooltip: 'موسيقاك',
          onPressed: () => context.push('/music'),
          icon: const Icon(Icons.headphones_rounded),
        ),
        if (ongoing)
          IconButton(
            tooltip: 'وضع النادي',
            onPressed: () => showGymControls(context, ref, session),
            icon: const Icon(Icons.lock_outline_rounded),
          ),
        PopupMenuButton<String>(
          tooltip: 'خيارات الحصة',
          onSelected: (choice) => guard(context, () async {
            if (choice == 'edit') {
              setState(() => editing = !editing);
            }
            if (choice == 'date') {
              final v = await chooseDateTime(
                context,
                initial: DateTime.parse(session['localDate'] as String),
              );
              if (v != null) {
                await ref
                    .read(repositoryProvider)
                    .change(widget.id, (s) => s['localDate'] = dateKey(v));
              }
            }
            if (!context.mounted) return;
            if (choice == 'delete' &&
                await confirm(
                  context,
                  'حذف نتائج الحصة',
                  'سيعاد حساب التقدم والإنجازات. يبقى سجل حذف يمنع عودتها عند دمج نسخة قديمة.',
                  action: 'حذف النتائج',
                )) {
              await ref.read(repositoryProvider).remove(widget.id);
              await ref.read(restProvider).stop();
              if (context.mounted) context.pop();
            }
          }),
          itemBuilder: (c) => [
            if (!ongoing)
              PopupMenuItem(
                value: 'edit',
                child: Text(editing ? 'إنهاء تحرير النتائج' : 'تحرير النتائج'),
              ),
            if (!ongoing)
              const PopupMenuItem(
                value: 'date',
                child: Text('تعديل التاريخ المحلي'),
              ),
            const PopupMenuItem(
              value: 'delete',
              child: Text('حذف نتائج الحصة'),
            ),
          ],
        ),
      ],
      bottom: ongoing
          ? AsyncButton(
              label: completed == total && total > 0
                  ? 'إنهاء الحصة مكتملة'
                  : 'إنهاء الحصة جزئيًا',
              icon: Icons.flag_outlined,
              onPressed: () async {
                if (!await confirm(
                  context,
                  'إنهاء الحصة',
                  'يُحفظ العمل المؤكد فقط؛ لن نكمل أي مجموعة غير منفذة.',
                )) {
                  return;
                }
                await ref
                    .read(repositoryProvider)
                    .sessionStatus(
                      widget.id,
                      completed == total && total > 0 ? 'completed' : 'partial',
                    );
                await ref.read(restProvider).stop();
                if (!mounted) return;
                final bridge = ref.read(bridgeProvider);
                final updated = await ref.read(repositoryProvider).read();
                final wins = TrainingStats(
                  updated,
                  '',
                  dateKey(updated.now()),
                ).records.where((r) => r['sessionId'] == widget.id);
                if (wins.isNotEmpty && context.mounted) {
                  final text = wins
                      .map((r) => '${r['name']} · ${r['value']}')
                      .join('، ');
                  message(context, 'حققت رقمًا شخصيًا جديدًا · $text');
                  if (updated.settings['recordAlert'] != false &&
                      updated.settings['reminders'] == true) {
                    await bridge.alarm({
                      'id': 2,
                      'title': 'حققت رقمًا شخصيًا جديدًا',
                      'body': text,
                      'at': DateTime.now().millisecondsSinceEpoch + 1500,
                      'sound': updated.settings['sound'],
                      'vibration': updated.settings['vibration'],
                    });
                  }
                }
              },
            )
          : null,
      children: [
        Text(
          '${displayDate(session['localDate'] as String)} · ${stateNames[session['status']]}${session['scheduleId'] == null ? ' · نشاط إضافي' : ''}',
        ),
        Panel(
          child: Column(
            children: [
              Row(
                children: [
                  Metric(
                    'الوقت دون الإيقاف',
                    session['manual'] == true &&
                            session['durationKnown'] != true
                        ? 'غير مسجلة'
                        : durationText(
                            elapsedSeconds(
                              session,
                              DateTime.now(),
                              clock: currentClock,
                            ),
                          ),
                  ),
                  Metric('مجموعات العمل الأساسية', '$completed / $total'),
                ],
              ),
              const SizedBox(height: 16),
              LinearProgressIndicator(
                value: total == 0 ? 0 : completed / total,
                minHeight: 6,
                borderRadius: BorderRadius.circular(6),
              ),
              if (ongoing)
                Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    TextButton.icon(
                      onPressed: () => guard(context, () async {
                        await ref
                            .read(repositoryProvider)
                            .sessionStatus(
                              widget.id,
                              session['status'] == 'paused'
                                  ? 'running'
                                  : 'paused',
                            );
                        await ref.read(restProvider).stop();
                      }),
                      icon: Icon(
                        session['status'] == 'paused'
                            ? Icons.play_arrow
                            : Icons.pause,
                      ),
                      label: Text(
                        session['status'] == 'paused'
                            ? 'استئناف'
                            : 'إيقاف مؤقت',
                      ),
                    ),
                    TextButton(
                      onPressed: () => guard(context, () async {
                        if (await confirm(
                          context,
                          'إلغاء الحصة',
                          'إذا سجلت مجموعات مكتملة ستبقى الحصة جزئية ولن تُحذف نتائجها.',
                        )) {
                          await ref
                              .read(repositoryProvider)
                              .sessionStatus(widget.id, 'cancelled');
                          await ref.read(restProvider).stop();
                        }
                      }),
                      child: const Text('إلغاء الحصة'),
                    ),
                  ],
                ),
            ],
          ),
        ),
        if (ongoing)
          Text(
            '$finished مكتملة · ${exercises.length - finished} متبقية · ${focusText(session)}',
          ),
        if (ongoing &&
            [machineTemplate, pplTemplate].contains(session['templateId']))
          DetailFold(
            title: 'الإحماء ومرحلة التعلم',
            children: [
              Text(session['warmup'] as String? ?? warmupNote),
              Text(session['learning'] as String? ?? learningNote),
            ],
          ),
        if (ongoing && remaining > 0)
          Panel(
            child: Column(
              children: [
                Text(
                  'الراحة المتبقية',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: SizedBox(
                    width: 150,
                    height: 150,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        SizedBox.expand(
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(
                              end:
                                  (remaining /
                                          ((data.find(
                                                    'timer',
                                                  )?['durationSeconds']
                                                  as int?) ??
                                              remaining))
                                      .clamp(0, 1),
                            ),
                            duration: motionTime(context, 450),
                            builder: (c, value, _) => CircularProgressIndicator(
                              value: value,
                              strokeWidth: 5,
                              backgroundColor: Theme.of(c)
                                  .colorScheme
                                  .surfaceContainerHighest,
                            ),
                          ),
                        ),
                        Text(
                          durationText(remaining),
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'ناقص 15 ثانية',
                      onPressed: () => guard(
                        context,
                        () => ref.read(restProvider).adjust(-15),
                      ),
                      icon: const Icon(Icons.remove),
                    ),
                    IconButton(
                      tooltip: 'زيادة 15 ثانية',
                      onPressed: () => guard(
                        context,
                        () => ref.read(restProvider).adjust(15),
                      ),
                      icon: const Icon(Icons.add),
                    ),
                    TextButton(
                      onPressed: () =>
                          guard(context, () => ref.read(restProvider).stop()),
                      child: const Text('إيقاف / تخطي'),
                    ),
                    TextButton(
                      onPressed: () => guard(
                        context,
                        () => ref.read(restProvider).adjust(30),
                      ),
                      child: const Text('+30 ث'),
                    ),
                    TextButton(
                      onPressed: () => guard(
                        context,
                        () => timerPaused
                            ? ref.read(restProvider).resume()
                            : ref.read(restProvider).pause(),
                      ),
                      child: Text(
                        timerPaused ? 'استئناف الراحة' : 'إيقاف مؤقت',
                      ),
                    ),
                  ],
                ),
                Text(
                  Theme.of(context).platform == TargetPlatform.iOS
                      ? 'قد يكتم وضع التركيز صوت التنبيه.'
                      : 'تنبيه الخلفية قد يتأخر حسب قيود Android.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        if (session['status'] == 'paused')
          const Empty('الحصة متوقفة مؤقتًا. استأنفها لتسجيل المجموعات.'),
        if (ongoing && exercises.isNotEmpty) ...[
          Section(
            'التمرين ${exerciseIndex.clamp(0, exercises.length - 1) + 1} من ${exercises.length}',
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: exercises
                  .asMap()
                  .entries
                  .map(
                    (entry) => Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        label: Text(entry.value['name'] as String),
                        selected:
                            entry.key ==
                            exerciseIndex.clamp(0, exercises.length - 1),
                        onSelected: (_) {
                          HapticFeedback.selectionClick();
                          moveExercise(entry.key);
                        },
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        ],
        ...exercises
            .asMap()
            .entries
            .where(
              (entry) =>
                  !ongoing ||
                  entry.key == exerciseIndex.clamp(0, exercises.length - 1),
            )
            .map((entry) {
              final ex = entry.value;
              final sets = maps(ex['sets']);
              final history = data
                  .history(ex)
                  .where((s) => s['sessionId'] != widget.id)
                  .toList();
              final previous = history
                  .where(
                    (s) => s['sessionId'] == history.lastOrNull?['sessionId'],
                  )
                  .toList();
              return Panel(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        GestureDetector(
                          onTap: () => showExerciseDemo(context, ex),
                          child: ExerciseThumb(ex['id'] as String, size: 68),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            ex['name'] as String,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        IconButton(
                          tooltip: 'شرح الحركة',
                          onPressed: () => showExerciseDemo(context, ex),
                          icon: const Icon(Icons.play_circle_outline),
                        ),
                        if (canEdit)
                          PopupMenuButton<String>(
                            tooltip: 'خيارات التمرين',
                            onSelected: (choice) => guard(context, () async {
                              if (choice == 'skip') {
                                final v = await editForm(
                                  context,
                                  'تجاوز التمرين',
                                  [
                                    const FormFieldSpec(
                                      'reason',
                                      'السبب (اختياري)',
                                    ),
                                  ],
                                );
                                if (v == null) return;
                                await ref.read(repositoryProvider).change(
                                  widget.id,
                                  (s) {
                                    final target =
                                        (s['exercises'] as List)[entry.key];
                                    target['skipReason'] = v['reason'];
                                    for (final set in target['sets'] as List) {
                                      if (!hasConfirmed(
                                        Map<String, dynamic>.from(set as Map),
                                      )) {
                                        set['status'] = 'skipped';
                                      }
                                    }
                                  },
                                );
                              }
                              if (choice == 'edit') {
                                if (!context.mounted) return;
                                final v = await editTarget(context, ex);
                                if (v != null) {
                                  if (scope(v) != scope(ex) &&
                                      sets.any(
                                        (set) =>
                                            hasConfirmed(set) ||
                                            [
                                              'value',
                                              'right',
                                              'left',
                                            ].any((f) => set[f] != null),
                                      )) {
                                    throw const FormatException(
                                      'تم تسجيل أداء لهذا الجهاز؛ احتفظ به وأضف جهازًا آخر كتمرين جديد.',
                                    );
                                  }
                                  if (scope(v) != scope(ex)) {
                                    v.remove('plannedGrams');
                                    for (final set
                                        in (v['sets'] as List).cast<Json>()) {
                                      set['grams'] = null;
                                      set.remove('raw_grams');
                                      set.remove('raw_leftGrams');
                                      set.remove('leftGrams');
                                      set['loadRevision'] =
                                          (set['loadRevision'] as int? ?? 0) +
                                          1;
                                    }
                                  }
                                  await ref.read(repositoryProvider).change(
                                    widget.id,
                                    (s) {
                                      (s['exercises'] as List)[entry.key] = v;
                                    },
                                  );
                                }
                              }
                              if (choice == 'replace') {
                                if (!context.mounted) return;
                                final alternatives = List<String>.from(
                                  ex['alternatives'] as List? ?? [],
                                );
                                final replacement = await selectExercise(
                                  context,
                                  data,
                                  only: alternatives.isEmpty
                                      ? null
                                      : alternatives,
                                );
                                if (replacement == null) return;
                                await ref
                                    .read(repositoryProvider)
                                    .replaceExercise(
                                      widget.id,
                                      ex['id'] as String,
                                      replacement['id'] as String,
                                    );
                              }
                            }),
                            itemBuilder: (c) => const [
                              PopupMenuItem(
                                value: 'edit',
                                child: Text('تعديل هدف هذه الحصة'),
                              ),
                              PopupMenuItem(
                                value: 'replace',
                                child: Text('استبدال داخل الحصة'),
                              ),
                              PopupMenuItem(
                                value: 'skip',
                                child: Text('تجاوز مع سبب'),
                              ),
                            ],
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (ongoing &&
                        canEdit &&
                        (ex['alternatives'] as List? ?? []).isNotEmpty)
                      Wrap(
                        spacing: 5,
                        children: [
                          for (final reason in [
                            'الجهاز مشغول',
                            'الجهاز غير متوفر',
                          ])
                            TextButton(
                              onPressed: () =>
                                  guard(context, () => swap(ex, data)),
                              child: Text(reason),
                            ),
                        ],
                      ),
                    TextButton.icon(
                      onPressed: () => context.push('/exercise/${ex['id']}'),
                      icon: const Icon(Icons.menu_book_outlined),
                      label: const Text('شرح التمرين وسجله'),
                    ),
                    EquipmentSummary(ex),
                    if (ex['optional'] == true)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('التمرين الاختياري'),
                        subtitle: const Text(
                          'لا يدخل في نسبة إكمال اليوم الأساسي. فعّله بعد التعلم وبمقاومة يمكن التحكم بها.',
                        ),
                        value: ex['enabled'] == true,
                        onChanged: canEdit
                            ? (v) => guard(
                                context,
                                () => ref
                                    .read(repositoryProvider)
                                    .setOptional(widget.id, ex['id'], v),
                              )
                            : null,
                      ),
                    _ExerciseTargets(ex),
                    if ((ex['equipmentId'] as String? ?? '').isNotEmpty)
                      Text(
                        '${deviceName(ex)}${(ex['equipmentNotes'] as String? ?? '').isEmpty ? '' : ' · ${ex['equipmentNotes']}'}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    if (ex['skipReason'] != null)
                      Text('سبب التجاوز: ${ex['skipReason']}'),
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: const Text('كيف أسجل هذه المجموعة؟'),
                      children: [
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            '${loadHelp(ex)}\n1. نفّذ المجموعة ثم اكتب الأداء الفعلي.\n2. أكّد المجموعة${ex['mode'] == 'separate' ? ' لكل جهة بعد تنفيذها' : ''}.\n3. يبدأ مؤقت الراحة، ثم تابع المجموعة التالية.\nالعدات المتبقية (RIR): تقدير عدد العدات الإضافية التي كان يمكنك تنفيذها بتحكم. اتركها فارغة إن لم تعرف.',
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                    if (ongoing &&
                        !(ex['optional'] == true && ex['enabled'] != true))
                      LoadGuideCard(
                        exercise: ex,
                        sessionId: widget.id,
                        editable: canEdit,
                      ),
                    const SizedBox(height: 16),
                    if (ex['optional'] == true && ex['enabled'] != true)
                      const Text(
                        'الإضافة معطلة. يمكنك إكمال اليوم الأساسي دون أدائها.',
                      ),
                    ...sets.asMap().entries.map(
                      (row) => SetEditor(
                        key: ValueKey(
                          '${widget.id}_${row.value['id']}_${row.value['loadRevision'] ?? 0}',
                        ),
                        sessionId: widget.id,
                        exercise: ex,
                        set: row.value,
                        index: row.key,
                        editable: canEdit,
                        previous: row.key > 0 ? sets[row.key - 1] : null,
                        last: row.value['type'] == 'work'
                            ? previous.elementAtOrNull(
                                sets
                                    .take(row.key)
                                    .where((v) => v['type'] == 'work')
                                    .length,
                              )
                            : null,
                        onDelete: canEdit
                            ? () => guard(context, () async {
                                if (hasConfirmed(row.value) &&
                                    !await confirm(
                                      context,
                                      'حذف مجموعة مكتملة',
                                      'ستتغير إحصائيات الأداء والإنجازات.',
                                    )) {
                                  return;
                                }
                                final repository = ref.read(repositoryProvider);
                                final sessionId = widget.id;
                                late Json removed;
                                await repository.change(sessionId, (s) {
                                  final e = maps(s['exercises'])
                                      .firstWhere((e) => e['id'] == ex['id']);
                                  final all = e['sets'] as List;
                                  removed = all.removeAt(
                                    all.indexWhere(
                                      (v) => v['id'] == row.value['id'],
                                    ),
                                  );
                                  if (s['status'] == 'completed') {
                                    s['status'] = 'partial';
                                  }
                                });
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: const Text('حُذفت المجموعة'),
                                    action: SnackBarAction(
                                      label: 'تراجع',
                                      onPressed: () => guard(
                                        context,
                                        () => repository.change(sessionId, (s) {
                                          final e = maps(s['exercises'])
                                              .firstWhere(
                                                (e) => e['id'] == ex['id'],
                                              );
                                          final all = e['sets'] as List;
                                          if (!all.any(
                                            (v) => v['id'] == removed['id'],
                                          )) {
                                            all.insert(
                                              row.key.clamp(0, all.length),
                                              removed,
                                            );
                                          }
                                          if (session['status'] ==
                                                  'completed' &&
                                              requiredCompleted(s) ==
                                                  requiredTotal(s)) {
                                            s['status'] = 'completed';
                                          }
                                        }),
                                      ),
                                    ),
                                  ),
                                );
                              })
                            : null,
                      ),
                    ),
                    if (canEdit &&
                        (ex['optional'] != true || ex['enabled'] == true))
                      TextButton.icon(
                        onPressed: () =>
                            ref.read(repositoryProvider).change(widget.id, (s) {
                              ((s['exercises'] as List)[entry.key]['sets']
                                      as List)
                                  .add(Repository.newSet());
                              if (s['status'] == 'completed') {
                                s['status'] = 'partial';
                              }
                            }),
                        icon: const Icon(Icons.add),
                        label: const Text('إضافة مجموعة'),
                      ),
                  ],
                ),
              );
            }),
        if (ongoing && exercises.length > 1)
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: exerciseIndex <= 0
                      ? null
                      : () => moveExercise(exerciseIndex - 1),
                  icon: const Icon(Icons.chevron_right),
                  label: const Text('السابق'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: exerciseIndex >= exercises.length - 1
                      ? null
                      : () => moveExercise(exerciseIndex + 1),
                  icon: const Icon(Icons.chevron_left),
                  label: const Text('التمرين التالي'),
                ),
              ),
            ],
          ),
        if (canEdit)
          OutlinedButton.icon(
            onPressed: () => guard(context, () async {
              final ex = await selectExercise(context, data);
              if (ex == null) return;
              if (exercises.any((e) => e['id'] == ex['id'])) {
                throw const FormatException('التمرين موجود بالحصة.');
              }
              ex['sets'] = List.generate(
                ex['targetSets'] as int,
                (_) => Repository.newSet(),
              );
              await ref.read(repositoryProvider).change(widget.id, (s) {
                (s['exercises'] as List).add(ex);
                if (s['status'] == 'completed') s['status'] = 'partial';
              });
            }),
            icon: const Icon(Icons.add),
            label: const Text('إضافة تمرين للحصة'),
          ),
        if (!ongoing)
          TextButton(
            onPressed: () => guard(context, () async {
              final schedule = await showDialog<Json>(
                context: context,
                builder: (c) => SimpleDialog(
                  title: const Text('ربط بموعد مخطط'),
                  children: data
                      .of('schedule')
                      .where(
                        (p) => !data.sessions.any(
                          (s) =>
                              s['scheduleId'] == p['id'] &&
                              s['id'] != widget.id &&
                              s['status'] != 'cancelled',
                        ),
                      )
                      .map(
                        (p) => SimpleDialogOption(
                          onPressed: () => Navigator.pop(c, p),
                          child: Text(
                            '${p['name']} · ${displayDate(p['date'] as String)}',
                          ),
                        ),
                      )
                      .toList(),
                ),
              );
              if (schedule != null) {
                await ref
                    .read(repositoryProvider)
                    .change(widget.id, (s) => s['scheduleId'] = schedule['id']);
              }
            }),
            child: const Text('تعيين الموعد التدريبي المرتبط'),
          ),
      ],
    );
  });
}

class _ExerciseTargets extends StatelessWidget {
  final Json exercise;
  const _ExerciseTargets(this.exercise);
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final ex = exercise;
      final children = <Widget>[
        _GoalLabel('المجموعات', '${ex['targetSets']}'),
        _GoalLabel(
          ex['unit'] == 'seconds' ? 'الثواني' : 'العدات',
          '${ex['min']} إلى ${ex['max']}${ex['mode'] == 'separate' ? ' / جهة' : ''}',
        ),
        _GoalLabel('الراحة', '${restText(ex)} ث'),
      ];
      return MediaQuery.textScalerOf(context).scale(14) > 20 ||
              box.maxWidth < 250
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            )
          : Row(
              children: children
                  .map((child) => Expanded(child: child))
                  .toList(),
            );
    },
  );
}

class _GoalLabel extends StatelessWidget {
  final String title, value;
  const _GoalLabel(this.title, this.value);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      children: [
        Text(
          value,
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
        ),
        Text(title, style: Theme.of(context).textTheme.bodySmall),
      ],
    ),
  );
}

class SetEditor extends ConsumerStatefulWidget {
  final String sessionId;
  final Json exercise, set;
  final int index;
  final bool editable;
  final Json? previous, last;
  final VoidCallback? onDelete;
  const SetEditor({
    super.key,
    required this.sessionId,
    required this.exercise,
    required this.set,
    required this.index,
    required this.editable,
    this.previous,
    this.last,
    this.onDelete,
  });
  @override
  ConsumerState<SetEditor> createState() => _SetEditorState();
}

class _SetEditorState extends ConsumerState<SetEditor> {
  final fields = <String, TextEditingController>{};
  bool busy = false;
  String stamp = '';
  String type = 'work';
  bool pain = false, fatigue = false, poorForm = false;
  Future<void> pending = Future.value();
  @override
  void initState() {
    super.initState();
    type = widget.set['type'] as String;
    pain = widget.set['pain'] == true;
    fatigue = widget.set['fatigue'] == true;
    poorForm = widget.set['poorForm'] == true;
    for (final key in [
      'grams',
      'leftGrams',
      'value',
      'right',
      'left',
      'rir',
      'effort',
      'note',
    ]) {
      fields[key] = TextEditingController(
        text:
            widget.set['raw_$key'] as String? ??
            (['grams', 'leftGrams'].contains(key)
                ? widget.set[key] == null
                      ? ''
                      : kg(widget.set[key])
                : widget.set[key]?.toString() ?? ''),
      );
    }
  }

  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Json patch() => {
    'grams': grams(fields['grams']!.text),
    'leftGrams': grams(fields['leftGrams']!.text),
    'value': number(fields['value']!.text)?.toInt(),
    'right': number(fields['right']!.text)?.toInt(),
    'left': number(fields['left']!.text)?.toInt(),
    'rir': number(fields['rir']!.text)?.toInt(),
    'effort': fields['effort']!.text.trim(),
    'note': fields['note']!.text.trim(),
    'type': type,
    'pain': pain,
    'fatigue': fatigue,
    'poorForm': poorForm,
    for (final e in fields.entries) 'raw_${e.key}': e.value.text,
  };
  Future<void> persist() async {
    final value = patch();
    setState(() => stamp = 'جارٍ الحفظ…');
    final repository = ref.read(repositoryProvider);
    final next = pending
        .catchError((Object e) {})
        .then(
          (_) => repository.editSet(
            widget.sessionId,
            widget.exercise['id'] as String,
            widget.set['id'] as String,
            value,
          ),
        );
    pending = next;
    try {
      await next;
      if (mounted) setState(() => stamp = 'حُفظت المسودة');
    } catch (e) {
      if (mounted) {
        setState(() => stamp = 'تعذر الحفظ');
        message(context, e);
      }
    }
  }

  void copyFrom(Json source) {
    for (final key in [
      'grams',
      'leftGrams',
      'value',
      'right',
      'left',
      'rir',
      'effort',
      'note',
    ]) {
      fields[key]!.text = ['grams', 'leftGrams'].contains(key)
          ? (source[key] == null ? '' : kg(source[key]))
          : source[key]?.toString() ?? '';
    }
    persist();
  }

  void validateInput() {
    for (final key in ['value', 'right', 'left', 'rir']) {
      final text = fields[key]!.text;
      final n = number(text);
      if (text.isNotEmpty && (n == null || n % 1 != 0)) {
        throw const FormatException('العدات والثواني وRIR أعداد صحيحة.');
      }
    }
    if (['grams', 'leftGrams'].any(
      (k) => fields[k]!.text.isNotEmpty && grams(fields[k]!.text) == null,
    )) {
      throw const FormatException('الحمل غير صالح.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final ex = widget.exercise, set = widget.set;
    final done = set['status'] == 'completed';
    final enabled = widget.editable && !done;
    Widget input(String key, String label, {bool numeric = true}) => TextField(
      controller: fields[key],
      readOnly: !enabled,
      textDirection: numeric ? TextDirection.ltr : TextDirection.rtl,
      onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
      scrollPadding: const EdgeInsets.only(bottom: 76),
      keyboardType: numeric
          ? TextInputType.numberWithOptions(
              decimal: ['grams', 'leftGrams'].contains(key) || key == 'rir',
            )
          : TextInputType.text,
      textInputAction: numeric ? TextInputAction.next : TextInputAction.done,
      style: const TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
      decoration: InputDecoration(
        labelText: label,
        hintText: key == 'leftGrams'
            ? 'نفس وزن اليمين'
            : key == 'grams'
            ? 'لم يسجل وزن'
            : null,
        isDense: true,
      ),
      onChanged: (_) => persist(),
    );
    return AnimatedContainer(
      duration: motionTime(context, 220),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: done
              ? Theme.of(context).colorScheme.primary.withValues(alpha: .45)
              : Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'مجموعة ${widget.index + 1} · ${stateNames[set['status']]}${type == 'warmup' ? ' · إحماء' : ''}',
                  ),
                ),
                AnimatedSwitcher(
                  duration: motionTime(context, 240),
                  transitionBuilder: (child, a) =>
                      ScaleTransition(scale: a, child: child),
                  child: done
                      ? Icon(
                          Icons.check_circle,
                          key: const ValueKey('done'),
                          color: Theme.of(context).colorScheme.primary,
                        )
                      : const SizedBox(
                          width: 24,
                          height: 24,
                          key: ValueKey('draft'),
                        ),
                ),
                if (widget.onDelete != null)
                  IconButton(
                    tooltip: 'حذف المجموعة',
                    onPressed: busy ? null : widget.onDelete,
                    icon: const Icon(Icons.close, size: 20),
                  ),
              ],
            ),
            if (widget.last != null)
              Text(
                'آخر حصة: ${performance(widget.last!, ex)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (ex['load'] == 'body')
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('وزن الجسم'),
              )
            else
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: input(
                        'grams',
                        ex['mode'] == 'separate' && hasLoad(ex)
                            ? 'يمين · كجم'
                            : basisNames[ex['load']] ?? 'كجم',
                      ),
                    ),
                    IconButton(
                      tooltip: 'نقصان درجة وزن',
                      onPressed: enabled && ex['stepGrams'] != null
                          ? () {
                              fields['grams']!.text = kg(
                                ((grams(fields['grams']!.text) ?? 0) -
                                        (ex['stepGrams'] as int))
                                    .clamp(0, 2000000),
                              );
                              persist();
                            }
                          : null,
                      icon: const Icon(Icons.remove),
                    ),
                    IconButton(
                      tooltip: 'زيادة درجة وزن',
                      onPressed: enabled && ex['stepGrams'] != null
                          ? () {
                              fields['grams']!.text = kg(
                                ((grams(fields['grams']!.text) ?? 0) +
                                        (ex['stepGrams'] as int))
                                    .clamp(0, 2000000),
                              );
                              persist();
                            }
                          : null,
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
              ),
            if (ex['mode'] == 'separate' && hasLoad(ex))
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: input('leftGrams', 'يسار · كجم إذا اختلف الوزن'),
              ),
            if (ex['mode'] == 'separate')
              Row(
                children: [
                  Expanded(
                    child: input(
                      'right',
                      'يمين · ${ex['unit'] == 'seconds' ? 'ثوانٍ' : 'عدات'}',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: input(
                      'left',
                      'يسار · ${ex['unit'] == 'seconds' ? 'ثوانٍ' : 'عدات'}',
                    ),
                  ),
                ],
              )
            else
              input(
                'value',
                ex['unit'] == 'seconds' ? 'الثواني الفعلية' : 'العدات الفعلية',
              ),
            if (enabled) ...[
              if (ex['mode'] == 'separate') ...[
                Text(
                  confirmedSides(set).isEmpty
                      ? 'أكّد كل جهة بعد أدائها'
                      : 'المؤكد: ${confirmedSides(set).map((s) => s == 'right' ? 'يمين' : 'يسار').join('، ')}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final side in ['right', 'left'])
                      TextButton(
                        onPressed: busy || confirmedSides(set).contains(side)
                            ? null
                            : () => guard(context, () async {
                                final raw = fields[side]!.text;
                                final n = number(raw);
                                if (n == null || n <= 0 || n % 1 != 0) {
                                  throw const FormatException(
                                    'أدخل عددًا صحيحًا موجبًا للجهة.',
                                  );
                                }
                                await pending;
                                await ref
                                    .read(repositoryProvider)
                                    .completeSide(
                                      widget.sessionId,
                                      ex['id'] as String,
                                      set['id'] as String,
                                      side,
                                      patch(),
                                    );
                                if (confirmedSides(set).isNotEmpty && mounted) {
                                  await ref
                                      .read(restProvider)
                                      .afterSet(ex['rest'] as int);
                                }
                              }),
                        child: Text(
                          side == 'right' ? 'تأكيد اليمين' : 'تأكيد اليسار',
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  if (widget.previous != null)
                    TextButton(
                      onPressed: () => copyFrom(widget.previous!),
                      child: const Text('نسخ السابقة'),
                    ),
                  if (widget.last != null)
                    TextButton(
                      onPressed: () => copyFrom(widget.last!),
                      child: const Text('نسخ آخر حصة'),
                    ),
                ],
              ),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text(
                  'تفاصيل اختيارية',
                  style: TextStyle(fontSize: 13),
                ),
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: type,
                    decoration: const InputDecoration(
                      labelText: 'نوع المجموعة',
                    ),
                    items: const [
                      DropdownMenuItem(value: 'work', child: Text('عمل')),
                      DropdownMenuItem(value: 'warmup', child: Text('إحماء')),
                    ],
                    onChanged: (v) {
                      setState(() => type = v!);
                      persist();
                    },
                  ),
                  const SizedBox(height: 12),
                  ex['unit'] == 'seconds'
                      ? input(
                          'effort',
                          'الجهد: سهل / متوسط / صعب',
                          numeric: false,
                        )
                      : input('rir', 'RIR · عدات متبقية (0–10)'),
                  const SizedBox(height: 12),
                  input('note', 'ملاحظة قصيرة', numeric: false),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('إجهاد شديد'),
                    value: fatigue,
                    onChanged: (v) {
                      setState(() => fatigue = v!);
                      persist();
                    },
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('تعذّر ضبط الحركة'),
                    value: poorForm,
                    onChanged: (v) {
                      setState(() => poorForm = v!);
                      persist();
                    },
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('ألم حاد أو دوخة'),
                    value: pain,
                    onChanged: (v) {
                      setState(() => pain = v!);
                      persist();
                    },
                  ),
                ],
              ),
              if (pain)
                const Text(
                  'توقف عن التمرين واطلب المساعدة المناسبة؛ لا توجد توصية لزيادة الحمل.',
                ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: AsyncButton(
                  label: 'تأكيد الإتمام',
                  onPressed: () async {
                    setState(() => busy = true);
                    try {
                      validateInput();
                      await pending;
                      await ref
                          .read(repositoryProvider)
                          .editSet(
                            widget.sessionId,
                            ex['id'] as String,
                            set['id'] as String,
                            patch(),
                            complete: true,
                          );
                      if (!context.mounted) return;
                      if (Theme.of(context).platform == TargetPlatform.iOS) {
                        HapticFeedback.lightImpact();
                      } else {
                        HapticFeedback.mediumImpact();
                      }
                      await ref.read(restProvider).afterSet(ex['rest'] as int);
                    } finally {
                      if (mounted) setState(() => busy = false);
                    }
                  },
                ),
              ),
              if (stamp.isNotEmpty)
                Text(stamp, style: Theme.of(context).textTheme.bodySmall),
            ],
            if (hasConfirmed(set) && widget.editable)
              TextButton(
                onPressed: () => guard(context, () async {
                  await ref
                      .read(repositoryProvider)
                      .editSet(
                        widget.sessionId,
                        ex['id'] as String,
                        set['id'] as String,
                        {},
                        complete: false,
                      );
                  await ref.read(repositoryProvider).change(widget.sessionId, (
                    s,
                  ) {
                    if (s['status'] == 'completed') s['status'] = 'partial';
                  });
                  await ref.read(restProvider).stop();
                }),
                child: const Text('التراجع عن الإتمام'),
              ),
          ],
        ),
      ),
    );
  }
}
