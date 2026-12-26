import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/providers.dart';
import '../core/model.dart';
import '../features/progress/training_stats.dart';
import '../data/repository.dart';
import 'common.dart';
import 'consistency.dart';
import 'editorial.dart';
import 'home.dart';
import 'photo_journal.dart';
import 'plans.dart';

const measurementNames = {
  'weight': 'وزن الجسم',
  'chest': 'الصدر',
  'arm': 'الذراع',
  'forearm': 'الساعد',
  'waist': 'الخصر',
  'thigh': 'الفخذ',
  'calf': 'السمانة',
};

class ProgressScreen extends ConsumerStatefulWidget {
  const ProgressScreen({super.key});
  @override
  ConsumerState<ProgressScreen> createState() => _ProgressState();
}

class _ProgressState extends ConsumerState<ProgressScreen> {
  String type = 'weight';
  String? firstDate, secondDate;
  bool showPhotos = true;
  int range = 0;
  Future<void> addMeasurement(AppData data, {Json? existing}) async {
    final v = await editForm(
      context,
      existing == null ? 'إضافة قياس' : 'تحرير القياس',
      [
        FormFieldSpec(
          'type',
          'القياس',
          initial: existing?['type'] as String? ?? type,
          options: measurementNames,
        ),
        FormFieldSpec(
          'value',
          'القيمة: كجم للوزن، سم للقياسات',
          initial: existing?['value']?.toString() ?? '',
          numeric: true,
          required: true,
        ),
        FormFieldSpec(
          'note',
          'ملاحظة',
          initial: existing?['note'] as String? ?? '',
        ),
      ],
    );
    if (v == null || !mounted) return;
    final value = number(v['value'] as String)!;
    if (value <= 0 || value > 1000) {
      throw const FormatException('أدخل قياسًا موجبًا ضمن نطاق معقول.');
    }
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(
        existing?['date'] as String? ?? dateKey(data.now()),
      ),
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (date == null) return;
    await ref.read(repositoryProvider).put('measurement', {
      'id': existing?['id'] ?? ids.v4(),
      'type': v['type'],
      'value': value,
      'unit': v['type'] == 'weight' ? 'kg' : 'cm',
      'date': dateKey(date),
      'note': v['note'],
    });
  }

