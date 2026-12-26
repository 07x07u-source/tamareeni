import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:timezone/timezone.dart' as tz;
import 'package:url_launcher/url_launcher.dart';

import '../app/providers.dart';
import '../core/model.dart';
import '../data/repository.dart';
import '../features/music/music_model.dart';
import '../features/nutrition/nutrition_model.dart';
import '../features/nutrition/nutrition_repository.dart';
import '../features/nutrition/nutrition_schedule.dart';
import '../features/video/video_catalog.dart';
import '../features/video/video_session.dart';
import 'common.dart';
import 'editorial.dart';
import 'home.dart';

const nutrientNames = {
  'kcal': 'سعرة',
  'protein_g': 'بروتين',
  'carbs_g': 'كربوهيدرات',
  'fat_g': 'دهون',
  'fiber_g': 'ألياف',
};
const mealIcons = {
  'breakfast': Icons.egg_alt_outlined,
  'home_shake': Icons.blender_outlined,
  'lunch': Icons.rice_bowl_outlined,
  'fruit_snack': Icons.apple_outlined,
  'dinner': Icons.dinner_dining_outlined,
};
String nTime(String time, AppData data) {
  if (nutritionSettings(data)['hour24'] != false) return shown(time);
  final m = clockMinutes(time);
  return shown(
    '${m ~/ 60 % 12 == 0 ? 12 : m ~/ 60 % 12}:${(m % 60).toString().padLeft(2, '0')} ${m < 720 ? 'ص' : 'م'}',
  );
}

Future<void> nutritionRefresh(WidgetRef ref) =>
    ref.read(nutritionServiceProvider).refresh();
String notificationLocalTime(Json event, Json meal, AppData data) {
  final at = tz.TZDateTime.fromMillisecondsSinceEpoch(
    tz.getLocation(meal['zone']),
    event['atUtc'],
  );
  return '${displayDate(dateKey(at))} · ${nTime(clockText(at.hour * 60 + at.minute), data)}';
}

Widget nutritionLink(
  BuildContext c,
  String title,
  String subtitle,
  IconData icon,
  String path,
) => ListTile(
  contentPadding: EdgeInsets.zero,
  leading: Icon(icon),
  title: Text(title),
  subtitle: subtitle.isEmpty ? null : Text(subtitle),
  trailing: const Icon(Icons.chevron_left_rounded),
  onTap: () => c.push(path),
);

class NutritionTotals extends StatelessWidget {
  final Nutrients actual;
  final Nutrients? planned;
  const NutritionTotals(this.actual, {super.key, this.planned});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (c, box) {
      final columns = MediaQuery.textScalerOf(c).scale(12) > 17 ? 2 : 3;
      final cell = (box.maxWidth - 12 * (columns - 1)) / columns;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                shown(
                  '${actual.unknown.contains('kcal') ? '≥ ' : ''}${actual['kcal'].format(0)}',
                ),
                style: const TextStyle(
                  fontSize: 38,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                ),
              ),
              Text(
                planned == null
                    ? 'سعرة'
                    : shown('سعرة من ${planned!['kcal'].format(0)} مخططة'),
                style: Theme.of(c).textTheme.bodySmall,
              ),
            ],
          ),
          if (planned != null &&
              !planned!.unknown.contains('kcal') &&
              !actual.unknown.contains('kcal') &&
              planned!['kcal'].value > 0)
            Text(
              'المتبقي · ${(planned!['kcal'].value - actual['kcal'].value).clamp(0, double.infinity).round()} سعرة',
              style: TextStyle(
                color: Theme.of(c).brightness == Brightness.light
                    ? const Color(0xff974400)
                    : const Color(0xffffb477),
              ),
            ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final k in ['protein_g', 'carbs_g', 'fat_g'])
                SizedBox(
                  width: cell,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        shown(
                          '${actual.unknown.contains(k) ? '≥ ' : ''}${actual[k].format(1)}',
                        ),
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          height: 1.3,
                        ),
                      ),
                      Text(
                        '${nutrientNames[k]} (غ)',
                        style: Theme.of(c).textTheme.bodySmall,
                      ),
                      if (planned != null)
                        Text(
                          shown('هدف ${planned![k].format(1)}'),
                          style: Theme.of(c).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      );
    },
  );
}

class TodayNutritionCard extends ConsumerWidget {
  final AppData data;
  const TodayNutritionCard(this.data, {super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final date = dateKey(nutritionNow(data));
    final meals = mealsFor(data, date);
    final logs = data.of('nutrition_intake');
    final pending = meals
        .where((m) => !['full', 'skipped'].contains(mealStatus(m, logs)))
        .toList();
    final next = pending.isEmpty ? null : pending.first;
    final prefs = nutritionSettings(data);
    final water =
        (prefs['waterTargetMl'] as int? ?? 0) +
        (prefs['useTrainingExtra'] == true && nutritionTrainingDay(data, date)
            ? prefs['trainingExtraMl'] as int
            : 0);
    final remaining = (water - fluidTotal(data, date, drink: 'water').value)
        .clamp(0, water)
        .round();
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Section(
            'تغذيتك اليوم',
            action: TextButton(
              onPressed: () => context.go('/nutrition'),
              child: const Text('عرض اليوم'),
            ),
          ),
          const SizedBox(height: 8),
          NutritionTotals(
            actualNutrition(data, date),
            planned: sumNutrition(
              meals.map((m) => Map<String, dynamic>.from(m['snapshot'] as Map)),
            ),
          ),
          if (water > 0) Text('الماء المتبقي · $remaining مل'),
          if (next != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(mealIcons[next['slot']]),
              title: Text((next['snapshot'] as Map)['name']),
              subtitle: Text(
                '${nTime(next['time'], data)} · ${mealStatusNames[mealStatus(next, logs)]}',
              ),
              onTap: () => context.push('/nutrition/meal/${next['id']}'),
            ),
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: () => context.push('/nutrition/library'),
                icon: const Icon(Icons.add_rounded),
                label: const Text('سجّل أكلًا'),
              ),
              TextButton.icon(
                onPressed: () => context.push('/nutrition/water'),
                icon: const Icon(Icons.water_drop_outlined),
                label: Text(
                  shown(
                    '${fluidTotal(data, date, drink: 'water').format(0)} مل ماء',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class NutritionScreen extends ConsumerStatefulWidget {
  const NutritionScreen({super.key});
  @override
  ConsumerState<NutritionScreen> createState() => _NutritionScreenState();
}

class _NutritionScreenState extends ConsumerState<NutritionScreen> {
  String? selected;
  Future<void> select(String date) async {
    await ref.read(nutritionRepositoryProvider).ensureDay(date);
    if (mounted) setState(() => selected = date);
  }

  @override
  Widget build(BuildContext context) => dataView(ref, (data) {
    ref.watch(calendarPulseProvider);
    final date = selected ?? dateKey(nutritionNow(data));
    final meals = mealsFor(data, date);
    if (meals.isEmpty) {
      unawaited(ref.read(nutritionRepositoryProvider).ensureDay(date));
    }
    final actual = actualNutrition(data, date);
    final planned = sumNutrition(
      meals
          .where((m) => m['skipped'] != true)
          .map((m) => Map<String, dynamic>.from(m['snapshot'] as Map)),
    );
    final drafts = data.of('nutrition_draft');
    return PageList(
      title: 'تغذيتي',
      actions: [
        IconButton(
          tooltip: 'إعدادات التغذية والتذكيرات',
          onPressed: () => context.push('/nutrition/settings'),
          icon: const Icon(Icons.tune_rounded),
        ),
      ],
      children: [
        const EditorialBanner('nutrition', height: 148),
        Row(
          children: [
            IconButton(
              tooltip: 'اليوم السابق',
              onPressed: () => select(
                dateKey(DateTime.parse(date).subtract(const Duration(days: 1))),
              ),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
            Expanded(
              child: TextButton(
                onPressed: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: DateTime.parse(date),
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (d != null) await select(dateKey(d));
                },
                child: Text(displayDate(date)),
              ),
            ),
            IconButton(
              tooltip: 'اليوم التالي',
              onPressed: () => select(
                dateKey(DateTime.parse(date).add(const Duration(days: 1))),
              ),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
          ],
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                nutritionTrainingDay(data, date)
                    ? 'يوم تدريب · تغذية تدعم حصتك'
                    : 'يوم راحة · استمر على خطتك',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
              NutritionTotals(actual, planned: planned),
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: planned['kcal'] > Q.zero
                    ? (actual['kcal'].value / planned['kcal'].value).clamp(0, 1)
                    : 0,
                borderRadius: BorderRadius.circular(9),
                minHeight: 7,
              ),
              const SizedBox(height: 8),
              Text(
                actual.complete
                    ? 'المسجل فعلًا مقابل الخطة'
                    : 'إجمالي جزئي: توجد قيم غذائية غير معروفة',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: () => context.push('/nutrition/library?date=$date'),
              icon: const Icon(Icons.add_rounded),
              label: const Text('تسجيل أكل'),
            ),
            OutlinedButton.icon(
              onPressed: () => context.push('/nutrition/water?date=$date'),
              icon: const Icon(Icons.water_drop_outlined),
              label: const Text('الماء والمكملات'),
            ),
          ],
        ),
        if (drafts.isNotEmpty)
          Panel(
            child: nutritionLink(
              context,
              'لديك تسجيل لم يكتمل',
              'استعد المسودة من الوجبة أو مكتبة الوصفات',
              Icons.edit_note_rounded,
              drafts.first['occurrenceId'] == null
                  ? '/nutrition/library'
                  : '/nutrition/meal/${drafts.first['occurrenceId']}',
            ),
          ),
        const Section('وجباتك'),
        for (final meal in meals) _MealCard(meal: meal, data: data),
        if (nutritionFor(data, 'nutrition_intake', date).isNotEmpty)
          Panel(
            child: Column(
              children: [
                const Section('ما سجلته فعلًا'),
                for (final intake in nutritionFor(
                  data,
                  'nutrition_intake',
                  date,
                ))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.check_circle_outline_rounded),
                    title: Text((intake['snapshot'] as Map)['name']),
                    subtitle: Text(
                      shown(
                        '${(intake['snapshot'] as Map)['display']['kcal']} سعرة · ${intake['note'] ?? ''}',
                      ),
                    ),
                    onTap: () => showNutritionLog(
                      context,
                      ref,
                      data,
                      snapshot: Map<String, dynamic>.from(
                        intake['snapshot'] as Map,
                      ),
                      editing: intake,
                      date: date,
                    ),
                  ),
              ],
            ),
          ),
        Panel(
          child: Column(
            children: [
              nutritionLink(
                context,
                'الأسبوع والوصفات',
                'بدّل الوجبات، انسخ يومًا وعدّل خطتك',
                Icons.calendar_view_week_outlined,
                '/nutrition/week',
              ),
              nutritionLink(
                context,
                'قائمة المشتريات',
                'من الوجبات المختارة لهذا الأسبوع',
                Icons.shopping_basket_outlined,
                '/nutrition/shopping',
              ),
              nutritionLink(
                context,
                'مراجعة التغذية والوزن',
                'من تسجيلاتك الفعلية فقط',
                Icons.monitor_weight_outlined,
                '/nutrition/review',
              ),
            ],
          ),
        ),
      ],
    );
  });
}

class _MealCard extends ConsumerWidget {
  final Json meal;
  final AppData data;
  const _MealCard({required this.meal, required this.data});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = mealStatus(meal, data.of('nutrition_intake'));
    final snapshot = meal['snapshot'] as Map;
    final remaining =
        (meal['atUtc'] as int) - DateTime.now().millisecondsSinceEpoch;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (recipePhoto(snapshot) != null)
                EditorialPhoto(
                  recipePhoto(snapshot)!,
                  width: 64,
                  height: 64,
                  radius: 18,
                )
              else
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary
                        .withValues(alpha: .1),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Icon(mealIcons[meal['slot']], size: 28),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      mealNames[meal['slot']] ?? 'وجبة',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    Text(
                      snapshot['name'],
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
              if (status == 'full')
                const Icon(Icons.check_circle_rounded, color: lime),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(nTime(meal['time'], data)),
              Text(mealStatusNames[status]!),
              Text(
                shown(
                  '${snapshot['display']['kcal']} سعرة · ${snapshot['display']['protein_g']} غ بروتين',
                ),
              ),
            ],
          ),
          if (remaining > 0 && remaining < 24 * 3600000 && status == 'planned')
            Text(
              shown(
                'بعد ${remaining ~/ 3600000} س ${(remaining % 3600000) ~/ 60000} د',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () =>
                      context.push('/nutrition/meal/${meal['id']}'),
                  child: const Text('الكميات وطريقة التحضير'),
                ),
              ),
              if (status != 'full' && status != 'skipped')
                IconButton(
                  tooltip: status == 'partial'
                      ? 'تسجيل المتبقي'
                      : 'تسجيل الوجبة',
                  onPressed: () =>
                      showNutritionLog(context, ref, data, occurrence: meal),
                  icon: const Icon(Icons.add_circle_outline_rounded),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> showNutritionLog(
  BuildContext context,
  WidgetRef ref,
  AppData data, {
  Json? occurrence,
  Json? snapshot,
  Json? editing,
  String? date,
}) async {
  final nutrition = ref.read(nutritionRepositoryProvider),
      service = ref.read(nutritionServiceProvider);
  final value = await showDialog<String>(
    context: context,
    builder: (c) => NutritionLogDialog(
      occurrence: occurrence,
      snapshot: snapshot,
      editing: editing,
      date: date,
    ),
  );
  if (value != null && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('تم حفظ التسجيل'),
        action: SnackBarAction(
          label: 'تراجع',
          onPressed: () => guard(context, () async {
            if (editing == null) {
              await nutrition.deleteIntake(value);
            } else {
              await nutrition.logMeal(
                operationId: value,
                editingId: value,
                expectedRevision: (editing['revision'] as int? ?? 1) + 1,
                occurrenceId: editing['occurrenceId'],
                snapshot: Map<String, dynamic>.from(editing['snapshot'] as Map),
                servings: Q.parse(editing['servings']),
                mixingWater: editing['mixingWaterMl'] == null
                    ? null
                    : Q.parse(editing['mixingWaterMl']),
                note: editing['note'] ?? '',
                atUtc: editing['atUtc'],
              );
            }
            await service.refresh();
          }),
        ),
      ),
    );
  }
}

class NutritionLogDialog extends ConsumerStatefulWidget {
  final Json? occurrence, snapshot, editing;
  final String? date;
  const NutritionLogDialog({
    super.key,
    this.occurrence,
    this.snapshot,
    this.editing,
    this.date,
  });
  @override
  ConsumerState<NutritionLogDialog> createState() => _NutritionLogDialogState();
}

class _NutritionLogDialogState extends ConsumerState<NutritionLogDialog> {
  late Json base;
  late String operation, draftId;
  late Q expected;
  late Map<String, TextEditingController> lines;
  late TextEditingController fraction, mix, note;
  bool busy = false, ready = false;
  String? error;
  String localTime = '';
  Future<void> draftWrites = Future.value();
  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load() async {
    final data = await ref.read(repositoryProvider).read();
    final meal = widget.occurrence;
    expected = consumedServings(meal?['id'] ?? '', data.of('nutrition_intake'));
    base = copy(
      widget.snapshot ?? Map<String, dynamic>.from(meal!['snapshot'] as Map),
    );
    draftId = 'n_draft_${widget.editing?['id'] ?? meal?['id'] ?? base['id']}';
    final draft = data.find(draftId);
    operation = draft?['operationId'] ?? 'n_intake_${ids.v4()}';
    final amount = widget.editing == null
        ? (Q.one - expected > Q.zero ? Q.one - expected : Q.one)
        : Q.parse(widget.editing!['servings']);
    fraction = TextEditingController(
      text: draft?['fraction'] ?? amount.decimal,
    );
    mix = TextEditingController(
      text: draft?['mix'] ?? widget.editing?['mixingWaterMl'] ?? '',
    );
    note = TextEditingController(
      text: draft?['note'] ?? widget.editing?['note'] ?? '',
    );
    final initial = widget.editing != null ? base : scaleSnapshot(base, amount);
    lines = {
      for (final l in maps(initial['ingredients']))
        l['id']: TextEditingController(
          text: (draft?['lines'] as Map?)?[l['id']] ?? l['quantity'] ?? '',
        ),
    };
    for (final controller in [...lines.values, fraction, mix, note]) {
      controller.addListener(saveDraft);
    }
    if (mounted) setState(() => ready = true);
  }

