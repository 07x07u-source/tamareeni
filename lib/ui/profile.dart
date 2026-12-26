import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timezone/timezone.dart' as tz;

import '../app/providers.dart';
import '../core/model.dart';
import '../data/repository.dart';
import '../features/backup/backup_service.dart';
import 'common.dart';
import 'home.dart';

const applicationVersion = '3.0.0 (12)';

Future<void> editProfile(
  BuildContext context,
  WidgetRef ref,
  AppData data,
) async {
  final p = data.profile;
  final v = await editForm(context, 'بياناتي', [
    FormFieldSpec(
      'name',
      'الاسم',
      initial: p['name'] as String,
      required: true,
    ),
    FormFieldSpec(
      'age',
      'العمر دون تاريخ ميلاد',
      initial: '${p['age']}',
      numeric: true,
      required: true,
    ),
    FormFieldSpec(
      'height',
      'الطول بالسم',
      initial: '${p['height']}',
      numeric: true,
      required: true,
    ),
    FormFieldSpec(
      'reference',
      'الوزن المرجعي بالكجم',
      initial: kg(p['referenceGrams']),
      numeric: true,
      required: true,
    ),
    FormFieldSpec(
      'target',
      'هدف وزن اختياري بالكجم',
      initial: p['targetGrams'] == null ? '' : kg(p['targetGrams']),
      numeric: true,
    ),
    FormFieldSpec(
      'level',
      'المستوى',
      initial: p['level'] as String,
      required: true,
    ),
    FormFieldSpec(
      'goal',
      'الهدف',
      initial: p['goal'] as String,
      required: true,
    ),
  ]);
  if (v == null) return;
  if (number(v['age'] as String)! < 1 ||
      number(v['age'] as String)! > 120 ||
      number(v['height'] as String)! < 50 ||
      number(v['height'] as String)! > 250 ||
      grams(v['reference'] as String)! <= 0) {
    throw const FormatException('تحقق من العمر والطول والوزن المرجعي.');
  }
  await ref.read(repositoryProvider).change('profile', (p) {
    p.addAll({
      'name': v['name'],
      'age': number(v['age'] as String)!.toInt(),
      'height': number(v['height'] as String),
      'referenceGrams': grams(v['reference'] as String),
      'targetGrams': grams(v['target'] as String),
      'level': v['level'],
      'goal': v['goal'],
    });
  });
}

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => dataView(ref, (data) {
    Future<void> setting(String key, dynamic value) =>
        ref.read(repositoryProvider).change('settings', (s) => s[key] = value);
    return PageList(
      title: 'المزيد',
      children: [
        Panel(
          child: ListTile(
            leading: const Icon(Icons.history_rounded),
            title: const Text('سجل التمارين'),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: () => context.push('/history'),
          ),
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                data.profile['name'] as String,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              Text(
                '${data.profile['age']} سنة · ${data.profile['height']} سم · ${data.profile['level']}',
              ),
              Text(data.profile['goal'] as String),
              TextButton(
                onPressed: () =>
                    guard(context, () => editProfile(context, ref, data)),
                child: const Text('تعديل بياناتي'),
              ),
            ],
          ),
        ),
        const Section('أدواتك'),
        Panel(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.checklist_rounded),
                title: const Text('مهام اليوم'),
                subtitle: const Text('خطوات واضحة للتدريب والراحة'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => context.push('/tasks'),
              ),
              ListTile(
                leading: const Icon(Icons.tune_rounded),
                title: const Text('أحمالي'),
                subtitle: const Text('بالكيلوجرام، لكل تمرين وجهاز'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => context.push('/loads'),
              ),
              ListTile(
                leading: const Icon(Icons.headphones_rounded),
                title: const Text('موسيقاك'),
                subtitle: const Text('YouTube وSpotify أثناء التنقل'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => context.push('/music'),
              ),
            ],
          ),
        ),
        const Section('المظهر والاستخدام'),
        Panel(
          child: Column(
            children: [
              DropdownButtonFormField<String>(
                initialValue: data.settings['theme'] as String,
                decoration: const InputDecoration(labelText: 'المظهر'),
                items: const [
                  DropdownMenuItem(value: 'dark', child: Text('داكن')),
                  DropdownMenuItem(value: 'light', child: Text('فاتح')),
                  DropdownMenuItem(
                    value: 'system',
                    child: Text('اتباع النظام'),
                  ),
                ],
                onChanged: (v) => setting('theme', v),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('مؤثرات مخففة'),
                subtitle: const Text('حركة أقل وزجاج أخف. الفيديو يبدأ بطلبك.'),
                value: data.settings['reduced'] == true,
                onChanged: (v) => setting('reduced', v),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('الأرقام العربية في المؤشرات'),
                subtitle: const Text('حقول الإدخال تقبل ٧٫٥ و7.5 دائمًا'),
                value: data.settings['arabicNumbers'] == true,
                onChanged: (v) => setting('arabicNumbers', v),
              ),
            ],
          ),
        ),
        const Section('التنبيهات'),
        Panel(
          child: Column(
            children: [
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('صوت التنبيه'),
                value: data.settings['sound'] == true,
                onChanged: (v) => guard(context, () async {
                  await setting('sound', v);
                  await ref.read(restProvider).scheduleReminders();
                }),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('اهتزاز التنبيه'),
                value: data.settings['vibration'] == true,
                onChanged: (v) => guard(context, () async {
                  await setting('vibration', v);
                  await ref.read(restProvider).scheduleReminders();
                }),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('تنبيه انتهاء الراحة'),
                subtitle: const Text('الإذن اختياري؛ رفضه لا يعطل المؤقت'),
                value: data.settings['notifications'] == true,
                onChanged: (v) => guard(context, () async {
                  final enabled = v
                      ? await ref.read(bridgeProvider).permission()
                      : false;
                  await setting('notifications', enabled);
                  if (!enabled) await ref.read(bridgeProvider).cancel(1);
                }),
              ),
            ],
          ),
        ),
        const Section('الخطة والبيانات'),
        Panel(
          child: ListTile(
            leading: const Icon(Icons.cloud_outlined),
            title: const Text('الأرشيف الخاص'),
            subtitle: const Text('مزامنة تلقائية لكل تغييري وصوري'),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: () => context.push('/cloud'),
          ),
        ),
        Panel(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              if (Platform.isIOS)
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('توقيت التدريب حسب الجهاز'),
                  value: data.settings['zoneMode'] == 'device',
                  onChanged: (v) => guard(context, () async {
                    await setting('zoneMode', v ? 'device' : 'fixed');
                    await ref.read(nutritionServiceProvider).refresh();
                  }),
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                enabled:
                    !Platform.isIOS || data.settings['zoneMode'] != 'device',
                title: const Text('المنطقة الزمنية'),
                subtitle: Text(data.settings['zone'] as String),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => guard(context, () async {
                  final v = await editForm(context, 'المنطقة الزمنية', [
                    FormFieldSpec(
                      'zone',
                      'اسم IANA مثل Asia/Riyadh',
                      initial: data.settings['zone'] as String,
                      required: true,
                    ),
                  ]);
                  if (v != null) {
                    try {
                      tz.getLocation(v['zone'] as String);
                    } catch (_) {
                      throw const FormatException(
                        'اسم المنطقة الزمنية غير معروف.',
                      );
                    }
                    await setting('zone', v['zone']);
                    await ref.read(restProvider).scheduleReminders();
                  }
                }),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('تذكيرات التمرين والوزن'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => context.push('/reminders'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('تاريخ بداية البرنامج والأيام'),
                subtitle: Text(
                  displayDate(data.settings['startDate'] as String),
                ),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => context.push('/setup'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('النسخ الاحتياطي والاستعادة'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => context.push('/backup'),
              ),
            ],
          ),
        ),
        const Section('خصوصيتك'),
        const Panel(
          child: Text(
            'سجلك وصورك محفوظة محليًا، وتُؤرشف تغييراتها تلقائيًا في حسابك الخاص على Supabase. الدخول للبريد المحدد وحده. يستمر العمل دون إنترنت بعد أول تحقق، ويُستأنف الرفع عند الاتصال. تشغيل الفيديو والموسيقى يتصل بمقدميهما عند طلبك. لا تُؤرشف رموز الدخول أو كلمات المرور.',
          ),
        ),
        TextButton(
          onPressed: () => guard(context, () async {
            if (!await confirm(
              context,
              'بدء سجل جديد؟',
              'سيعود التطبيق للإعدادات والخطة الافتراضية ويُزال السجل المعروض. يبقى تاريخ التمارين والصور والتعديلات محفوظًا في الأرشيف الخاص، محليًا وفي Supabase. هذا لا يمحو الأرشيف. صدّر لقطة للاستعادة قبل المتابعة.',
              action: 'بدء سجل جديد',
            )) {
              return;
            }
            await ref.read(restProvider).stop();
            await ref.read(gymProvider).stop();
            await ref.read(musicProvider).clear();
            for (var i = 100; i < 200; i++) {
              await ref.read(bridgeProvider).cancel(i);
            }
            await ref.read(repositoryProvider).archive?.scanFiles();
            await ref.read(repositoryProvider).reset();
            final root = ref.read(rootProvider);
            for (final name in ['photos', 'exports']) {
              final folder = Directory('${root.path}/$name');
              if (await folder.exists()) await folder.delete(recursive: true);
            }
            await ref.read(repositoryProvider).ensureSchedules();
            if (context.mounted) context.go('/');
          }),
          child: Text(
            'بدء سجل جديد',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.info_outline),
          title: const Text('حول التطبيق والمصادر'),
          onTap: () => showAboutDialog(
            context: context,
            applicationName: 'تماريني',
            applicationVersion: applicationVersion,
            applicationLegalese: 'فيديوهات شرح من ناشريها عبر مشغّل YouTube الرسمي. مصدر كل فيديو ظاهر في صفحة التمرين.\nالصور المحلية: free-exercise-db · Public domain.',
          ),
        ),
        const Text(
          'تماريني · $applicationVersion',
          textAlign: TextAlign.center,
        ),
      ],
    );
  });
}