  @override
  Widget build(BuildContext context) => dataView(ref, (data) {
    final measurements =
        data.of('measurement').where((r) => r['type'] == type).toList()..sort(
          (a, b) => (a['date'] as String).compareTo(b['date'] as String),
        );
    final here = data.now(),
        since = fromPeriod(here, range),
        todayKey = dateKey(here);
    final rows = measurements
        .where(
          (r) =>
              (r['date'] as String).compareTo(since) >= 0 &&
              (r['date'] as String).compareTo(todayKey) <= 0,
        )
        .toList();
    final weekly = <String, List<num>>{};
    for (final r in measurements) {
      (weekly[dateKey(weekStart(DateTime.parse(r['date'] as String)))] ??= [])
          .add(r['value'] as num);
    }
    final wins = achievements(data.sessions, data.of('schedule'));
    final dates = measurements.map((r) => r['date'] as String).toSet().toList();
    final a =
        firstDate ??
        (dates.length > 1 ? dates[dates.length - 2] : dates.firstOrNull);
    final b = secondDate ?? dates.lastOrNull;
    return PageList(
      title: 'تقدمي',
      actions: showPhotos
          ? null
          : [
              IconButton(
                tooltip: 'إضافة قياس',
                icon: const Icon(Icons.add),
                onPressed: () => guard(context, () => addMeasurement(data)),
              ),
            ],
      children: [
        if (data.of('photo').isEmpty)
          const EditorialBanner('progress', height: 136),
        ListTile(
          leading: const Icon(Icons.insights_rounded, color: Color(0xff9671d7)),
          title: const Text('تقرير التدريب'),
          subtitle: const Text('المقارنات والأرقام الشخصية وسجل التمارين'),
          onTap: () => context.push('/training-report'),
        ),
        ConsistencyCard(data: data),
        CupertinoSlidingSegmentedControl<bool>(
          groupValue: showPhotos,
          thumbColor: Theme.of(context).colorScheme.surfaceContainerHighest,
          children: const {
            true: Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text('صور التطور', style: TextStyle(fontSize: 14)),
            ),
            false: Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text('القياسات', style: TextStyle(fontSize: 14)),
            ),
          },
          onValueChanged: (value) => setState(() => showPhotos = value ?? true),
        ),
        if (showPhotos)
          WeeklyPhotoJournal(data: data)
        else ...[
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'الوزن المرجعي: ${kg(data.profile['referenceGrams'])} كجم',
                ),
                if (data.profile['targetGrams'] != null)
                  Text('الهدف: ${kg(data.profile['targetGrams'])} كجم'),
              ],
            ),
          ),
          DropdownButtonFormField<String>(
            initialValue: type,
            decoration: const InputDecoration(labelText: 'نوع القياس'),
            items: measurementNames.entries
                .map(
                  (e) => DropdownMenuItem(value: e.key, child: Text(e.value)),
                )
                .toList(),
            onChanged: (v) => setState(() {
              type = v!;
              firstDate = null;
              secondDate = null;
            }),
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
          HistoryChart(
            rows: rows,
            unit: type == 'weight' ? 'كجم' : 'سم',
            value: (r) => (r['value'] as num).toDouble(),
            onTap: (r) =>
                guard(context, () => addMeasurement(data, existing: r)),
          ),
          if (type == 'weight' && weekly.isNotEmpty)
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('متوسط الوزن الأسبوعي'),
                  ...weekly.entries
                      .toList()
                      .reversed
                      .take(6)
                      .map(
                        (e) => Text(
                          '${displayDate(e.key)}: ${average(e.value)!.toStringAsFixed(2)} كجم · ${e.value.length} قياسات',
                        ),
                      ),
                ],
              ),
            ),
          if (dates.length >= 2)
            Panel(
              child: Column(
                children: [
                  const Section('مقارنة تاريخين'),
                  DropdownButtonFormField<String>(
                    key: ValueKey('a_$type'),
                    initialValue: a,
                    decoration: const InputDecoration(
                      labelText: 'التاريخ الأول',
                    ),
                    items: dates
                        .map(
                          (d) => DropdownMenuItem(
                            value: d,
                            child: Text(displayDate(d)),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() => firstDate = v),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: ValueKey('b_$type'),
                    initialValue: b,
                    decoration: const InputDecoration(
                      labelText: 'التاريخ الثاني',
                    ),
                    items: dates
                        .map(
                          (d) => DropdownMenuItem(
                            value: d,
                            child: Text(displayDate(d)),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() => secondDate = v),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'التغير بين متوسط القياسات في التاريخين: ${((average(measurements.where((r) => r['date'] == b).map((r) => r['value'] as num)) ?? 0) - (average(measurements.where((r) => r['date'] == a).map((r) => r['value'] as num)) ?? 0)).toStringAsFixed(2)} ${type == 'weight' ? 'كجم' : 'سم'}',
                  ),
                ],
              ),
            ),
          ...rows.reversed
              .take(30)
              .map(
                (r) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${r['value']} ${r['unit'] == 'kg' ? 'كجم' : 'سم'}',
                  ),
                  subtitle: Text(
                    '${displayDate(r['date'] as String)} · ${r['note']}',
                  ),
                  onTap: () =>
                      guard(context, () => addMeasurement(data, existing: r)),
                  trailing: IconButton(
                    tooltip: 'حذف القياس',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => guard(context, () async {
                      if (await confirm(
                        context,
                        'حذف القياس',
                        'سيعاد حساب المتوسط والرسم.',
                      )) {
                        await ref
                            .read(repositoryProvider)
                            .remove(r['id'] as String);
                      }
                    }),
                  ),
                ),
              ),
          const Section('تقدم التمارين'),
          TextButton.icon(
            onPressed: () => context.push('/library'),
            icon: const Icon(Icons.show_chart),
            label: const Text('اختيار تمرين لعرض الأداء والأرقام القياسية'),
          ),
          const Section('الإنجازات'),
          if (wins.isEmpty)
            const Empty('تظهر الإنجازات من حصصك الفعلية.')
          else
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: wins.map((w) => Text('✓ $w')).toList(),
              ),
            ),
        ],
      ],
    );
  });
}