  void saveDraft() {
    if (!ready || busy) return;
    final repo = ref.read(repositoryProvider);
    final draft = {
      'id': draftId,
      'operationId': operation,
      'occurrenceId': widget.occurrence?['id'],
      'snapshotId': base['id'],
      'fraction': fraction.text,
      'mix': mix.text,
      'note': note.text,
      'lines': {for (final e in lines.entries) e.key: e.value.text},
    };
    draftWrites = draftWrites.then((_) => repo.put('nutrition_draft', draft));
    if (mounted) setState(() {});
  }

  Json current() => scaleSnapshot(
    base,
    Q.one,
    overrides: {for (final e in lines.entries) e.key: Q.input(e.value.text)},
  );
  @override
  void dispose() {
    if (ready) {
      for (final c in [...lines.values, fraction, mix, note]) {
        c.removeListener(saveDraft);
        c.dispose();
      }
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) return const AlertDialog(content: LinearProgressIndicator());
    final totals = Nutrients.fromSnapshot(current());
    return AlertDialog(
      title: Text(
        widget.editing == null ? 'ماذا أكلت بالفعل؟' : 'تصحيح التسجيل الموجود',
      ),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                base['name'],
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (widget.occurrence != null)
                Text(shown('المسجل من الوجبة: ${expected.format(2)} حصة')),
              if (widget.editing == null)
                Wrap(
                  spacing: 8,
                  children: [
                    for (final amount in ['0.25', '0.5', '1'])
                      ActionChip(
                        label: Text(
                          amount == '1'
                              ? 'حصة كاملة'
                              : amount == '0.5'
                              ? 'نصف حصة'
                              : 'ربع حصة',
                        ),
                        onPressed: busy
                            ? null
                            : () {
                                fraction.text = amount;
                                final changed = scaleSnapshot(
                                  base,
                                  Q.parse(amount),
                                );
                                for (final l in maps(changed['ingredients'])) {
                                  lines[l['id']]!.text = l['quantity'] ?? '';
                                }
                              },
                      ),
                  ],
                ),
              TextField(
                controller: fraction,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'الحصة المسجلة (1 = حصة كاملة)',
                ),
                onChanged: widget.editing != null
                    ? null
                    : (s) {
                        final q = Q.input(s);
                        if (q != null && q > Q.zero) {
                          for (final l in maps(
                            scaleSnapshot(base, q)['ingredients'],
                          )) {
                            lines[l['id']]!.text = l['quantity'] ?? '';
                          }
                        }
                      },
              ),
              const SizedBox(height: 14),
              for (final l in maps(base['ingredients']))
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: TextField(
                    controller: lines[l['id']],
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText:
                          '${(l['food'] as Map)['name']} · ${l['unit'] == 'g' ? 'غ' : 'مل'}',
                      helperText: foodStateLabel((l['food'] as Map)['state']),
                    ),
                  ),
                ),
              NutritionTotals(totals),
              const SizedBox(height: 14),
              if (base['mixingWaterOptional'] == true ||
                  base['requiresMixConfirmation'] == true) ...[
                TextField(
                  controller: mix,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'ماء الخلط الذي شربته فعلًا (مل)',
                    helperText: 'اتركه فارغًا إذا لم تضف ماءً. الحليب محسوب من المكونات.',
                  ),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: note,
                decoration: const InputDecoration(labelText: 'ملاحظة اختيارية'),
              ),
              TextButton.icon(
                onPressed: () async {
                  final t = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay.now(),
                  );
                  if (t != null) {
                    setState(
                      () => localTime =
                          '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}',
                    );
                  }
                },
                icon: const Icon(Icons.schedule),
                label: Text(
                  localTime.isEmpty ? 'الآن · تغيير وقت الأكل' : localTime,
                ),
              ),
              if (widget.date != null && widget.date != dateKey(DateTime.now()))
                const Text(
                  'سيُحفظ في اليوم المحدد كتسجيل أو تصحيح سابق. راجع التاريخ قبل الحفظ.',
                ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        if (widget.editing != null)
          TextButton(
            onPressed: busy
                ? null
                : () => guard(context, () async {
                    final n = ref.read(nutritionRepositoryProvider),
                        service = ref.read(nutritionServiceProvider),
                        repo = ref.read(repositoryProvider);
                    final messenger = ScaffoldMessenger.of(context);
                    final id = widget.editing!['id'] as String;
                    setState(() => busy = true);
                    await draftWrites;
                    await n.deleteIntake(id);
                    await repo.remove(draftId);
                    await service.refresh();
                    if (context.mounted) {
                      Navigator.pop(context);
                      messenger.showSnackBar(
                        SnackBar(
                          content: const Text(
                            'حُذف تسجيل الأكل والمشروبات المرتبطة به',
                          ),
                          action: SnackBarAction(
                            label: 'تراجع',
                            onPressed: () async {
                              await n.deleteIntake(id, undo: true);
                              await service.refresh();
                            },
                          ),
                        ),
                      );
                    }
                  }),
            child: const Text('حذف التسجيل'),
          ),
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('لاحقًا'),
        ),
        FilledButton(
          onPressed: busy
              ? null
              : () async {
                  setState(() {
                    busy = true;
                    error = null;
                  });
                  try {
                    await draftWrites;
                    final q = Q.input(fraction.text);
                    if (q == null || q <= Q.zero) {
                      throw const FormatException('حدد الحصة المسجلة.');
                    }
                    for (final c in lines.values) {
                      final v = Q.input(c.text);
                      if (v == null || v < Q.zero) {
                        throw const FormatException(
                          'أدخل كميات المكونات؛ الصفر يعني حذف المكوّن.',
                        );
                      }
                    }
                    if (mix.text.trim().isNotEmpty &&
                        Q.input(mix.text) == null) {
                      throw const FormatException('راجع ماء الخلط.');
                    }
                    final data = await ref.read(repositoryProvider).read();
                    final date =
                        widget.editing?['localDate'] ??
                        widget.occurrence?['localDate'] ??
                        widget.date ??
                        dateKey(nutritionNow(data));
                    final zone =
                        widget.editing?['zone'] ??
                        widget.occurrence?['zone'] ??
                        nutritionZone(data);
                    final at = localTime.isEmpty
                        ? null
                        : wallTime(
                            date,
                            localTime,
                            zone,
                          ).millisecondsSinceEpoch;
                    if (at != null &&
                        at > DateTime.now().millisecondsSinceEpoch) {
                      throw const FormatException(
                        'وقت الأكل الفعلي لا يكون في المستقبل.',
                      );
                    }
                    final id = await ref
                        .read(nutritionRepositoryProvider)
                        .logMeal(
                          operationId: operation,
                          occurrenceId:
                              widget.occurrence?['id'] ??
                              widget.editing?['occurrenceId'],
                          snapshot: current(),
                          servings: q,
                          localDate: date,
                          zone: zone,
                          atUtc: at,
                          note: note.text,
                          mixingWater: Q.input(mix.text),
                          editingId: widget.editing?['id'],
                          expectedRevision: widget.editing?['revision'],
                          expectedConsumed: widget.occurrence == null
                              ? null
                              : expected,
                        );
                    if (Platform.isIOS) unawaited(HapticFeedback.lightImpact());
                    await ref.read(repositoryProvider).remove(draftId);
                    await nutritionRefresh(ref);
                    if (context.mounted) Navigator.pop(context, id);
                  } catch (e) {
                    if (mounted) {
                      setState(
                        () => error = e.toString().replaceFirst(
                          'FormatException: ',
                          '',
                        ),
                      );
                    }
                  } finally {
                    if (mounted) setState(() => busy = false);
                  }
                },
          child: Text(
            busy
                ? 'جارٍ الحفظ…'
                : widget.editing == null
                ? 'حفظ الأكل الفعلي'
                : 'حفظ التصحيح',
          ),
        ),
      ],
    );
  }
}