class SetupScreen extends ConsumerWidget {
  const SetupScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => dataView(
    ref,
    (data) => PageList(
      title: 'إعداد البداية',
      children: [
        const Text('يمكنك إكمال هذه الخيارات الآن أو تعديلها لاحقًا.'),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('البيانات الأساسية'),
          subtitle: Text(
            '${data.profile['name']} · ${data.profile['age']} سنة',
          ),
          onTap: () => guard(context, () => editProfile(context, ref, data)),
          trailing: const Icon(Icons.edit_outlined),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('تاريخ بداية البرنامج'),
          subtitle: Text(displayDate(data.settings['startDate'] as String)),
          trailing: const Icon(Icons.calendar_month),
          onTap: () => guard(context, () async {
            final date = await showDatePicker(
              context: context,
              initialDate: DateTime.parse(data.settings['startDate'] as String),
              firstDate: DateTime(2020),
              lastDate: DateTime(DateTime.now().year + 1),
            );
            if (date == null) return;
            await ref.read(repositoryProvider).change('settings', (s) {
              s['startDate'] = dateKey(date);
              s['scheduledThrough'] = dateKey(
                data.now().subtract(const Duration(days: 1)),
              );
              s['scheduleEpoch'] = ids.v4();
            });
            for (final p
                in data
                    .of('schedule')
                    .where(
                      (p) =>
                          !data.sessions.any(
                            (s) => s['scheduleId'] == p['id'],
                          ) &&
                          (p['date'] as String).compareTo(
                                dateKey(data.now()),
                              ) >=
                              0,
                    )) {
              await ref.read(repositoryProvider).remove(p['id'] as String);
            }
            await ref.read(repositoryProvider).ensureSchedules();
          }),
        ),
        const Text('الأيام والأوقات'),
        ...data.days.map(
          (day) => ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${weekdays[day['weekday'] as int]} · ${day['name']}'),
            subtitle: Text(
              '${day['hour']}:${(day['minute'] as int).toString().padLeft(2, '0')}',
            ),
            trailing: const Icon(Icons.schedule),
            onTap: () => guard(context, () async {
              final time = await showTimePicker(
                context: context,
                initialTime: TimeOfDay(
                  hour: day['hour'] as int,
                  minute: day['minute'] as int,
                ),
              );
              if (time == null) return;
              await ref.read(repositoryProvider).change(day['id'] as String, (
                d,
              ) {
                d['hour'] = time.hour;
                d['minute'] = time.minute;
              });
              for (final p
                  in data
                      .of('schedule')
                      .where(
                        (p) =>
                            p['dayId'] == day['id'] &&
                            (p['date'] as String).compareTo(
                                  dateKey(data.now()),
                                ) >=
                                0 &&
                            !data.sessions.any(
                              (s) => s['scheduleId'] == p['id'],
                            ),
                      )) {
                await ref.read(repositoryProvider).change(p['id'] as String, (
                  r,
                ) {
                  r['hour'] = time.hour;
                  r['minute'] = time.minute;
                });
              }
            }),
          ),
        ),
        TextButton(
          onPressed: () => context.push('/plans'),
          child: const Text('تحرير أيام الخطة'),
        ),
        TextButton(
          onPressed: () => context.push('/reminders'),
          child: const Text('تفضيلات التنبيهات'),
        ),
        AsyncButton(
          label: 'حفظ وبدء الاستخدام',
          onPressed: () async {
            await ref
                .read(repositoryProvider)
                .change('settings', (s) => s['onboarded'] = true);
            if (context.mounted) context.go('/');
          },
        ),
        TextButton(
          onPressed: () async {
            await ref
                .read(repositoryProvider)
                .change('settings', (s) => s['onboarded'] = true);
            if (context.mounted) context.go('/');
          },
          child: const Text('تجاوز الإعداد الآن'),
        ),
      ],
    ),
  );
}

