import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;

import '../app/providers.dart';
import '../core/model.dart';
import '../data/machine_plan.dart';
import 'common.dart';
import 'load_guidance.dart';
import 'home.dart';
import 'visuals.dart';

const availabilityNames = {
  'unknown': 'لم أتحقق بعد',
  'available': 'متوفر في ناديي',
  'unavailable': 'غير متوفر في ناديي',
};
String equipmentProfileId(String id) => 'equipment_profile_$id';
Json equipmentProfile(String id) => {
  'id': equipmentProfileId(id),
  'equipmentId': id,
  'availability': 'unknown',
  'model': '',
  'deviceLabel': '',
  'seat': '',
  'pad': '',
  'grip': '',
  'images': <String>[],
};

class EquipmentSummary extends StatelessWidget {
  final Json exercise;
  final bool load;
  const EquipmentSummary(this.exercise, {this.load = true, super.key});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        exercise['english'] as String? ?? '',
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.right,
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 6),
      Text('الجهاز أو الأداة: ${equipmentAr(exercise)}'),
      if (equipmentEn(exercise).isNotEmpty)
        Text(
          equipmentEn(exercise),
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.right,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      if (load)
        Text(
          'تسجيل الوزن: ${loadHelp(exercise)}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      if (exercise['optional'] == true)
        const Text('اختياري · لا يؤثر في إكمال اليوم الأساسي'),
      if (maps(exercise['equipmentSetup'])
          .any((p) => p['availability'] == 'unavailable'))
        const Text(
          'أداة غير متوفرة حسب إعدادك؛ اختر بديلًا أو تجاوز الإضافة مع سبب.',
        ),
      if (maps(exercise['equipmentSetup']).isNotEmpty)
        DetailFold(
          title: 'إعداد محفوظ لهذه الحصة',
          children: [
            for (final setup in maps(exercise['equipmentSetup']))
              for (final field in {
                'deviceLabel': 'اسم الجهاز',
                'model': 'الموديل',
                'seat': 'المقعد',
                'pad': 'الوسادة',
                'grip': 'المقبض',
              }.entries)
                if ((setup[field.key] as String? ?? '').isNotEmpty)
                  Text('${field.value}: ${setup[field.key]}'),
          ],
        ),
    ],
  );
}

class EquipmentScreen extends ConsumerStatefulWidget {
  const EquipmentScreen({super.key});
  @override
  ConsumerState<EquipmentScreen> createState() => _EquipmentState();
}