class NutritionMealScreen extends ConsumerWidget {
  final String id;
  const NutritionMealScreen(this.id, {super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => dataView(ref, (data) {
    final meal = data.find(id);
    if (meal == null) {
      return const PageList(
        title: 'الوجبة',
        children: [Empty('لم تعد هذه الوجبة موجودة.')],
      );
    }
    final snapshot = Map<String, dynamic>.from(meal['snapshot'] as Map);
    final logs = data.of('nutrition_intake');
    final status = mealStatus(meal, logs);
    return PageList(
      title: mealNames[meal['slot']] ?? 'الوجبة',
      children: [
        if (recipePhoto(snapshot) != null)
          EditorialBanner(
            recipePhoto(snapshot)!,
            height: 180,
            caption: 'صورة توضيحية للوصفة · اعتمد على الكميات المكتوبة',
          ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                mealIcons[meal['slot']],
                size: 42,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                snapshot['name'],
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              Text(
                '${displayDate(meal['localDate'])} · ${nTime(meal['time'], data)} · ${mealStatusNames[status]}',
              ),
              const SizedBox(height: 18),
              NutritionTotals(Nutrients.fromSnapshot(snapshot)),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: () =>
                        showNutritionLog(context, ref, data, occurrence: meal),
                    icon: const Icon(Icons.restaurant_rounded),
                    label: Text(
                      status == 'partial' ? 'تسجيل المتبقي' : 'تسجيل ما أكلت',
                    ),
                  ),
                  OutlinedButton(
                    onPressed: () => guard(context, () async {
                      await ref
                          .read(nutritionRepositoryProvider)
                          .updateMeal(id, prepared: meal['prepared'] != true);
                      await nutritionRefresh(ref);
                    }),
                    child: Text(
                      meal['prepared'] == true ? 'إلغاء التحضير' : 'حضّرتها',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Section('الكميات قبل الأكل'),
              for (final line in maps(snapshot['ingredients']))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text((line['food'] as Map)['name']),
                  subtitle: Text(
                    foodStateLabel((line['food'] as Map)['state']),
                  ),
                  trailing: Text(
                    shown(
                      '${line['quantity']} ${line['unit'] == 'g' ? 'غ' : 'مل'}',
                    ),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              Text(
                'الوزن حسب حالة المكوّن الموضحة. الزيت محسوب ضمن هذه الكميات مرة واحدة.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Section('طريقة التحضير'),
              const SizedBox(height: 10),
              for (final step
                  in snapshot['steps'] as List? ?? [snapshot['preparation']])
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(step.toString()),
                ),
              Wrap(
                spacing: 8,
                children: [
                  for (final tool in snapshot['tools'] as List? ?? [])
                    Chip(label: Text(tool.toString())),
                ],
              ),
              if (snapshot['mixingWaterOptional'] == true)
                const Text(
                  'يمكن إضافة 100–200 مل ماء للخلط حسب القوام. سجّل فقط الكمية التي شربتها.',
                ),
            ],
          ),
        ),
        for (final video in maps(snapshot['videos'])) CookingVideo(video),
        Panel(
          child: Column(
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.schedule_rounded),
                title: const Text('تغيير موعد هذه الوجبة'),
                subtitle: Text(
                  '${nTime(meal['time'], data)} · ${meal['zone']}',
                ),
                onTap: () => guard(context, () async {
                  final t = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay(
                      hour: clockMinutes(meal['time']) ~/ 60,
                      minute: clockMinutes(meal['time']) % 60,
                    ),
                  );
                  if (t != null) {
                    await ref
                        .read(nutritionRepositoryProvider)
                        .updateMeal(
                          id,
                          time:
                              '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}',
                        );
                    await nutritionRefresh(ref);
                  }
                }),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.swap_horiz_rounded),
                title: const Text('استبدال الوجبة'),
                subtitle: const Text(
                  'تستبدل الوصفة المخططة؛ لا تضيف وجبة أخرى',
                ),
                onTap: () => context.push('/nutrition/library?replace=$id'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.do_not_disturb_alt_outlined),
                title: Text(
                  status == 'skipped'
                      ? 'إعادة الوجبة للخطة'
                      : 'تجاوز هذه الوجبة',
                ),
                onTap: () => guard(context, () async {
                  await ref
                      .read(nutritionRepositoryProvider)
                      .updateMeal(id, skipped: status != 'skipped');
                  await nutritionRefresh(ref);
                }),
              ),
            ],
          ),
        ),
        for (final intake in logs.where((r) => r['occurrenceId'] == id))
          Panel(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                shown(
                  '${intake['servings']} حصة · ${(intake['snapshot'] as Map)['display']['kcal']} سعرة',
                ),
              ),
              subtitle: Text(intake['note'] ?? ''),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => showNutritionLog(
                context,
                ref,
                data,
                snapshot: Map<String, dynamic>.from(intake['snapshot'] as Map),
                editing: intake,
              ),
            ),
          ),
      ],
    );
  });
}

class CookingVideo extends ConsumerStatefulWidget {
  final Json video;
  const CookingVideo(this.video, {super.key});
  @override
  ConsumerState<CookingVideo> createState() => _CookingVideoState();
}

class _CookingVideoState extends ConsumerState<CookingVideo>
    with WidgetsBindingObserver {
  YoutubeVideoSession? player;
  Future<void> play() async {
    player?.dispose();
    final p = YoutubeVideoSession(fullscreenTitle: 'شرح تحضير الوجبة');
    setState(() => player = p);
    await p.initialize(
      ExerciseVideo(
        widget.video['id'],
        widget.video['title'],
        widget.video['channel'],
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(player?.pause());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.video['title'],
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text('${widget.video['channel']} · ${widget.video['language']}'),
        Text(widget.video['note'] ?? ''),
        const SizedBox(height: 8),
        if (player != null)
          ListenableBuilder(
            listenable: player!,
            builder: (c, _) => Column(
              children: [
                AspectRatio(aspectRatio: 16 / 9, child: player!.view(c)),
                if (player!.phase == ClipPhase.failed) ...[
                  const Text(
                    'تعذر تشغيل الفيديو. تبقى خطوات التحضير والكميات متاحة دون اتصال.',
                  ),
                  TextButton(
                    onPressed: () => guard(context, play),
                    child: const Text('إعادة المحاولة'),
                  ),
                ],
              ],
            ),
          )
        else
          OutlinedButton.icon(
            onPressed: () => guard(context, play),
            icon: const Icon(Icons.play_circle_outline),
            label: const Text('عرض شرح التحضير'),
          ),
        TextButton.icon(
          onPressed: () => guard(context, () async {
            if (ref.read(gymProvider).enabled) {
              message(
                context,
                'افتح الشرح داخل تماريني، أو أوقف وضع النادي قبل الانتقال إلى YouTube.',
              );
              return;
            }
            await player?.pause();
            await launchUrl(
              Uri.https('www.youtube.com', '/watch', {'v': widget.video['id']}),
              mode: LaunchMode.externalApplication,
            );
          }),
          icon: const Icon(Icons.open_in_new),
          label: const Text('فتح المصدر على YouTube'),
        ),
      ],
    ),
  );
}