class RemindersScreen extends ConsumerWidget {
  const RemindersScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => dataView(
    ref,
    (data) => PageList(
      title: 'التذكيرات',
      children: [
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('تفعيل تذكيرات التمرين والوزن'),
          value: data.settings['reminders'] == true,
          onChanged: (v) => guard(context, () async {
            final enabled = v
                ? await ref.read(bridgeProvider).permission()
                : false;
            await ref
                .read(repositoryProvider)
                .change('settings', (s) => s['reminders'] = enabled);
            await ref.read(restProvider).scheduleReminders();
            if (v && !enabled && context.mounted) {
              message(
                context,
                'الإشعارات غير مسموحة. يمكنك تفعيلها من إعدادات الجهاز.',
              );
            }
          }),
        ),
        Text(
          Platform.isIOS
              ? 'تُجدول أقرب المواعيد حسب توقيت التدريب وساعات الهدوء، وتتجدد عند فتح التطبيق.'
              : 'قد يؤخر Android التنبيهات غير الدقيقة. بعد Force Stop أعد فتح التطبيق لاستعادة الجدولة.',
        ),
        for (final option in [
          (
            'pplAlerts',
            'تنبيهات الحصص',
            data.find('reminder_workout')?['enabled'] != false,
          ),
          ('leadHour', 'التذكير الأول قبل التمرين', true),
          ('leadHalf', 'التذكير الثاني قبل التمرين', true),
          ('startAlert', 'عند بداية الحصة', true),
          ('followWorkout', 'تذكير عند عدم الإكمال', false),
          ('weeklySummary', 'ملخص السبت', true),
          ('recordAlert', 'رقم شخصي جديد', true),
          ('restAlert', 'انتهاء الراحة عند تفعيل تنبيهات المؤقت', true),
          ('sound', 'صوت التنبيهات', true),
        ])
          SwitchListTile.adaptive(
            title: Text(option.$2),
            value: data.settings[option.$1] ?? option.$3,
            onChanged: (v) => guard(context, () async {
              await ref
                  .read(repositoryProvider)
                  .change('settings', (s) => s[option.$1] = v);
              if (['sound', 'restAlert'].contains(option.$1)) {
                await ref.read(restProvider).reconcile();
              }
            }),
          ),
        ListTile(
          title: const Text('فواصل التذكير بالدقائق'),
          subtitle: Text(
            'قبل الموعد بـ ${data.settings['firstLead'] ?? 60} و${data.settings['secondLead'] ?? 30} · بعده بـ ${data.settings['followMinutes'] ?? 90}',
          ),
          onTap: () => guard(context, () async {
            final values = await editForm(context, 'الفواصل بالدقائق', [
              for (final field in [
                ('firstLead', 'التذكير الأول', 60),
                ('secondLead', 'التذكير الثاني', 30),
                ('followMinutes', 'بعد الموعد', 90),
              ])
                FormFieldSpec(
                  field.$1,
                  field.$2,
                  numeric: true,
                  required: true,
                  initial: '${data.settings[field.$1] ?? field.$3}',
                ),
            ]);
            if (values == null) return;
            await ref.read(repositoryProvider).change('settings', (s) {
              for (final key in values.keys) {
                final n = number(values[key]);
                if (n == null || n < 1 || n > 360 || n % 1 != 0) {
                  throw const FormatException('اختر من دقيقة إلى 360 دقيقة.');
                }
                s[key] = n.toInt();
              }
            });
          }),
        ),
        ListTile(
          title: const Text('وقت ملخص السبت'),
          subtitle: Text(
            TimeOfDay(
              hour: (data.settings['summaryMinutes'] ?? 1080) ~/ 60,
              minute: (data.settings['summaryMinutes'] ?? 1080) % 60,
            ).format(context),
          ),
          onTap: () => guard(context, () async {
            final n = data.settings['summaryMinutes'] as int? ?? 1080;
            final t = await showTimePicker(
              context: context,
              initialTime: TimeOfDay(hour: n ~/ 60, minute: n % 60),
            );
            if (t != null) {
              await ref
                  .read(repositoryProvider)
                  .change(
                    'settings',
                    (s) => s['summaryMinutes'] = t.hour * 60 + t.minute,
                  );
            }
          }),
        ),
        ListTile(
          title: const Text('تعديل أوقات التدريب'),
          onTap: () => context.push('/setup'),
        ),
        Builder(
          builder: (c) {
            const id = 'reminder_weight';
            final reminder =
                data.find(id) ??
                {
                  'id': id,
                  'type': 'weight',
                  'name': 'قياس الوزن',
                  'enabled': false,
                  'days': [DateTime.sunday],
                  'hour': 8,
                  'minute': 0,
                };
            return Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: Text(reminder['name'] as String),
                    value: reminder['enabled'] == true,
                    onChanged: (v) => guard(context, () async {
                      reminder['enabled'] = v;
                      await ref
                          .read(repositoryProvider)
                          .put('reminder', reminder);
                      await ref.read(restProvider).scheduleReminders();
                    }),
                  ),
                  Wrap(
                    spacing: 4,
                    children: List.generate(7, (i) {
                      final day = trainingWeek[i];
                      return FilterChip(
                        label: Text(weekdays[day]),
                        selected: (reminder['days'] as List).contains(day),
                        onSelected: (v) => guard(context, () async {
                          final days = List<int>.from(reminder['days'] as List);
                          if (v) {
                            days.add(day);
                          } else {
                            days.remove(day);
                          }
                          reminder['days'] = days;
                          await ref
                              .read(repositoryProvider)
                              .put('reminder', reminder);
                          await ref.read(restProvider).scheduleReminders();
                        }),
                      );
                    }),
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.schedule),
                    label: Text(
                      '${reminder['hour']}:${(reminder['minute'] as int).toString().padLeft(2, '0')}',
                    ),
                    onPressed: () => guard(context, () async {
                      final t = await showTimePicker(
                        context: context,
                        initialTime: TimeOfDay(
                          hour: reminder['hour'] as int,
                          minute: reminder['minute'] as int,
                        ),
                      );
                      if (t != null) {
                        reminder['hour'] = t.hour;
                        reminder['minute'] = t.minute;
                        await ref
                            .read(repositoryProvider)
                            .put('reminder', reminder);
                        await ref.read(restProvider).scheduleReminders();
                      }
                    }),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    ),
  );
}

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});
  @override
  ConsumerState<BackupScreen> createState() => _BackupState();
}

