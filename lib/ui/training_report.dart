import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/model.dart';
import '../core/load_guide.dart';
import '../data/seed.dart';
import '../features/progress/training_stats.dart';
import 'common.dart';
import 'home.dart';

class TrainingReport extends ConsumerStatefulWidget {
  const TrainingReport({super.key});
  @override
  ConsumerState<TrainingReport> createState() => _TrainingReportState();
}

class _TrainingReportState extends ConsumerState<TrainingReport> {
  int period = 30;
  String query = '', status = 'all';
  @override
  Widget build(BuildContext context) => dataView(ref, (data) {
    final now = data.now(), today = dateKey(now);
    final start = weekStart(now);
    final month = DateTime(now.year, now.month);
    final thisWeek = TrainingStats(
      data,
      dateKey(start),
      dateKey(DateTime(start.year, start.month, start.day + 6)),
    );
    final prev = TrainingStats(
      data,
      dateKey(DateTime(start.year, start.month, start.day - 7)),
      dateKey(DateTime(start.year, start.month, start.day - 1)),
    );
    final current = TrainingStats(data, dateKey(month), today);
    final prior = TrainingStats(
      data,
      dateKey(DateTime(now.year, now.month - 1)),
      dateKey(DateTime(now.year, now.month, 0)),
    );
    final stats = TrainingStats(data, fromPeriod(now, period), today);
    final filtered = stats.log.reversed.where(
      (s) =>
          (status == 'all' || s['status'] == status) &&
          [
            s['name'],
            s['localDate'],
            ...maps(s['exercises'])
                .expand((e) => [e['name'], e['english'], e['equipmentId']]),
          ].join(' ').toLowerCase().contains(query.trim().toLowerCase()),
    );
    final ranked = stats.direct.keys.toList()
      ..sort((a, b) => stats.direct[b]!.compareTo(stats.direct[a]!));
    Widget comparison(
      String label,
      TrainingStats current,
      TrainingStats previous,
    ) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.titleMedium),
          Text(
            '${current.complete} حصص مكتملة مقابل ${previous.complete} في الفترة السابقة',
          ),
          Text(
            '${current.sets} مجموعة مقابل ${previous.sets}  ·  ${current.reps} عدة مقابل ${previous.reps}',
          ),
        ],
      ),
    );
    return PageList(
      title: 'تقرير التدريب',
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              comparison('هذا الأسبوع من الأحد', thisWeek, prev),
              const Divider(),
              comparison('هذا الشهر حتى اليوم', current, prior),
            ],
          ),
        ),
        Wrap(
          spacing: 6,
          children: [
            for (final p in const {
              7: '7 أيام',
              30: '30 يومًا',
              90: '90 يومًا',
              180: '6 أشهر',
              365: 'سنة',
              0: 'الكل',
            }.entries)
              ChoiceChip(
                label: Text(p.value),
                selected: period == p.key,
                onSelected: (_) => setState(() => period = p.key),
              ),
          ],
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${stats.complete} حصص مكتملة',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              Text(
                'الالتزام حتى اليوم  ${stats.adherence}   ·   متوسط المدة  ${stats.duration}',
              ),
              const Divider(),
              Text('${stats.movements} تمرينًا  ·  ${stats.sets} مجموعة عمل'),
              Text('${stats.reps} عدة  ·  ${stats.seconds} ثانية ثبات'),
              Text(
                '${stats.tonnage.toStringAsFixed(1)} كجم × عدة',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const Text(
                'الأحمال الخارجية فقط. نحسب الدامبلين عند العمل معًا والجهة المؤكدة مرة واحدة. تحتفظ الحصص القديمة بأساسها المسجّل.',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
        Section('${stats.records.length} أرقام شخصية جديدة'),
        const Text(
          'نتجاوز أفضل حمل سابق للجهاز، أو أفضل أداء بوزن الجسم. أول قياس خط أساس. في الثبات والعدات الجانبية نعتمد الأقل. عند اختلاف الأوزان نعرض أثقل جهة.',
        ),
        for (final r in stats.records.reversed)
          ListTile(
            title: Text(r['name']),
            subtitle: Text("${r['value']} · ${r['date']}"),
            onTap: () => context.push('/session/${r['sessionId']}'),
          ),
        const Section('المجموعات المباشرة حسب العضلة'),
        if (stats.sets == 0)
          const Empty()
        else
          Panel(
            child: Column(
              children: [
                for (final key in ranked)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Expanded(child: Text(muscles[key] ?? key)),
                        Expanded(
                          child: LinearProgressIndicator(
                            value:
                                stats.direct[key]! /
                                (stats.direct[ranked.first]! + 0.001),
                            color: const Color(0xff9671d7),
                          ),
                        ),
                        SizedBox(
                          width: 38,
                          child: Text(
                            '${stats.direct[key]}',
                            textAlign: TextAlign.end,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        const Section('أعلى الأوزان حسب الجهاز'),
        for (final r in stats.best.values)
          ListTile(
            title: Text(r['name']),
            subtitle: Text(
              '${deviceName(r['exercise'])} · ${kg(r['grams'])} كجم',
            ),
            onTap: () => context.push('/exercise/${r['id']}'),
          ),
        const Section('السجل في الفترة المختارة'),
        TextField(
          onChanged: (v) => setState(() => query = v),
          decoration: const InputDecoration(
            labelText: 'اسم التمرين أو الحصة أو التاريخ',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        Wrap(
          spacing: 5,
          children: [
            for (final key in [
              'all',
              'completed',
              'partial',
              'running',
              'paused',
              'cancelled',
            ])
              ChoiceChip(
                selected: status == key,
                label: Text(stateNames[key] ?? 'الكل'),
                onSelected: (_) => setState(() => status = key),
              ),
          ],
        ),
        if (filtered.isEmpty) const Empty('لا توجد حصص مطابقة.'),
        for (final s in filtered)
          ListTile(
            title: Text(s['name']),
            subtitle: Text('${s['localDate']} · ${stateNames[s['status']]}'),
            onTap: () => context.push('/session/${s['id']}'),
          ),
      ],
    );
  });
}