class NutritionLibraryScreen extends ConsumerWidget {
  final String? replace, date;
  const NutritionLibraryScreen({super.key, this.replace, this.date});
  @override
  Widget build(BuildContext context, WidgetRef ref) => dataView(
    ref,
    (data) => PageList(
      title: replace == null ? 'الوصفات والأطعمة' : 'اختر البديل',
      actions: [
        IconButton(
          tooltip: 'إنشاء وصفة',
          onPressed: () => guard(context, () async {
            final id = await createNutritionRecipe(context, ref, data);
            if (context.mounted && id != null) {
              context.push('/nutrition/recipe/$id');
            }
          }),
          icon: const Icon(Icons.add_rounded),
        ),
      ],
      children: [
        if (replace != null)
          const Text('راجع فرق السعرات والبروتين قبل تأكيد الاستبدال.'),
        for (final recipe in data.of('nutrition_recipe'))
          Builder(
            builder: (context) {
              final snap = recipeSnapshot(recipe, foodMap(data));
              return Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (recipePhoto(snap) != null) ...[
                      EditorialPhoto(
                        recipePhoto(snap)!,
                        height: 128,
                        width: double.infinity,
                        radius: 16,
                      ),
                      const SizedBox(height: 12),
                    ],
                    Text(
                      recipe['name'],
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      shown(
                        '${snap['display']['kcal']} سعرة · ${snap['display']['protein_g']} غ بروتين',
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton.tonal(
                          onPressed: () => guard(context, () async {
                            if (replace != null) {
                              final old = data.find(replace!)!;
                              final before = Nutrients.fromSnapshot(
                                Map<String, dynamic>.from(
                                  old['snapshot'] as Map,
                                ),
                              );
                              final after = Nutrients.fromSnapshot(snap);
                              if (!await confirm(
                                context,
                                'تأكيد استبدال الوجبة',
                                shown(
                                  'السعرات: ${before['kcal'].format()} ← ${after['kcal'].format()}\nالبروتين: ${before['protein_g'].format()} ← ${after['protein_g'].format()} غ\nستحل الوصفة الجديدة مكان القديمة في هذا اليوم.',
                                ),
                              )) {
                                return;
                              }
                              await ref
                                  .read(nutritionRepositoryProvider)
                                  .updateMeal(replace!, snapshot: snap);
                              await ref
                                  .read(repositoryProvider)
                                  .change(replace!, (m) => m['custom'] = true);
                              await nutritionRefresh(ref);
                              if (context.mounted) context.pop();
                            } else {
                              await showNutritionLog(
                                context,
                                ref,
                                data,
                                snapshot: snap,
                                date: date,
                              );
                            }
                          }),
                          child: Text(
                            replace == null
                                ? 'أكلت من هذه الوصفة'
                                : 'استخدام هذا البديل',
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              context.push('/nutrition/recipe/${recipe['id']}'),
                          child: const Text('الوصفة وتعديلها'),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        if (replace == null)
          Panel(
            child: Column(
              children: [
                const Section('أطعمة خارج الخطة'),
                for (final food in data.of('nutrition_food'))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(food['name']),
                    subtitle: Text(
                      '${foodStateLabel(food['state'])} · ${food['basis']} ${food['unit']}',
                    ),
                    onTap: () => guard(context, () async {
                      final v = await editForm(
                        context,
                        'تسجيل ${food['name']}',
                        [
                          FormFieldSpec(
                            'q',
                            'الكمية (${food['unit']})',
                            numeric: true,
                            required: true,
                          ),
                        ],
                      );
                      if (v == null) return;
                      final q = Q.input(v['q']);
                      if (q == null || q <= Q.zero) {
                        throw const FormatException('أدخل كمية أكبر من صفر.');
                      }
                      final snap = recipeSnapshot({
                        'id': 'n_single_${food['id']}',
                        'name': food['name'],
                        'version': food['version'],
                        'ingredients': [
                          {
                            'id': 'single',
                            'foodId': food['id'],
                            'quantity': q.decimal,
                            'unit': food['unit'],
                          },
                        ],
                      }, foodMap(data));
                      if (context.mounted) {
                        await showNutritionLog(
                          context,
                          ref,
                          data,
                          snapshot: snap,
                          date: date,
                        );
                      }
                    }),
                    trailing: IconButton(
                      tooltip: 'تعديل مرجع الطعام',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => guard(
                        context,
                        () => editNutritionFood(context, ref, data, food),
                      ),
                    ),
                  ),
                TextButton.icon(
                  onPressed: () => guard(
                    context,
                    () => editNutritionFood(context, ref, data, null),
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('إضافة طعام ومرجع غذائي'),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

Future<void> editNutritionFood(
  BuildContext c,
  WidgetRef ref,
  AppData data,
  Json? food,
) async {
  final v = await editForm(
    c,
    food == null ? 'طعام جديد' : 'مرجع ${food['name']}',
    [
      FormFieldSpec(
        'name',
        'اسم الطعام',
        initial: food?['name'] ?? '',
        required: true,
      ),
      if (food == null) ...[
        const FormFieldSpec(
          'unit',
          'الوحدة',
          initial: 'g',
          options: {'g': 'غرام', 'ml': 'ملليلتر'},
        ),
        const FormFieldSpec('state', 'حالة المكوّن', required: true),
      ],
      FormFieldSpec(
        'basis',
        'الكمية المرجعية',
        initial: food?['basis'] ?? '100',
        numeric: true,
        required: true,
      ),
      for (final k in nutrientKeys)
        FormFieldSpec(
          k,
          '${nutrientNames[k]} لكل كمية مرجعية · فارغ = غير معروف',
          initial: (food?['nutrients'] as Map?)?[k]?.toString() ?? '',
          numeric: true,
        ),
      FormFieldSpec(
        'source',
        'اسم المصدر أو الملصق',
        initial: (food?['source'] as Map?)?['name'] ?? '',
      ),
    ],
  );
  if (v == null) return;
  await ref.read(nutritionRepositoryProvider).saveFood({
    ...?food,
    'id': food?['id'] ?? 'n_food_${ids.v4()}',
    'name': v['name'],
    'unit': food?['unit'] ?? v['unit'],
    'state': food?['state'] ?? v['state'],
    'basis': Q.parse(v['basis']).decimal,
    'nutrients': {for (final k in nutrientKeys) k: Q.input(v[k])?.decimal},
    'source': {'name': v['source']},
    'beverage': food?['beverage'] ?? 'none',
  });
  if (c.mounted) {
    message(
      c,
      'حُفظ المرجع. التسجيلات السابقة لا تتغير. لتطبيقه على الخطة راجع الأسبوع ثم احفظه.',
    );
  }
}

Future<String?> createNutritionRecipe(
  BuildContext c,
  WidgetRef ref,
  AppData data,
) async {
  final v = await editForm(c, 'وصفة جديدة', [
    const FormFieldSpec('name', 'اسم الوصفة', required: true),
    const FormFieldSpec(
      'slot',
      'نوع الوجبة',
      initial: 'lunch',
      options: mealNames,
    ),
    const FormFieldSpec('steps', 'طريقة التحضير'),
  ]);
  if (v == null) return null;
  final id = 'n_recipe_${ids.v4()}';
  await ref.read(nutritionRepositoryProvider).saveRecipe({
    'id': id,
    'name': v['name'],
    'slot': v['slot'],
    'ingredients': <Json>[],
    'steps': [v['steps']],
    'tools': <String>[],
    'videos': <Json>[],
    'version': 0,
  });
  return id;
}

class NutritionRecipeScreen extends ConsumerWidget {
  final String id;
  const NutritionRecipeScreen(this.id, {super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => dataView(ref, (data) {
    final recipe = data.find(id);
    if (recipe == null) {
      return const PageList(title: 'الوصفة', children: [Empty()]);
    }
    final snapshot = recipeSnapshot(recipe, foodMap(data));
    Future<void> editLines(Json changed) async {
      await ref.read(nutritionRepositoryProvider).saveRecipe(changed);
    }

    return PageList(
      title: recipe['name'],
      children: [
        if (recipePhoto(snapshot) != null)
          EditorialBanner(
            recipePhoto(snapshot)!,
            height: 180,
            caption: 'صورة توضيحية للوصفة الأصلية',
          ),
        Panel(child: NutritionTotals(Nutrients.fromSnapshot(snapshot))),
        const Text(
          'التعديل يحفظ الوصفة. لتطبيق التغييرات على الوجبات المستقبلية، راجع الأسبوع ثم احفظ الخطة.',
        ),
        for (final line in maps(recipe['ingredients']))
          Panel(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(data.find(line['foodId'])?['name'] ?? 'مكوّن'),
              subtitle: Text(shown('${line['quantity']} ${line['unit']}')),
              trailing: IconButton(
                tooltip: 'حذف المكوّن من الوصفة',
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () => guard(
                  context,
                  () => editLines({
                    ...recipe,
                    'ingredients': maps(recipe['ingredients'])
                        .where((r) => r['id'] != line['id'])
                        .toList(),
                  }),
                ),
              ),
              onTap: () => guard(context, () async {
                final v = await editForm(context, 'كمية المكوّن', [
                  FormFieldSpec(
                    'q',
                    'الكمية (${line['unit']})',
                    initial: line['quantity'],
                    numeric: true,
                    required: true,
                  ),
                ]);
                if (v == null) return;
                final q = Q.parse(v['q']);
                if (q < Q.zero) throw const FormatException('كمية سالبة.');
                await editLines({
                  ...recipe,
                  'ingredients': [
                    for (final r in maps(recipe['ingredients']))
                      r['id'] == line['id'] ? {...r, 'quantity': q.decimal} : r,
                  ],
                });
              }),
            ),
          ),
        OutlinedButton.icon(
          onPressed: () => guard(context, () async {
            final foods = data.of('nutrition_food');
            final v = await editForm(context, 'إضافة مكوّن', [
              FormFieldSpec(
                'food',
                'الطعام والحالة',
                initial: foods.first['id'],
                options: {
                  for (final f in foods)
                    f['id']:
                        '${f['name']} · ${foodStateLabel(f['state'])} (${f['unit']})',
                },
              ),
              const FormFieldSpec(
                'q',
                'الكمية بالوحدة المعروضة',
                numeric: true,
                required: true,
              ),
            ]);
            if (v == null) return;
            final q = Q.parse(v['q']);
            if (q <= Q.zero) {
              throw const FormatException('أدخل كمية أكبر من صفر.');
            }
            await editLines({
              ...recipe,
              'ingredients': [
                ...maps(recipe['ingredients']),
                {
                  'id': 'line_${ids.v4()}',
                  'foodId': v['food'],
                  'quantity': q.decimal,
                  'unit': data.find(v['food'])!['unit'],
                },
              ],
            });
          }),
          icon: const Icon(Icons.add),
          label: const Text('إضافة مكوّن'),
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Section('طريقة التحضير'),
              Text((recipe['steps'] as List? ?? []).join('\n')),
              TextButton(
                onPressed: () => guard(context, () async {
                  final v = await editForm(context, 'تحرير الوصفة', [
                    FormFieldSpec(
                      'name',
                      'الاسم',
                      initial: recipe['name'],
                      required: true,
                    ),
                    FormFieldSpec(
                      'steps',
                      'خطوات التحضير',
                      initial: (recipe['steps'] as List? ?? []).join('\n'),
                    ),
                    FormFieldSpec(
                      'tools',
                      'الأدوات (افصل بفاصلة)',
                      initial: (recipe['tools'] as List? ?? []).join('،'),
                    ),
                  ]);
                  if (v != null) {
                    await editLines({
                      ...recipe,
                      'name': v['name'],
                      'steps': (v['steps'] as String).split('\n'),
                      'tools': (v['tools'] as String).split('،'),
                    });
                  }
                }),
                child: const Text('تعديل الاسم والخطوات والأدوات'),
              ),
            ],
          ),
        ),
        for (final video in maps(recipe['videos'])) CookingVideo(video),
        TextButton.icon(
          onPressed: () => guard(context, () async {
            final v = await editForm(context, 'مصدر شرح التحضير', [
              const FormFieldSpec('url', 'رابط YouTube مباشر', required: true),
              const FormFieldSpec('title', 'عنوان الفيديو', required: true),
              const FormFieldSpec('channel', 'القناة', required: true),
              const FormFieldSpec('note', 'ما الذي يختلف عن هذه الوصفة؟'),
            ]);
            if (v == null) return;
            final link = parseMusicLink(v['url']);
            if (link.provider != 'youtube' || link.type != 'video') {
              throw const FormatException('استخدم رابط فيديو YouTube مباشر.');
            }
            await editLines({
              ...recipe,
              'videos': [
                {
                  'id': link.mediaId,
                  'title': v['title'],
                  'channel': v['channel'],
                  'language': 'يحدده المصدر',
                  'note': v['note'],
                  'verifiedAt': null,
                  'userAdded': true,
                },
              ],
            });
          }),
          icon: const Icon(Icons.video_library_outlined),
          label: const Text('تغيير فيديو الشرح'),
        ),
      ],
    );
  });
}

class NutritionWaterScreen extends ConsumerWidget {
  final String? date;
  const NutritionWaterScreen({super.key, this.date});
  @override
  Widget build(BuildContext context, WidgetRef ref) => dataView(ref, (data) {
    final day = date ?? dateKey(nutritionNow(data));
    final settings = nutritionSettings(data);
    final water = fluidTotal(data, day, drink: 'water');
    final milk = fluidTotal(data, day, drink: 'milk');
    final target =
        (settings['waterTargetMl'] as int? ?? 2000) +
        (nutritionTrainingDay(data, day) && settings['useTrainingExtra'] == true
            ? (settings['trainingExtraMl'] as int? ?? 500)
            : 0);
    Future<void> addWater(String amount) async {
      final id = await ref
          .read(nutritionRepositoryProvider)
          .water(Q.parse(amount), date: day);
      await nutritionRefresh(ref);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('حُفظ الماء الذي شربته'),
            action: SnackBarAction(
              label: 'تراجع',
              onPressed: () => guard(context, () async {
                await ref.read(repositoryProvider).remove(id);
                await nutritionRefresh(ref);
              }),
            ),
          ),
        );
      }
    }

    return PageList(
      title: 'الماء والمكملات',
      children: [
        const EditorialBanner('hydration', height: 148),
        Text(displayDate(day)),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.water_drop_outlined, size: 40),
              Text(
                shown('${water.format(0)} / $target مل ماء'),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: (water.value / target).clamp(0, 1),
                minHeight: 8,
                borderRadius: BorderRadius.circular(8),
              ),
              const SizedBox(height: 12),
              Text(
                shown(
                  'الحليب المسجل: ${milk.format(0)} مل · مجموع المشروبات: ${fluidTotal(data, day).format(0)} مل',
                ),
              ),
              const Text(
                'هدف الماء منفصل عن الحليب. ماء الطبخ لا يدخل في سجل المشروبات.',
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (final amount in ['150', '250', '500'])
                    ActionChip(
                      label: Text(shown('+$amount مل')),
                      onPressed: () => guard(context, () => addWater(amount)),
                    ),
                  ActionChip(
                    label: const Text('كمية أخرى'),
                    onPressed: () => guard(context, () async {
                      final v = await editForm(context, 'شربت ماءً', [
                        const FormFieldSpec(
                          'q',
                          'الكمية بالملليلتر',
                          numeric: true,
                          required: true,
                        ),
                      ]);
                      if (v != null) await addWater(v['q']);
                    }),
                  ),
                ],
              ),
              if (nutritionTrainingDay(data, day))
                Text(
                  shown(
                    'اقتراح يوم التدريب: ${settings['trainingExtraMl'] ?? 500} مل إضافية، حسب حاجتك؛ لا تُسجّل تلقائيًا.',
                  ),
                ),
            ],
          ),
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Section('الكرياتين'),
              Text(
                shown(
                  'المسجل من الجرعة والمنتجات: ${creatineTotal(data, day).known.format(2)} غ${creatineTotal(data, day).unknown ? ' · محتوى أحد المنتجات غير معروف' : ''}',
                ),
              ),
              const Text(
                'المرجع: 3 غ كرياتين مونوهيدرات نقي، دون تحميل. راجع الملصق؛ لا نفترض وزن السكوب أو محتوى منتج آخر.',
              ),
              const SizedBox(height: 8),
              FilledButton.tonal(
                onPressed: () => guard(context, () async {
                  final v = await editForm(context, 'جرعة شربتها فعلًا', [
                    FormFieldSpec(
                      'grams',
                      'الكرياتين النقي (غ)',
                      initial: settings['creatineGrams'] ?? '3',
                      numeric: true,
                      required: true,
                    ),
                    const FormFieldSpec(
                      'water',
                      'ماء خلط شربته (مل) · لا تكرر ماء مسجلًا',
                      numeric: true,
                    ),
                  ]);
                  if (v == null) return;
                  await ref
                      .read(nutritionRepositoryProvider)
                      .creatine(
                        Q.parse(v['grams']),
                        waterMl: Q.input(v['water']),
                        date: day,
                      );
                  await nutritionRefresh(ref);
                }),
                child: const Text('تسجيل الجرعة'),
              ),
              for (final dose in nutritionFor(
                data,
                'nutrition_supplement',
                day,
              ))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(shown('${dose['grams']} غ كرياتين')),
                  trailing: IconButton(
                    tooltip: 'حذف الجرعة وماء خلطها',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => guard(context, () async {
                      await ref
                          .read(nutritionRepositoryProvider)
                          .deleteSupplement(dose['id']);
                      await nutritionRefresh(ref);
                    }),
                  ),
                ),
            ],
          ),
        ),
        Panel(
          child: nutritionLink(
            context,
            'منتج زيادة الوزن',
            'أدخل الملصق قبل تحديد الكمية والقيم',
            Icons.inventory_2_outlined,
            '/nutrition/product',
          ),
        ),
        const Section('المشروبات المسجلة'),
        for (final fluid in nutritionFor(data, 'nutrition_fluid', day))
          Panel(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                fluid['drink'] == 'water'
                    ? Icons.water_drop_outlined
                    : Icons.local_drink_outlined,
              ),
              title: Text(
                shown(
                  '${Q.parse(fluid['ml']).format(1)} مل ${fluid['drink'] == 'milk' ? 'حليب' : 'ماء'}',
                ),
              ),
              subtitle: Text(
                fluid['source'] == 'manual'
                    ? 'تسجيل مباشر'
                    : fluid['source'] == 'food'
                    ? 'من مكوّن الوجبة · يحتسب مرة واحدة'
                    : 'ماء خلط مرتبط بالتسجيل',
              ),
              onTap: () => guard(context, () async {
                if (fluid['source'] != 'manual') {
                  message(
                    context,
                    'عدّل الكمية من تسجيل الوجبة أو المكمل المرتبط بها.',
                  );
                  return;
                }
                final v = await editForm(context, 'تصحيح الماء', [
                  FormFieldSpec(
                    'q',
                    'الكمية (مل)',
                    initial: fluid['ml'],
                    numeric: true,
                    required: true,
                  ),
                ]);
                if (v != null) {
                  await ref
                      .read(nutritionRepositoryProvider)
                      .water(Q.parse(v['q']), id: fluid['id']);
                  await nutritionRefresh(ref);
                }
              }),
              trailing: fluid['source'] == 'manual'
                  ? IconButton(
                      tooltip: 'حذف',
                      onPressed: () => guard(context, () async {
                        await ref.read(repositoryProvider).remove(fluid['id']);
                        await nutritionRefresh(ref);
                      }),
                      icon: const Icon(Icons.delete_outline),
                    )
                  : null,
            ),
          ),
      ],
    );
  });
}