class _BackupState extends ConsumerState<BackupScreen> {
  bool photos = true;
  String status = '';
  Future<void> export(String type) async {
    final file = await ref
        .read(backupProvider)
        .export(type: type, photos: photos);
    final success = await ref
        .read(bridgeProvider)
        .export(
          file.path,
          file.uri.pathSegments.last,
          type == 'full'
              ? 'application/zip'
              : type == 'json'
              ? 'application/json'
              : 'text/csv',
        );
    if (mounted) {
      setState(
        () => status = success
            ? 'تم التصدير إلى الوجهة المختارة.'
            : 'أُلغي اختيار الوجهة؛ النسخة الداخلية متاحة أدناه.',
      );
    }
  }

  @override
  Widget build(BuildContext context) => dataView(
    ref,
    (data) => PageList(
      title: 'النسخ والاستعادة',
      children: [
        if (Platform.isIOS)
          const Panel(
            child: Text(
              'قبل إعادة التثبيت أو تغيير حساب التوقيع، احفظ نسخة كاملة مع الصور في «الملفات» خارج مجلد تماريني. حذف التطبيق قد يمحو بياناته المحلية.',
            ),
          ),
        const Panel(
          child: Text(
            'النسخة تتضمن بيانات شخصية. اختر وجهة آمنة خارج التطبيق. تُؤرشف النسخ الداخلية تلقائيًا في حسابك الخاص؛ حذف التطبيق قد يفقد التغييرات التي لم تكتمل مزامنتها بعد.',
          ),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('تضمين الصور في النسخة الكاملة'),
          value: photos,
          onChanged: (v) => setState(() => photos = v),
        ),
        AsyncButton(
          label: 'تصدير نسخة كاملة .tamareeni',
          icon: Icons.save_alt,
          onPressed: () => export('full'),
        ),
        OutlinedButton(
          onPressed: () => guard(context, () => export('json')),
          child: const Text('JSON للبيانات فقط، دون الصور'),
        ),
        OutlinedButton(
          onPressed: () => guard(context, () => export('csv')),
          child: const Text('CSV للسجلات والقياسات'),
        ),
        const Text(
          'CSV للتحليل؛ ليس بديلًا للنسخة الكاملة. الحد المدعوم للاستيراد 256 ميجابايت، و64 ميجابايت لبيانات JSON.',
        ),
        if (status.isNotEmpty) Text(status),
        const Section('استعادة نسخة'),
        AsyncButton(
          label: 'اختيار ملف وفحصه',
          icon: Icons.restore,
          onPressed: () async {
            final path = await ref.read(bridgeProvider).pick();
            if (path == null) return;
            BackupPreview? preview;
            try {
              preview = await ref.read(backupProvider).inspect(File(path));
              if (!context.mounted) return;
              final mode = await showDialog<String>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('معاينة الاستعادة'),
                  content: Text(
                    'المستورَد: ${preview!.count('session')} حصص، ${preview.count('measurement')} قياسات، ${preview.count('photo')} صور.\nالحالي: ${data.sessions.length} حصص، ${data.of('measurement').length} قياسات.\nيُحفظ ملف كامل للحالة الحالية داخل التطبيق قبل التغيير. صدّره خارجيًا لحمايته.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('رجوع'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(c, 'merge'),
                      child: const Text('دمج مع سياسة تعارض'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(c, 'replace'),
                      child: const Text('استبدال كامل'),
                    ),
                  ],
                ),
              );
              if (mode == null || !context.mounted) return;
              var policy = 'reject';
              if (mode == 'merge') {
                final v = await editForm(context, 'سياسة التعارض', [
                  const FormFieldSpec(
                    'policy',
                    'عند وجود معرف متطابق بمحتوى مختلف',
                    initial: 'current',
                    options: {
                      'current': 'الاحتفاظ بالحالي، بما فيه الحذف',
                      'incoming': 'استخدام المستورد، قد يعيد سجلات محذوفة',
                      'reject': 'إيقاف الدمج عند أي تعارض',
                    },
                  ),
                ]);
                if (v == null) return;
                policy = v['policy'] as String;
              }
              if (!context.mounted ||
                  !await confirm(
                    context,
                    mode == 'replace' ? 'تأكيد استبدال كامل' : 'تأكيد الدمج',
                    mode == 'replace'
                        ? 'سيستبدل الملف جميع البيانات الحالية بعد حفظ نسخة داخلية.'
                        : 'تُطبق سياسة التعارض المختارة، والمعرفات المتطابقة لا تتكرر.',
                    action: 'استعادة',
                  )) {
                return;
              }
              await ref.read(restProvider).stop();
              await ref.read(gymProvider).stop();
              await ref.read(musicProvider).close();
              await ref
                  .read(backupProvider)
                  .restore(preview, merge: mode == 'merge', conflict: policy);
              preview = null;
              await ref.read(restProvider).scheduleReminders();
              await ref.read(nutritionServiceProvider).refresh();
              if (mounted) setState(() => status = 'اكتملت الاستعادة.');
            } finally {
              final file = File(path);
              if (await file.exists()) await file.delete();
              if (preview != null && await preview.stage.exists()) {
                await preview.stage.delete(recursive: true);
              }
            }
          },
        ),
        const Section('النسخ الداخلية قبل الاستعادة'),
        FutureBuilder<List<FileSystemEntity>>(
          future: Directory('${ref.read(rootProvider).path}/exports')
              .exists()
              .then(
                (exists) => exists
                    ? Directory('${ref.read(rootProvider).path}/exports')
                          .list()
                          .toList()
                    : <FileSystemEntity>[],
              ),
          builder: (c, s) {
            final files = s.data ?? [];
            if (files.isEmpty) return const Empty('لا توجد نسخ داخلية بعد.');
            return Column(
              children: files.reversed
                  .take(10)
                  .map(
                    (file) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        file.uri.pathSegments.last,
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: IconButton(
                        tooltip: 'تصدير هذا الملف',
                        icon: const Icon(Icons.save_alt),
                        onPressed: () => guard(context, () async {
                          await ref
                              .read(bridgeProvider)
                              .export(
                                file.path,
                                file.uri.pathSegments.last,
                                'application/octet-stream',
                              );
                        }),
                      ),
                    ),
                  )
                  .toList(),
            );
          },
        ),
      ],
    ),
  );
}
