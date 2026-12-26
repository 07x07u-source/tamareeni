import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../app/providers.dart';
import '../features/backup/backup_service.dart';
import '../features/cloud/cloud_service.dart';
import '../features/archive/archive_store.dart';
import 'common.dart';

class CloudScreen extends ConsumerStatefulWidget {
  const CloudScreen({super.key});
  @override
  ConsumerState<CloudScreen> createState() => _CloudState();
}

class _CloudState extends ConsumerState<CloudScreen> {
  final email = TextEditingController(text: privateAccountEmail);
  late final archive = ref.read(archiveProvider);
  late final service = ref.read(cloudProvider);
  bool busy = false, sent = false, photos = false, ready = false;
  String? error, _identity;
  List<CloudBackup>? rows;
  @override
  void initState() {
    super.initState();
    service.addListener(_authChanged);
    archive?.addListener(_archiveChanged);
    unawaited(
      run(() async {
        await service.initialize();
        ready = true;
        _identity = service.email;
        if (service.signedIn) rows = await service.list();
      }),
    );
  }

  void _archiveChanged() {
    if (mounted) setState(() {});
  }

  void _authChanged() {
    if (!mounted) return;
    if (_identity != service.email) {
      _identity = service.email;
      rows = null;
    }
    if (service.connectionError != null) error = service.connectionError;
    setState(() {});
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) error = cloudError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> restore(CloudBackup row) async {
    final repo = ref.read(repositoryProvider);
    final backup = ref.read(backupProvider);
    final rest = ref.read(restProvider);
    final gym = ref.read(gymProvider);
    final music = ref.read(musicProvider);
    final nutrition = ref.read(nutritionServiceProvider);
    if ((await repo.read()).current != null) {
      throw const CloudFailure('أنه الحصة الحالية قبل استعادة نسخة.');
    }
    BackupPreview? preview;
    try {
      preview = await service.download(row);
      if (!mounted) return;
      final mode = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('معاينة النسخة'),
          content: Text(
            '${preview!.count('session')} حصص · ${preview.count('measurement')} قياسات · ${preview.count('photo')} صور\n'
            'يضيف الدمج السجلات المفقودة ويحمي التعديلات المحلية. اختر الأحدث لمقارنة تواريخ الحفظ في السجلات المكتملة. تُحفظ نسخة محلية للحالة الحالية قبل الاستعادة.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('رجوع'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, 'replace'),
              child: const Text('استبدال كامل…'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, 'newest'),
              child: const Text('دمج الأحدث'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, 'merge'),
              child: const Text('دمج مع الحالي'),
            ),
          ],
        ),
      );
      if (mode == null || !mounted) return;
      if (mode == 'replace' &&
          !await confirm(
            context,
            'استبدال بيانات هذا الجهاز؟',
            'ستحل النسخة المختارة محل السجل الحالي، بما فيه التعديلات الأحدث. تُحفظ نسخة محلية قبل الاستبدال.',
            action: 'استبدال واستعادة',
          )) {
        return;
      }
      if (!mounted) return;
      await rest.stop();
      await gym.stop();
      await music.close();
      await backup.restore(
        preview,
        merge: mode != 'replace',
        conflict: mode == 'newest' ? 'newest' : 'current',
      );
      preview = null;
      await rest.scheduleReminders();
      await nutrition.refresh();
      if (mounted) message(context, 'اكتملت استعادة النسخة.');
    } finally {
      if (preview != null && await preview.stage.exists()) {
        await preview.stage.delete(recursive: true);
      }
    }
  }

  @override
  void dispose() {
    service.removeListener(_authChanged);
    archive?.removeListener(_archiveChanged);
    email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PageList(
    title: 'الأرشيف الخاص',
    children: [
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  archive?.error != null
                      ? Icons.cloud_off_outlined
                      : Icons.cloud_done_outlined,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    archive?.error != null
                        ? 'المزامنة متوقفة مؤقتًا'
                        : archive?.busy == true
                        ? 'جارٍ حفظ تغييراتك…'
                        : archive?.lastSync != null &&
                              archive!.pending.values.every((v) => v == 0) &&
                              archive!.missingFiles == 0
                        ? 'تغييراتك محفوظة'
                        : 'الأرشفة التلقائية',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              'التمارين والتغذية والقياسات والصور والإعدادات، مع سجل التعديلات والحذف. يُستأنف الرفع عند عودة الاتصال.',
            ),
            if (archive?.busy == true)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: LinearProgressIndicator(),
              ),
            if (archive?.pending.isNotEmpty == true)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  'بانتظار الحفظ: ${archive!.pending['events']} تغيير · ${archive!.pending['files']} ملف',
                ),
              ),
            if (archive?.lastSync != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'آخر اكتمال: ${DateFormat('d MMM · HH:mm', 'ar').format(DateTime.parse(archive!.lastSync!).toLocal())}',
                ),
              ),
            if (archive?.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(archive!.error!),
              ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: archive == null || archive!.busy
                  ? null
                  : archive!.sync,
              icon: const Icon(Icons.sync_rounded),
              label: const Text('مزامنة الآن'),
            ),
          ],
        ),
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.verified_user_outlined),
        title: const Text(
          privateAccountEmail,
          textDirection: TextDirection.ltr,
        ),
        subtitle: Text(
          service.signedIn
              ? 'الحساب الخاص الوحيد'
              : 'يلزم التحقق للاتصال بالسحابة',
        ),
        trailing: service.signedIn
            ? TextButton(
                onPressed: busy ? null : () => run(service.signOut),
                child: const Text('قفل وخروج'),
              )
            : null,
      ),
      Text(
        Theme.of(context).platform == TargetPlatform.iOS
            ? 'تُحفظ التغييرات محليًا وتُزامَن أثناء استخدام التطبيق وعند العودة إليه. انتظر اكتمال الرفع قبل إعادة التثبيت.'
            : 'تستمر الأرشفة المحلية دون إنترنت. يحاول Android المزامنة في الخلفية حسب توفر الشبكة وقيود البطارية. لا تظهر كلمة محفوظ حتى يؤكد الخادم اكتمال الرفع.',
      ),
      if (archive != null && archive!.missingFiles > 0)
        Text(
          '${archive!.missingFiles} ملف قديم غير موجود على هذا الجهاز. حُفظت إشارة إليه، ويمكن استرجاعه من نسخة قديمة إن وُجدت.',
        ),
      const Section('نسخة للاستعادة'),
      const Text(
        'يمكنك حفظ لقطة كاملة إضافية واستعادتها بالدمج أو الاستبدال. الأرشيف التلقائي يحفظ الصور دائمًا.',
      ),
      FilledButton.icon(
        onPressed: busy || !service.signedIn
            ? null
            : () => run(() async {
                await service.upload(photos: true);
                rows = await service.list();
                if (context.mounted) {
                  message(context, 'حُفظت لقطة كاملة مع الصور.');
                }
              }),
        icon: const Icon(Icons.inventory_2_outlined),
        label: const Text('حفظ لقطة كاملة'),
      ),
      OutlinedButton(
        onPressed: busy || !service.signedIn
            ? null
            : () => run(() async => rows = await service.list()),
        child: const Text('عرض لقطات الاستعادة'),
      ),
      if (busy) const LinearProgressIndicator(),
      if (rows != null && rows!.isEmpty)
        const Empty('لا توجد لقطات إضافية بعد.'),
      if (rows != null)
        ...rows!.map(
          (row) => ListTile(
            leading: const Icon(Icons.restore_rounded),
            title: Text(
              DateFormat(
                'd MMMM y · HH:mm',
                'ar',
              ).format(row.createdAt.toLocal()),
            ),
            subtitle: Text(
              '${(row.bytes / (1024 * 1024)).toStringAsFixed(1)} م.ب · ${row.photos ? 'مع الصور' : 'دون صور'}',
            ),
            onTap: busy ? null : () => run(() => restore(row)),
          ),
        ),
      if (error != null)
        Text(
          error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
    ],
  );
}