class NutritionWeekScreen extends ConsumerWidget {
  const NutritionWeekScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => dataView(ref, (data) {
    final plan = data.find('nutrition_plan')!;
    return PageList(
      title: 'خطة الأسبوع',
      children: [
        const Text(
          'راجع التعديلات، ثم طبّقها من الغد. التسجيلات السابقة والوجبات المعدلة لليوم تبقى محفوظة.',
        ),
        for (final weekday in trainingWeek)
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Section(
                  weekdays[weekday],
                  action: IconButton(
                    tooltip: 'نسخ هذا اليوم',
                    icon: const Icon(Icons.copy_outlined),
                    onPressed: () => guard(context, () async {
                      final v = await editForm(
                        context,
                        'نسخ ${weekdays[weekday]} إلى',
                        [
                          FormFieldSpec(
                            'day',
                            'اليوم',
                            initial:
                                '${weekday == DateTime.sunday ? DateTime.monday : DateTime.sunday}',
                            options: {
                              for (final d in trainingWeek)
                                if (d != weekday) '$d': weekdays[d],
                            },
                          ),
                        ],
                      );
                      if (v == null) return;
                      final changed = copy(plan);
                      (changed['weekly'] as Map)[v['day']] = List.from(
                        (plan['weekly'] as Map)['$weekday'],
                      );
                      await ref
                          .read(nutritionRepositoryProvider)
                          .savePlan(changed);
                      await nutritionRefresh(ref);
                    }),
                  ),
                ),
                for (var index = 0; index < 5; index++)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(mealIcons[mealSlots[index]]),
                    title: Text(
                      data.find(
                            ((plan['weekly'] as Map)['$weekday']
                                as List)[index],
                          )?['name'] ??
                          'وصفة مفقودة',
                    ),
                    subtitle: Text(mealNames[mealSlots[index]]!),
                    trailing: const Icon(Icons.swap_horiz_rounded),
                    onTap: () => guard(context, () async {
                      final recipes = data.of('nutrition_recipe');
                      final v = await editForm(
                        context,
                        'تعديل ${mealNames[mealSlots[index]]}',
                        [
                          FormFieldSpec(
                            'recipe',
                            'الوصفة البديلة',
                            initial:
                                ((plan['weekly'] as Map)['$weekday']
                                    as List)[index],
                            options: {
                              for (final r in recipes) r['id']: r['name'],
                            },
                          ),
                        ],
                      );
                      if (v == null) return;
                      final changed = copy(plan);
                      ((changed['weekly'] as Map)['$weekday'] as List)[index] =
                          v['recipe'];
                      await ref
                          .read(nutritionRepositoryProvider)
                          .savePlan(changed);
                      await nutritionRefresh(ref);
                    }),
                  ),
              ],
            ),
          ),
        FilledButton.icon(
          onPressed: () => guard(context, () async {
            if (await confirm(
              context,
              'تطبيق مراجع الوصفات الحالية',
              'ستُحدّث كميات ومواعيد الوجبات غير المسجلة ابتداءً من الغد. لا يتغير سجل الأكل السابق.',
            )) {
              await ref.read(nutritionRepositoryProvider).savePlan(plan);
              await nutritionRefresh(ref);
              if (context.mounted) message(context, 'تم تطبيق الخطة من الغد.');
            }
          }),
          icon: const Icon(Icons.check_rounded),
          label: const Text('تطبيق الوصفات الحالية من الغد'),
        ),
        OutlinedButton(
          onPressed: () => context.push('/nutrition/library'),
          child: const Text('إدارة الوصفات والمكونات'),
        ),
      ],
    );
  });
}

class NutritionShoppingScreen extends ConsumerStatefulWidget {
  const NutritionShoppingScreen({super.key});
  @override
  ConsumerState<NutritionShoppingScreen> createState() =>
      _NutritionShoppingState();
}

