import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import '../core/load_guide.dart';
import '../core/model.dart';
import 'common.dart';
import 'home.dart';
import 'visuals.dart';

String loadHelp(Json e) => switch (e['load']) {
  'machine' => 'اكتب الوزن الظاهر على رصّة الجهاز بالكيلوجرام، مثل 20. اسم الجهاز يحدد سجل المقارنة فقط.',
  'perHand' => 'اكتب وزن دامبل واحد بالكيلوجرام، وليس مجموع الدامبلين.',
  'total' =>
    'اكتب الوزن الكلي بالكيلوجرام، شاملًا البار والأقراص عند استخدامها.',
  'added' => 'اكتب الوزن الإضافي فقط بالكيلوجرام؛ لا تضف وزن جسمك.',
  'assistance' => 'اكتب المساعدة بالكيلوجرام. رقم أكبر يعني مساعدة أكثر؛ لا تطبق عليه زيادة آلية.',
  _ => 'سجّل العدات أو الثواني الفعلية؛ هذا التمرين بوزن الجسم.',
};

class LoadGuideCard extends ConsumerWidget {
  final Json exercise;
  final String? sessionId;
  final bool editable;
  const LoadGuideCard({
    super.key,
    required this.exercise,
    this.sessionId,
    this.editable = true,
  });

  Future<void> configure(BuildContext context, WidgetRef ref) async {
    final data = await ref.read(repositoryProvider).read();
    final plan = data.find(loadPlanId(exercise));
    final guide = loadGuidance(
      exercise,
      data.sessions,
      plan: plan,
      now: data.now(),
    );
    if (!context.mounted) return;
    final values = await editForm(
      context,
      'إعداد حمل ${deviceName(exercise)}',
      [
        FormFieldSpec(
          'weight',
          'وزن البداية (كجم)',
          initial: (plan?['grams'] ?? guide.startingGrams) == null
              ? ''
              : kg(plan?['grams'] ?? guide.startingGrams),
          numeric: true,
          required: true,
        ),
        FormFieldSpec(
          'step',
          'أصغر زيادة متاحة (كجم)',
          initial: (plan?['stepGrams'] ?? exercise['stepGrams']) == null
              ? ''
              : kg(plan?['stepGrams'] ?? exercise['stepGrams']),
          numeric: true,
          required: true,
        ),
        FormFieldSpec(
          'maximum',
          'أقصى حمل متاح (اختياري، كجم)',
          initial: plan?['maxGrams'] == null ? '' : kg(plan!['maxGrams']),
          numeric: true,
        ),
      ],
      save: 'مراجعة الحمل',
    );
    if (values == null || !context.mounted) return;
    final weight = grams(values['weight'] as String);
    final step = grams(values['step'] as String);
    final maximum = grams(values['maximum'] as String);
    if (weight == null ||
        weight <= 0 ||
        step == null ||
        step <= 0 ||
        step > 100000 ||
        weight > 2000000 ||
        (maximum != null && maximum < weight)) {
      throw const FormatException(
        'أدخل وزنًا موجبًا وزيادة موجبة لا تتجاوز 100 كجم، وحدًا لا يقل عن وزن البداية.',
      );
    }
    if (!await confirm(
      context,
      'حفظ ${kg(weight)} كجم',
      '${loadHelp(exercise)}\n\n${sessionId == null ? 'يُحفظ للحصص القادمة.' : 'يُملأ في مجموعات العمل التي لم تدخل أداءها فقط، ويُحفظ للحصص القادمة.'} ستبقى النتائج والمسودات التي كتبتها كما هي.',
      action: 'اعتماد الحمل',
    )) {
      return;
    }
    final count = await ref
        .read(repositoryProvider)
        .saveLoad(
          exercise,
          weight,
          step,
          maximum: maximum,
          sessionId: sessionId,
        );
    if (context.mounted) {
      message(
        context,
        sessionId == null
            ? 'حُفظ الحمل لهذا التمرين والجهاز.'
            : 'حُفظ الحمل وطُبق على $count مجموعات غير مدخلة.',
      );
    }
  }