class _EquipmentState extends ConsumerState<EquipmentScreen> {
  String query = '';
  @override
  Widget build(BuildContext context) => dataView(ref, (data) {
    final all = data.of('equipment');
    final rows = all
        .where(
          (e) =>
              '${e['nameAr']} ${e['nameEn']} ${(e['aliases'] as List).join(' ')}'
                  .toLowerCase()
                  .contains(query.trim().toLowerCase()),
        )
        .toList();
    return PageList(
      title: 'دليل الأجهزة والأدوات',
      children: [
        const Text(
          'تحقق من الجهاز في ناديك. الأسماء عامة، ولا نفترض توفره أو شركة أو موديلًا محددًا.',
        ),
        TextField(
          key: const ValueKey('equipment-search'),
          decoration: const InputDecoration(
            labelText: 'اسم الجهاز بالعربية أو الإنجليزية أو الاسم الشائع',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (v) => setState(() => query = v),
        ),
        Text('${rows.length} جهازًا وأداة'),
        if (rows.isEmpty)
          const Empty('لا يوجد جهاز مطابق. جرّب الاسم الشائع أو اسمًا أقصر.'),
        for (final equipment in rows)
          Panel(
            padding: EdgeInsets.zero,
            child: ListTile(
              title: Text(equipment['nameAr'] as String),
              subtitle: Text(
                '${equipment['nameEn']}\n${availabilityNames[data.find(equipmentProfileId(equipment['id']))?['availability'] ?? 'unknown']}',
              ),
              trailing: const Icon(Icons.chevron_left),
              onTap: () => context.push('/equipment/${equipment['id']}'),
            ),
          ),
      ],
    );
  });
}

class EquipmentDetailScreen extends ConsumerWidget {
  final String id;
  final String? exerciseId;
  const EquipmentDetailScreen(this.id, {this.exerciseId, super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => dataView(ref, (data) {
    final equipment = data.find(id);
    if (equipment == null) {
      return const PageList(
        title: 'الجهاز',
        children: [Empty('الجهاز غير متاح.')],
      );
    }
    final profile = data.equipmentSettings(id, exerciseId: exerciseId);
    final images = List<String>.from(profile['images'] as List? ?? []);
    final exercises = data
        .of('exercise')
        .where((e) => (e['equipmentIds'] as List? ?? []).contains(id))
        .toList();
    Future<void> edit() => guard(context, () async {
      final v = await editForm(context, 'إعداد جهازي', [
        FormFieldSpec(
          'availability',
          'التوفر',
          initial: profile['availability'],
          options: availabilityNames,
        ),
        if (exerciseId == null)
          FormFieldSpec(
            'model',
            'الشركة والموديل إن عرفتهما (اختياري)',
            initial: profile['model'],
          ),
        if (exerciseId == null)
          FormFieldSpec(
            'deviceLabel',
            'اسم ثابت لتمييز جهازك (اختياري)',
            initial: profile['deviceLabel'] as String? ?? '',
          ),
        FormFieldSpec('seat', 'رقم المقعد (اختياري)', initial: profile['seat']),
        FormFieldSpec('pad', 'موضع الوسادة (اختياري)', initial: profile['pad']),
        FormFieldSpec('grip', 'نوع المقبض (اختياري)', initial: profile['grip']),
      ]);
      if (v == null) return;
      if (v.values.any((v) => v.toString().length > 300)) {
        throw const FormatException(
          'اختصر ملاحظات الجهاز إلى 300 حرف لكل حقل.',
        );
      }
      await ref
          .read(repositoryProvider)
          .saveEquipmentProfile(id, v, exerciseId: exerciseId);
      if (context.mounted) message(context, 'حُفظ إعداد جهازك');
    });
    return PageList(
      title: equipment['nameAr'],
      children: [
        if (exerciseId != null)
          Text('ضبط خاص بحركة ${data.find(exerciseId!)?['name'] ?? ''}'),
        if (exerciseId != null)
          TextButton(
            onPressed: () => context.push('/equipment/$id'),
            child: const Text('اسم الجهاز والموديل والإعداد العام'),
          ),
        Text(
          equipment['nameEn'],
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.right,
        ),
        const Text(
          'تعلّم ضبط هذا الجهاز مع مدرب النادي أول مرة، واتبع تعليمات الجهاز الفعلي. الصورة العامة في الشرح مثال وقد يختلف جهاز ناديك.',
        ),
        const Text(
          'تغيير اسم الجهاز الثابت أو الموديل يفتح نطاق حمل مستقل للحصص الجديدة. ضبط المقعد والمقبض يحفظ ملاحظات الإعداد.',
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(availabilityNames[profile['availability']]!),
              for (final field in {
                'deviceLabel': 'اسم جهازي',
                'model': 'الموديل',
                'seat': 'المقعد',
                'pad': 'الوسادة',
                'grip': 'المقبض',
              }.entries)
                if ((profile[field.key] as String? ?? '').isNotEmpty)
                  Text('${field.value}: ${profile[field.key]}'),
              OutlinedButton.icon(
                onPressed: edit,
                icon: const Icon(Icons.tune),
                label: const Text('ضبط التوفر والمقعد والمقبض'),
              ),
            ],
          ),
        ),
        if (images.isNotEmpty)
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Image.file(
              File(p.join(ref.read(rootProvider).path, images.first)),
              height: 280,
              fit: BoxFit.contain,
              semanticLabel: 'صورتي لجهازي',
              errorBuilder: (_, e, s) =>
                  const Text('تعذر فتح صورة الجهاز. يمكنك استبدالها.'),
            ),
          ),
        OutlinedButton.icon(
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: Text(
            images.isEmpty ? 'إضافة صورة جهازي' : 'استبدال صورة جهازي',
          ),
          onPressed: () => guard(context, () async {
            final source = await ref.read(bridgeProvider).pick(image: true);
            if (source == null) return;
            await ref
                .read(backupProvider)
                .addEquipmentPhoto(File(source), id, exerciseId: exerciseId);
            if (context.mounted) message(context, 'حُفظت صورة الجهاز');
          }),
        ),
        const Section('التمارين التي تستخدم هذه الأداة'),
        for (final ex in exercises)
          ListTile(
            title: Text(ex['name']),
            subtitle: Text(ex['english']),
            onTap: () => context.push('/exercise/${ex['id']}'),
          ),
      ],
    );
  });
}