class _NutritionShoppingState extends ConsumerState<NutritionShoppingScreen> {
  String? start;
  String people = '1';
  @override
  Widget build(BuildContext context) => dataView(ref, (data) {
    final now = nutritionNow(data);
    final from = start ?? dateKey(weekStart(now));
    final list = ref
        .read(nutritionRepositoryProvider)
        .shopping(data, from, 7, Q.parse(people));
    final checks = (data.find('nutrition_shopping')?['checked'] as List? ?? []);
    final text =
        'قائمة تماريني · ${displayDate(from)}\n${list.map((e) => '${(e['food'] as Map)['name']}: ${Q.parse(e['quantity']).format(1)} ${e['unit']} · ${foodStateLabel((e['food'] as Map)['state'])}').join('\n')}\nالكميات حسب حالة الطعام في الخطة، وليست أوزان شراء جافة أو نيئة.';
    return PageList(
      title: 'قائمة المشتريات',
      actions: [
        IconButton(
          tooltip: 'نسخ القائمة للمشاركة',
          onPressed: () => guard(context, () async {
            await Clipboard.setData(ClipboardData(text: text));
            if (context.mounted) {
              message(context, 'نُسخت القائمة؛ يمكنك لصقها ومشاركتها.');
            }
          }),
          icon: const Icon(Icons.ios_share_rounded),
        ),
      ],
      children: [
        const EditorialBanner('nutrition', height: 132),
        Panel(
          child: Column(
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('أسبوع يبدأ من'),
                subtitle: Text(displayDate(from)),
                onTap: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: DateTime.parse(from),
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (d != null) setState(() => start = dateKey(d));
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(shown('عدد الأشخاص: $people')),
                onTap: () => guard(context, () async {
                  final v = await editForm(context, 'تكبير قائمة المشتريات', [
                    FormFieldSpec(
                      'q',
                      'عدد الأشخاص',
                      initial: people,
                      numeric: true,
                      required: true,
                    ),
                  ]);
                  if (v == null) return;
                  final q = Q.parse(v['q']);
                  if (q <= Q.zero || q > Q.parse('100')) {
                    throw const FormatException('أدخل عددًا بين 1 و100.');
                  }
                  setState(() => people = q.decimal);
                }),
              ),
              const Text(
                'الأرز واللحوم والبقول والبطاطس هنا بأوزانها بعد الطهي كما في الخطة. تختلف كمية الشراء الخام حسب الماء والطهي؛ لا نفترض معامل تحويل.',
              ),
            ],
          ),
        ),
        for (final entry in list)
          Panel(
            child: CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: checks.contains('$from|${entry['id']}'),
              onChanged: (checked) => guard(context, () async {
                final key = '$from|${entry['id']}';
                await ref.read(repositoryProvider).put('nutrition_shopping', {
                  'id': 'nutrition_shopping',
                  'checked': [
                    ...checks.where((v) => v != key),
                    if (checked == true) key,
                  ],
                });
              }),
              title: Text((entry['food'] as Map)['name']),
              subtitle: Text(
                '${shown('${Q.parse(entry['quantity']).format(1)} ${entry['unit']}')} · ${foodStateLabel((entry['food'] as Map)['state'])}',
              ),
            ),
          ),
      ],
    );
  });
}

class NutritionSettingsScreen extends ConsumerWidget {
  const NutritionSettingsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => dataView(ref, (data) {
    final settings = nutritionSettings(data);
    final plan = data.find('nutrition_plan')!;
    final service = ref.watch(nutritionServiceProvider);
    Future<void> set(String key, dynamic value) async {
      await ref.read(nutritionRepositoryProvider).saveSettings({
        ...settings,
        key: value,
      });
      await nutritionRefresh(ref);
    }

    Future<void> times(bool training) async {
      final key = training ? 'trainingTimes' : 'restTimes';
      final values = plan[key] as Map;
      final v = await editForm(
        context,
        training ? 'مواعيد أيام التدريب' : 'مواعيد أيام الراحة',
        [
          for (final slot in mealSlots)
            FormFieldSpec(
              slot,
              '${mealNames[slot]} · HH:mm',
              initial: values[slot],
              required: true,
            ),
        ],
      );
      if (v == null) return;
      for (final t in v.values) {
        clockMinutes(t);
      }
      if (context.mounted &&
          await confirm(
            context,
            'معاينة المواعيد الجديدة',
            '${[for (final slot in mealSlots) '${mealNames[slot]}: ${values[slot]} ← ${v[slot]}'].join('\n')}\nتطبيق من الغد على الوجبات غير المسجلة؟',
          )) {
        await ref.read(nutritionRepositoryProvider).savePlan({...plan, key: v});
        await nutritionRefresh(ref);
      }
    }

    return ListenableBuilder(
      listenable: service,
      builder: (context, _) => PageList(
        title: 'إعدادات التغذية',
        children: [
          Panel(
            child: Column(
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('تذكيرات الوجبات'),
                  subtitle: const Text('التحضير ثم الموعد؛ المتابعة اختيارية'),
                  value: settings['mealReminders'] == true,
                  onChanged: (v) => guard(context, () async {
                    if (v && !await service.enablePermission()) {
                      await service.refresh();
                      return;
                    }
                    await set('mealReminders', v);
                  }),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    service.state['notifications'] == true
                        ? 'إشعارات الجهاز مسموحة'
                        : 'إشعارات الجهاز غير مسموحة أو غير متاحة',
                  ),
                  subtitle: Text(
                    Platform.isIOS
                        ? (service.state['notifications'] != true
                              ? 'اضغط لفتح الإعدادات'
                              : 'عدد المواعيد المحجوزة ${service.state['scheduled'] ?? 0}'
                                    "${service.state['through'] == null ? '' : ' · حتى ${service.state['through']}'}")
                        : service.state['exact'] == true
                        ? 'الوصول للتنبيهات الدقيقة مسموح'
                        : 'التوقيت تقريبي؛ قد يؤخره النظام',
                  ),
                  onTap: () => guard(
                    context,
                    () => service.command('notificationSettings'),
                  ),
                ),
                if (!Platform.isIOS && service.state['mealsChannel'] == false)
                  const Text('قناة الوجبات محظورة من إعدادات Android.'),
                if (service.state['error'] != null)
                  Text(service.state['error']),
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: () =>
                          guard(context, () => service.command('test')),
                      child: const Text('تجربة التنبيه'),
                    ),
                    if (!Platform.isIOS)
                      TextButton(
                        onPressed: () => guard(
                          context,
                          () => service.command('exactSettings'),
                        ),
                        child: const Text('السماح بالتوقيت الدقيق'),
                      ),
                    TextButton(
                      onPressed: () => context.push('/nutrition/notifications'),
                      child: const Text('معاينة التنبيهات'),
                    ),
                  ],
                ),
                Text(
                  Platform.isIOS
                      ? 'تعمل التنبيهات المحجوزة والتكرار الأسبوعي حتى مع إغلاق التطبيق. افتحه يوميًا لتجديد مواعيد التغذية وبعد تغيير التوقيت. قد يؤخر التركيز أو ملخّص الإشعارات ظهورها.'
                      : 'يعمل الجدول محليًا بعد إغلاق الشاشة أو التطبيق ويُجدَّد تلقائيًا. الإيقاف الإجباري وإطفاء الهاتف يمنعان وصول التنبيهات؛ افتح تماريني بعد ذلك لتجديدها.',
                ),
              ],
            ),
          ),
          Panel(
            child: Column(
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('مواعيد أيام التدريب'),
                  subtitle: const Text('تتبع أيام التمارين الفعلية في جدولك'),
                  onTap: () => guard(context, () => times(true)),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('مواعيد أيام الراحة'),
                  onTap: () => guard(context, () => times(false)),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('النوم والاستيقاظ والهدوء'),
                  subtitle: Text(
                    '${settings['wake']} – ${settings['sleep']} · هدوء ${settings['quietStart']} – ${settings['quietEnd']}',
                  ),
                  onTap: () => guard(context, () async {
                    final v = await editForm(context, 'مواعيد اليوم', [
                      for (final e in {
                        'wake': 'الاستيقاظ',
                        'sleep': 'النوم',
                        'quietStart': 'بداية الهدوء',
                        'quietEnd': 'نهاية الهدوء',
                      }.entries)
                        FormFieldSpec(
                          e.key,
                          '${e.value} · HH:mm',
                          initial: settings[e.key],
                          required: true,
                        ),
                      FormFieldSpec(
                        'quietPolicy',
                        'خلال الهدوء',
                        initial: settings['quietPolicy'],
                        options: const {
                          'suppress': 'كتم التنبيهات دون تعويض صباحًا',
                          'allow': 'السماح بالتنبيهات',
                        },
                      ),
                    ]);
                    if (v == null) return;
                    for (final key in [
                      'wake',
                      'sleep',
                      'quietStart',
                      'quietEnd',
                    ]) {
                      clockMinutes(v[key]);
                    }
                    if (context.mounted &&
                        await confirm(
                          context,
                          'مراجعة مواعيد النوم',
                          'الاستيقاظ ${v['wake']}، النوم ${v['sleep']}، الهدوء ${v['quietStart']}–${v['quietEnd']}. لن نحرك وجباتك تلقائيًا.',
                        )) {
                      await ref.read(nutritionRepositoryProvider).saveSettings({
                        ...settings,
                        ...v,
                      });
                      await nutritionRefresh(ref);
                    }
                  }),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('اتّباع المنطقة الزمنية للجهاز'),
                  subtitle: Text(settings['zone']),
                  value: settings['zoneMode'] == 'device',
                  onChanged: (v) => guard(context, () async {
                    if (v) {
                      await set('zoneMode', 'device');
                    } else {
                      final form = await editForm(context, 'منطقة ثابتة', [
                        FormFieldSpec(
                          'zone',
                          'اسم IANA',
                          initial: settings['zone'],
                          required: true,
                        ),
                      ]);
                      if (form != null) {
                        tz.getLocation(form['zone']);
                        await ref
                            .read(nutritionRepositoryProvider)
                            .saveSettings({
                              ...settings,
                              'zoneMode': 'fixed',
                              'zone': form['zone'],
                            });
                        await nutritionRefresh(ref);
                      }
                    }
                  }),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('عرض الوقت بنظام 24 ساعة'),
                  value: settings['hour24'] != false,
                  onChanged: (v) => guard(context, () => set('hour24', v)),
                ),
              ],
            ),
          ),
          Panel(
            child: Column(
              children: [
                const Section('تذكير كل وجبة'),
                for (final slot in mealSlots)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(mealNames[slot]!),
                    children: [
                      for (final phase in {
                        'prepare': 'قبلها للتحضير',
                        'start': 'موعد الوجبة',
                        'follow': 'متابعة واحدة بعد 30 دقيقة',
                      }.entries)
                        SwitchListTile(
                          title: Text(phase.value),
                          value:
                              ((settings['mealFlags'] as Map)[slot]
                                  as Map)[phase.key] ==
                              true,
                          onChanged: (v) => guard(context, () async {
                            final flags = copy(
                              Map<String, dynamic>.from(
                                settings['mealFlags'] as Map,
                              ),
                            );
                            (flags[slot] as Map)[phase.key] = v;
                            await set('mealFlags', flags);
                          }),
                        ),
                    ],
                  ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    shown('وقت التحضير: قبل ${settings['leadMinutes']} دقيقة'),
                  ),
                  onTap: () => guard(context, () async {
                    final v = await editForm(context, 'وقت التحضير', [
                      FormFieldSpec(
                        'q',
                        'قبل الوجبة بالدقائق',
                        initial: '${settings['leadMinutes']}',
                        numeric: true,
                        required: true,
                      ),
                    ]);
                    if (v != null) {
                      final n = int.tryParse(Q.parse(v['q']).decimal);
                      if (n == null || n < 0 || n > 180) {
                        throw const FormatException('اختر من 0 إلى 180 دقيقة.');
                      }
                      await set('leadMinutes', n);
                    }
                  }),
                ),
              ],
            ),
          ),
          Panel(
            child: Column(
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('تذكيرات الماء أثناء الاستيقاظ'),
                  subtitle: const Text('تتوقف عند بلوغ هدف الماء المسجل'),
                  value: settings['waterReminders'] == true,
                  onChanged: (v) => guard(context, () async {
                    if (v && !await service.enablePermission()) {
                      await service.refresh();
                      return;
                    }
                    await set('waterReminders', v);
                  }),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('هدف الماء ومواعيد تذكيره'),
                  onTap: () => guard(context, () async {
                    final v = await editForm(context, 'الماء', [
                      FormFieldSpec(
                        'target',
                        'هدف الماء (مل)',
                        initial: '${settings['waterTargetMl']}',
                        numeric: true,
                        required: true,
                      ),
                      FormFieldSpec(
                        'times',
                        'مواعيد HH:mm مفصولة بفاصلة',
                        initial: (settings['waterTimes'] as List).join('،'),
                      ),
                    ]);
                    if (v == null) return;
                    final n = Q.parse(v['target']);
                    final times = (v['times'] as String)
                        .split(RegExp('[،,]'))
                        .map((v) => v.trim())
                        .where((v) => v.isNotEmpty)
                        .toSet()
                        .toList();
                    if (n < Q.parse('250') ||
                        n > Q.parse('6000') ||
                        times.length > 8 ||
                        times.any((t) {
                          clockMinutes(t);
                          return false;
                        })) {
                      throw const FormatException(
                        'راجع الهدف (250–6000 مل) وحتى 8 مواعيد صالحة.',
                      );
                    }
                    await ref.read(nutritionRepositoryProvider).saveSettings({
                      ...settings,
                      'waterTargetMl': n.value.round(),
                      'waterTimes': times,
                    });
                    await nutritionRefresh(ref);
                  }),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('إضافة 500 مل إلى هدف أيام التدريب'),
                  value: settings['useTrainingExtra'] == true,
                  onChanged: (v) =>
                      guard(context, () => set('useTrainingExtra', v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('تذكير كرياتين اختياري'),
                  value: settings['creatineReminder'] == true,
                  onChanged: (v) => guard(context, () async {
                    if (v && !await service.enablePermission()) {
                      await service.refresh();
                      return;
                    }
                    await set('creatineReminder', v);
                  }),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('موعد الكرياتين ${settings['creatineTime']}'),
                  onTap: () => guard(context, () async {
                    final t = await showTimePicker(
                      context: context,
                      initialTime: const TimeOfDay(hour: 15, minute: 0),
                    );
                    if (t != null) {
                      await set(
                        'creatineTime',
                        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}',
                      );
                    }
                  }),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  });
}