  Future<void> accept(
    BuildContext context,
    WidgetRef ref,
    LoadGuide guide,
    Json? plan,
  ) async {
    var ready = false, technique = false;
    final approved = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, state) => AlertDialog(
          title: Text('اعتماد ${kg(guide.candidateGrams)} كجم'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'من ${kg(guide.previousGrams)} إلى ${kg(guide.candidateGrams)} كجم\n${guide.detail}',
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('الحركة متحكم بها وبمدى مناسب'),
                  value: technique,
                  onChanged: (v) => state(() => technique = v!),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('متعافٍ ولا أشعر بألم أو دوخة'),
                  value: ready,
                  onChanged: (v) => state(() => ready = v!),
                ),
                const Text(
                  'القبول يجهّز مسودة فقط. سجّل الوزن والأداء اللذين نفذتهما فعلًا.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('لاحقًا'),
            ),
            FilledButton(
              onPressed: ready && technique
                  ? () => Navigator.pop(c, true)
                  : null,
              child: const Text('اعتماد الاقتراح'),
            ),
          ],
        ),
      ),
    );
    if (approved != true) return;
    await ref
        .read(repositoryProvider)
        .saveLoad(
          exercise,
          guide.candidateGrams!,
          plan?['stepGrams'] as int? ?? exercise['stepGrams'] as int,
          maximum: plan?['maxGrams'] as int?,
          sessionId: sessionId,
          recommended: true,
          expectedSources: guide.sessionIds,
          ready: ready,
          technique: technique,
        );
    if (context.mounted) {
      message(context, 'اعتمد الحمل؛ لن يتكرر تغييره من الحصص نفسها.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(dataProvider).value;
    if (data == null) return const SizedBox.shrink();
    final plan = data.find(loadPlanId(exercise));
    final guide = loadGuidance(
      exercise,
      data.sessions,
      plan: plan,
      now: data.now(),
    );
    final supported = hasLoad(exercise) && exercise['unit'] == 'reps';
    final recovery =
        data.find('daily_${dateKey(data.now())}')?['recovery'] == true;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primary.withValues(alpha: .065),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: Theme.of(context).colorScheme.primary.withValues(alpha: .17),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                guide.kind == 'reduce'
                    ? Icons.trending_down_rounded
                    : guide.isChange
                    ? Icons.trending_up_rounded
                    : Icons.tune_rounded,
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  guide.title,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              if (supported && editable)
                IconButton(
                  tooltip: 'إعداد الحمل بالكيلوجرام',
                  onPressed: () =>
                      guard(context, () => configure(context, ref)),
                  icon: const Icon(Icons.settings_outlined, size: 21),
                ),
            ],
          ),
          if (supported)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                guide.candidateGrams != null
                    ? 'من ${kg(guide.previousGrams)} إلى ${kg(guide.candidateGrams)} كجم'
                    : guide.startingGrams == null
                    ? 'حدد حمل البداية'
                    : '${kg(guide.startingGrams)} كجم',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          Text(
            '${deviceName(exercise)} · ${basisNames[exercise['load']]}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Text(guide.detail),
          if (guide.isChange && editable && !recovery)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: AsyncButton(
                label: 'راجع الحمل المقترح',
                icon: guide.kind == 'reduce'
                    ? Icons.trending_down
                    : Icons.trending_up,
                onPressed: () => accept(context, ref, guide, plan),
              ),
            ),
          if (recovery)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('اليوم للتعافي؛ اقتراحات تغيير الحمل مؤجلة.'),
            ),
          if (supported && editable && plan == null && guide.kind != 'blocked')
            TextButton(
              onPressed: () => guard(context, () => configure(context, ref)),
              child: const Text('ضبط وزن البداية والزيادة'),
            ),
        ],
      ),
    );
  }
}

class LoadPlansScreen extends ConsumerWidget {
  const LoadPlansScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => dataView(ref, (data) {
    final variants = <String, Json>{};
    for (final d in data.days) {
      for (final e in maps(d['exercises'])) {
        variants[scope(e)] = e;
      }
    }
    for (final e in data.of('exercise').where((e) => e['archived'] != true)) {
      variants.putIfAbsent(scope(e), () => e);
    }
    for (final s in data.sessions) {
      for (final e in maps(s['exercises'])) {
        variants.putIfAbsent(scope(e), () => e);
      }
    }
    final exercises = variants.values
        .where((e) => hasLoad(e) && e['unit'] == 'reps')
        .toList();
    return PageList(
      title: 'أحمالي',
      children: [
        const Text(
          'بالكيلوجرام، لكل تمرين وجهاز. تتجدد المراجعة بعد كل حصة محفوظة؛ الزيادة تحتاج قبولك.',
        ),
        for (final e in exercises)
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ExerciseThumb(e['id'] as String, size: 48),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        e['name'] as String,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                LoadGuideCard(key: ValueKey(scope(e)), exercise: e),
              ],
            ),
          ),
      ],
    );
  });
}