class NutritionNotificationsScreen extends ConsumerWidget {
  const NutritionNotificationsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => dataView(ref, (data) {
    final service = ref.watch(nutritionServiceProvider);
    final today = dateKey(nutritionNow(data));
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) => PageList(
        title: 'معاينة التنبيهات',
        children: [
          Text(
            Platform.isIOS
                ? 'مواعيد اليوم حسب إعداداتك. راجع آخر موعد محجوز في إعدادات التغذية.'
                : 'المعاينة توضح سبب الإرسال أو الكتم. تأخير Android يتأثر بإذن التوقيت والطاقة.',
          ),
          for (final meal in mealsFor(data, today))
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (meal['snapshot'] as Map)['name'],
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  for (final event in mealNotificationPreview(
                    meal,
                    data.of('nutrition_intake'),
                    nutritionSettings(data),
                    DateTime.now(),
                    notifications: service.state['notifications'] == true,
                    channel: service.state['mealsChannel'] == true,
                    exact: service.state['exact'] == true,
                  ))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${{'prepare': 'التحضير', 'start': 'الموعد', 'follow': 'المتابعة'}[event['stage']]} · ${notificationLocalTime(event, meal, data)}',
                      ),
                      subtitle: Text(
                        '${event['reason'] ?? 'مجدول للإرسال'} · ${event['mode'] == 'exact' ? 'دقيق' : 'تقريبي'}',
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  });
}

class NutritionReviewScreen extends ConsumerWidget {
  const NutritionReviewScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => dataView(ref, (data) {
    final today = DateTime.parse(dateKey(nutritionNow(data)));
    final start = weekStart(today);
    final weights =
        data.of('measurement').where((r) => r['type'] == 'weight').toList()
          ..sort((a, b) => (a['date'] as String).compareTo(b['date']));
    final goal =
        data.profile['targetGrams'] ??
        nutritionSettings(data)['goalGrams'] ??
        75000;
    List<Json> days(DateTime from) => [
      for (var i = 0; i < 7; i++)
        {'date': dateKey(from.add(Duration(days: i)))},
    ];
    final thisWeek = days(start),
        lastWeek = days(start.subtract(const Duration(days: 7)));
    List<double> weekWeights(List<Json> week) {
      final daily = <String, List<num>>{};
      for (final w in weights.where(
        (w) => week.any((d) => d['date'] == w['date']),
      )) {
        (daily[w['date']] ??= []).add(w['value'] as num);
      }
      return [
        for (final values in daily.values)
          values.reduce((a, b) => a + b) / values.length,
      ];
    }

    final wa = weekWeights(lastWeek), wb = weekWeights(thisWeek);
    double? avg(List<double> w) =>
        w.length >= 3 ? w.reduce((a, b) => a + b) / w.length : null;
    final avga = avg(wa), avgb = avg(wb);
    int completeDays(List<Json> week) => week.where((d) {
      final meals = mealsFor(data, d['date']);
      return meals.length == 5 &&
          meals.every(
            (m) => mealStatus(m, data.of('nutrition_intake')) == 'full',
          ) &&
          actualNutrition(data, d['date']).complete;
    }).length;
    return PageList(
      title: 'مراجعة التغذية والوزن',
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.monitor_weight_outlined, size: 36),
              Text(
                weights.isEmpty
                    ? 'لم تسجل وزنًا بعد'
                    : shown('${weights.last['value']} كجم · آخر قياس'),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              Text(
                shown('الهدف ${kg(goal)} كجم · قابل للتعديل، دون موعد ملزم'),
              ),
              TextButton(
                onPressed: () => guard(context, () async {
                  final v = await editForm(context, 'هدف الوزن', [
                    FormFieldSpec(
                      'q',
                      'الهدف بالكيلوجرام',
                      initial: kg(goal),
                      numeric: true,
                      required: true,
                    ),
                  ]);
                  if (v == null) return;
                  final g = grams(v['q']);
                  if (g == null || g < 20000 || g > 400000) {
                    throw const FormatException('راجع هدف الوزن.');
                  }
                  await ref
                      .read(repositoryProvider)
                      .change('profile', (p) => p['targetGrams'] = g);
                  await ref
                      .read(repositoryProvider)
                      .change('nutrition_settings', (s) => s['goalGrams'] = g);
                }),
                child: const Text('تعديل الهدف'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.go('/progress'),
                icon: const Icon(Icons.add),
                label: const Text('تسجيل الوزن أو القياسات'),
              ),
              Text(
                shown(
                  'مرجع الخطة فقط: 54 كجم بتاريخ 23 نوفمبر 2026. لم يُضف كقياس جديد.',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        for (final pair in [
          MapEntry('هذا الأسبوع', thisWeek),
          MapEntry('الأسبوع السابق', lastWeek),
        ])
          Builder(
            builder: (context) {
              final logged = pair.value
                  .where(
                    (d) => nutritionFor(
                      data,
                      'nutrition_intake',
                      d['date'],
                    ).isNotEmpty,
                  )
                  .toList();
              final total = sumNutrition(
                logged.expand(
                  (d) => nutritionFor(
                    data,
                    'nutrition_intake',
                    d['date'],
                  ).map((r) => Map<String, dynamic>.from(r['snapshot'] as Map)),
                ),
              );
              return Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Section(pair.key),
                    Text(
                      shown(
                        '${logged.length} أيام بها تسجيل أكل · ${completeDays(pair.value)} أيام مكتملة',
                      ),
                    ),
                    if (logged.isNotEmpty)
                      Text(
                        shown(
                          'متوسط أيام التسجيل: ${(total['kcal'] / Q.parse('${logged.length}')).format(0)} سعرة، ${(total['protein_g'] / Q.parse('${logged.length}')).format(1)} غ بروتين${total.complete ? '' : ' · قيم جزئية'}',
                        ),
                      ),
                    Text(
                      shown(
                        '${data.sessions.where((s) => s['status'] == 'completed' && pair.value.any((d) => d['date'] == s['localDate'])).length} حصص مكتملة',
                      ),
                    ),
                    Text(
                      shown(
                        'الماء المسجل: ${pair.value.fold(Q.zero, (q, d) => q + fluidTotal(data, d['date'], drink: 'water')).format(0)} مل · ${pair.value.where((d) => nutritionFor(data, 'nutrition_fluid', d['date']).isNotEmpty).length} أيام بها مشروبات مسجلة',
                      ),
                    ),
                    const Text(
                      'الأيام غير المسجلة مستبعدة من المتوسط، ولا تُعامل كأيام بلا أكل.',
                    ),
                  ],
                ),
              );
            },
          ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Section('اتجاه الوزن'),
              Text(
                avga != null && avgb != null
                    ? shown(
                        'متوسط الأسبوع السابق ${avga.toStringAsFixed(2)} كجم، وهذا الأسبوع ${avgb.toStringAsFixed(2)} كجم. الفرق ${(avgb - avga).toStringAsFixed(2)} كجم.',
                      )
                    : 'يلزم 3 أيام قياس فعلية على الأقل في كل أسبوع لمقارنة متوسطين.',
              ),
              if (today.difference(start).inDays >= 6 &&
                  avga != null &&
                  avgb != null &&
                  completeDays(lastWeek) >= 5 &&
                  completeDays(thisWeek) >= 5 &&
                  (avgb - avga).abs() < .1)
                const Text(
                  'الوزن مستقر تقريبًا مع توفر تسجيلات كافية. يمكنك مراجعة زيادة صغيرة قدرها 100–150 سعرة يوميًا ثم متابعة الاتجاه؛ لن تتغير خطتك تلقائيًا.',
                ),
              const Text(
                'تغير الوزن لا يحدد نسبة العضلات أو الدهون، ولا نستنتج سببًا من يوم واحد.',
              ),
            ],
          ),
        ),
      ],
    );
  });
}

class NutritionProductScreen extends ConsumerWidget {
  const NutritionProductScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => dataView(ref, (data) {
    final product = data.find('n_product_gainer')!;
    Future<void> edit() async {
      final v = await editForm(context, 'ملصق المنتج الفعلي', [
        FormFieldSpec(
          'name',
          'اسم المنتج',
          initial: product['name'],
          required: true,
        ),
        FormFieldSpec('company', 'الشركة', initial: product['company'] ?? ''),
        FormFieldSpec(
          'basis',
          'وزن الحصة المرجعية للمسحوق (غ)',
          initial: product['basisGrams'] ?? '',
          numeric: true,
        ),
        FormFieldSpec(
          'scoop',
          'وزن السكوب (غ) إن ذكره الملصق',
          initial: product['scoopGrams'] ?? '',
          numeric: true,
        ),
        FormFieldSpec(
          'labelBasis',
          'القيم على الملصق تخص',
          initial: product['labelBasis'],
          options: const {
            'powder': 'المسحوق وحده',
            'prepared': 'المشروب بعد إضافة الحليب',
          },
        ),
        FormFieldSpec(
          'labelMilk',
          'حليب التحضير على الملصق (مل) · إن وجد',
          initial: product['labelMilkMl'] ?? '',
          numeric: true,
        ),
        for (final k in nutrientKeys)
          FormFieldSpec(
            k,
            '${nutrientNames[k]} لكل حصة مرجعية · فارغ = مجهول',
            initial: (product['nutrients'] as Map)[k] ?? '',
            numeric: true,
          ),
        FormFieldSpec(
          'creatine',
          'كرياتين ضمن الحصة المرجعية (غ) · فارغ = مجهول',
          initial: product['creatineGrams'] ?? '',
          numeric: true,
        ),
        FormFieldSpec(
          'instructions',
          'تعليمات الخلط من الملصق',
          initial: product['instructions'] ?? '',
        ),
      ]);
      if (v == null) return;
      for (final k in [
        'basis',
        'scoop',
        'labelMilk',
        ...nutrientKeys,
        'creatine',
      ]) {
        final q = Q.input(v[k]);
        if ((v[k] as String).isNotEmpty &&
            (q == null ||
                q < Q.zero ||
                (['basis', 'scoop'].contains(k) && q == Q.zero))) {
          throw const FormatException('راجع قيم الملصق.');
        }
      }
      await ref.read(repositoryProvider).put('nutrition_product', {
        ...product,
        'name': v['name'],
        'company': v['company'],
        'basisGrams': Q.input(v['basis'])?.decimal,
        'scoopGrams': Q.input(v['scoop'])?.decimal,
        'labelBasis': v['labelBasis'],
        'labelMilkMl': Q.input(v['labelMilk'])?.decimal,
        'nutrients': {for (final k in nutrientKeys) k: Q.input(v[k])?.decimal},
        'creatineGrams': Q.input(v['creatine'])?.decimal,
        'instructions': v['instructions'],
        'version': (product['version'] as int) + 1,
      });
    }

    return PageList(
      title: 'منتج زيادة الوزن',
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.inventory_2_outlined, size: 36),
              Text(
                product['name'],
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(product['company'] ?? ''),
              const Text(
                'لا توجد جرعة أو سعرات مفترضة لهذا المنتج. أضف ملصق عبوتك الفعلي؛ القيم الناقصة تبقى غير معروفة.',
              ),
              TextButton(
                onPressed: () => guard(context, edit),
                child: const Text('إدخال أو تعديل الملصق'),
              ),
            ],
          ),
        ),
        for (final path in product['images'] as List)
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Image.file(
              File('${ref.read(rootProvider).path}/$path'),
              height: 280,
              fit: BoxFit.contain,
              errorBuilder: (c, e, s) => const Text('صورة الملصق غير متاحة'),
            ),
          ),
        OutlinedButton.icon(
          onPressed: () => guard(context, () async {
            if ((product['images'] as List).length >= 6) {
              throw const FormatException('يمكن حفظ 6 صور للملصق.');
            }
            final path = await ref.read(bridgeProvider).pick(image: true);
            if (path == null) return;
            final file = File(path);
            final bytes = await file.readAsBytes();
            if (bytes.length > 25 * 1024 * 1024) {
              throw const FormatException('اختر صورة أقل من 25 ميجابايت.');
            }
            final decoded = img.decodeImage(bytes);
            if (decoded == null || decoded.width * decoded.height > 40000000) {
              throw const FormatException('الصورة غير مدعومة أو كبيرة جدًا.');
            }
            final resized = decoded.width > 1800 || decoded.height > 1800
                ? img.copyResize(
                    decoded,
                    width: decoded.width >= decoded.height ? 1800 : null,
                    height: decoded.height > decoded.width ? 1800 : null,
                  )
                : decoded;
            final relative = 'labels/${ids.v4()}.jpg';
            final target = File('${ref.read(rootProvider).path}/$relative');
            await target.parent.create(recursive: true);
            await target.writeAsBytes(
              img.encodeJpg(resized, quality: 88),
              flush: true,
            );
            await ref.read(repositoryProvider).put('nutrition_product', {
              ...product,
              'images': [...product['images'] as List, relative],
            });
          }),
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: const Text('إضافة صورة الملصق'),
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Section('تسجيل كمية مسحوق فعلية'),
              Text(product['instructions'] ?? ''),
              FilledButton.tonal(
                onPressed: () => guard(context, () async {
                  final prepared = product['labelBasis'] == 'prepared';
                  if (prepared &&
                      (product['basisGrams'] == null ||
                          product['labelMilkMl'] == null)) {
                    throw const FormatException(
                      'حدد غرامات المسحوق وحليب الحصة المحضّرة كما وردا في الملصق.',
                    );
                  }
                  final v = await editForm(context, 'الكمية التي استخدمتها', [
                    const FormFieldSpec(
                      'q',
                      'مسحوق (غ) · زن الكمية',
                      numeric: true,
                      required: true,
                    ),
                    const FormFieldSpec(
                      'milk',
                      'حليب شربته معه (مل)',
                      numeric: true,
                    ),
                  ]);
                  if (v == null) return;
                  final q = Q.parse(v['q']);
                  if (q <= Q.zero) {
                    throw const FormatException('أدخل كمية أكبر من صفر.');
                  }
                  final milk = Q.input(v['milk']);
                  if (milk != null && milk < Q.zero) {
                    throw const FormatException('كمية الحليب غير صالحة.');
                  }
                  if (prepared) {
                    final expected =
                        Q.parse(product['labelMilkMl']) *
                        q /
                        Q.parse(product['basisGrams']);
                    if (milk != expected) {
                      throw FormatException(
                        'الملصق يشمل ${expected.format()} مل حليب لهذه الكمية. يلزم مطابقة تعليمات الملصق؛ إن غيّرت نوع الحليب أو كميته، أدخل قيم المسحوق وحده بدل تخمين الفرق.',
                      );
                    }
                  }
                  final food = {
                    'id': 'n_food_gainer_${product['version']}',
                    'name': product['name'],
                    'state': prepared ? 'prepared_label' : 'powder',
                    'unit': 'g',
                    'basis': product['basisGrams'] ?? '100',
                    'nutrients': product['basisGrams'] == null
                        ? {for (final k in nutrientKeys) k: null}
                        : product['nutrients'],
                    if (prepared) 'includedMilkMl': product['labelMilkMl'],
                    'beverage': 'none',
                    'source': {'name': 'ملصق المستخدم'},
                    'images': product['images'],
                    'creatineGrams': product['creatineGrams'],
                  };
                  final foods = {...foodMap(data), food['id'] as String: food};
                  final snap = recipeSnapshot({
                    'id': 'gainer_${product['version']}',
                    'name': product['name'],
                    'version': product['version'],
                    'mixingWaterOptional': true,
                    'requiresMixConfirmation': true,
                    'ingredients': [
                      {
                        'id': 'powder',
                        'foodId': food['id'],
                        'quantity': q.decimal,
                        'unit': 'g',
                      },
                      if (!prepared && milk != null && milk > Q.zero)
                        {
                          'id': 'milk',
                          'foodId': 'n_food_milk',
                          'quantity': milk.decimal,
                          'unit': 'ml',
                        },
                    ],
                  }, foods);
                  if (context.mounted) {
                    final choice = await showDialog<String>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('استخدام المنتج'),
                        content: const Text(
                          'اختر هل شربته كإضافة فعلية، أم تريد وضعه بدل المشروب المنزلي المخطط. لن نضيف الاثنين تلقائيًا.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(c),
                            child: const Text('رجوع'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(c, 'replace'),
                            child: const Text('بديل المشروب اليوم'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(c, 'log'),
                            child: const Text('تسجيل إضافة فعلية'),
                          ),
                        ],
                      ),
                    );
                    if (!context.mounted) return;
                    if (choice == 'log') {
                      await showNutritionLog(
                        context,
                        ref,
                        data,
                        snapshot: snap,
                      );
                    }
                    if (choice == 'replace') {
                      final today = dateKey(nutritionNow(data));
                      await ref
                          .read(nutritionRepositoryProvider)
                          .ensureDay(today);
                      final fresh = await ref.read(repositoryProvider).read();
                      final meal = mealsFor(
                        fresh,
                        today,
                      ).firstWhere((m) => m['slot'] == 'home_shake');
                      final before = Nutrients.fromSnapshot(
                        Map<String, dynamic>.from(meal['snapshot'] as Map),
                      );
                      final after = Nutrients.fromSnapshot(snap);
                      if (context.mounted &&
                          await confirm(
                            context,
                            'مراجعة بديل المشروب',
                            shown(
                              'المخطط ${before['kcal'].format()} سعرة و${before['protein_g'].format()} غ بروتين.\nالبديل ${after['kcal'].format()} سعرة و${after['protein_g'].format()} غ بروتين${after.complete ? '' : ' (المعروف فقط؛ الملصق ناقص)'}.\nسيستبدل المشروب المخطط دون تسجيل أكل تلقائي.',
                            ),
                          )) {
                        await ref
                            .read(nutritionRepositoryProvider)
                            .updateMeal(meal['id'], snapshot: snap);
                        await ref
                            .read(repositoryProvider)
                            .change(meal['id'], (m) => m['custom'] = true);
                        await nutritionRefresh(ref);
                        if (context.mounted) {
                          context.push('/nutrition/meal/${meal['id']}');
                        }
                      }
                    }
                  }
                }),
                child: const Text('تسجيل مسحوق مع الخلط الفعلي'),
              ),
              const Text(
                'إذا كان المنتج يحتوي كرياتين، راجع كميته مع جرعتك المنفصلة. لا نفترض أن المنتج خالٍ منه عند غياب الملصق.',
              ),
            ],
          ),
        ),
      ],
    );
  });
}
