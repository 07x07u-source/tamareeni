import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../app/providers.dart';
import '../core/model.dart';
import '../data/repository.dart';
import '../features/progress/progress_model.dart';
import 'common.dart';
import 'home.dart';

String photoWeekRange(String start) {
  final end = DateTime.parse(start).add(const Duration(days: 6));
  return '${displayDate(start)} — ${displayDate(dateKey(end))}';
}

class ProgressPhoto extends ConsumerWidget {
  final Json photo;
  final BoxFit fit;
  final bool full;
  const ProgressPhoto({
    super.key,
    required this.photo,
    this.fit = BoxFit.contain,
    this.full = false,
  });
  @override
  Widget build(BuildContext context, WidgetRef ref) => Image.file(
    File(p.join(ref.watch(rootProvider).path, photo['file'] as String)),
    fit: fit,
    width: double.infinity,
    height: double.infinity,
    cacheWidth: full ? 1600 : 480,
    gaplessPlayback: true,
    semanticLabel:
        '${photoPose(photo)}، ${displayDate(photo['date'] as String)}',
    errorBuilder: (c, e, stack) => const Center(
      child: Padding(
        padding: EdgeInsets.all(12),
        child: Text('تعذر فتح الصورة', textAlign: TextAlign.center),
      ),
    ),
  );
}

class PhotoJournalScreen extends ConsumerWidget {
  const PhotoJournalScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => dataView(
    ref,
    (data) => PageList(
      title: 'صور التطور',
      children: [WeeklyPhotoJournal(data: data)],
    ),
  );
}

class WeeklyPhotoJournal extends ConsumerStatefulWidget {
  final AppData data;
  const WeeklyPhotoJournal({super.key, required this.data});
  @override
  ConsumerState<WeeklyPhotoJournal> createState() => _WeeklyPhotoJournalState();
}

class _WeeklyPhotoJournalState extends ConsumerState<WeeklyPhotoJournal> {
  bool adding = false;
  int visibleWeeks = 8;
  Future<void> addPhoto() async {
    if (adding) return;
    setState(() => adding = true);
    File? imported;
    try {
      final path = await ref.read(bridgeProvider).pick(image: true);
      if (path == null) return;
      imported = File(path);
      if (!mounted) return;
      final draft = await showPhotoDraft(context, widget.data, file: imported);
      if (draft == null || !mounted) return;
      await ref
          .read(backupProvider)
          .addPhoto(imported, draft.date, draft.note, pose: draft.pose);
      if (mounted) message(context, 'حُفظت صورتك في أسبوعها');
    } finally {
      // Android's picker gives us an app-owned cache copy, never the gallery file.
      if (imported != null && await imported.exists()) await imported.delete();
      if (mounted) setState(() => adding = false);
    }
  }

  void openPhoto(Json photo) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (c) => ProgressPhotoScreen(id: photo['id'] as String),
    ),
  );

  @override
  Widget build(BuildContext context) {
    ref.watch(calendarPulseProvider);
    final data = widget.data;
    final colors = Theme.of(context).colorScheme;
    final photos = sortedProgressPhotos(data.of('photo'));
    final weeks = progressPhotoWeeks(photos, data.now());
    final current = dateKey(weekStart(data.now()));
    final thisWeek = weeks.firstWhere((w) => w.start == current);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'تطورك بالصور',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                'نفس الزاوية والإضاءة، لمقارنة أوضح.',
                style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 18),
              AsyncButton(
                key: const ValueKey('add-weekly-photo'),
                label: adding
                    ? 'جارٍ حفظ الصورة…'
                    : thisWeek.photos.isEmpty
                    ? 'أضف صورة هذا الأسبوع'
                    : 'إضافة صورة',
                icon: Icons.add_photo_alternate_outlined,
                onPressed: () => guard(context, addPhoto),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 14,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'صورك محفوظة على جهازك',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (photos.length >= 2) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const ValueKey('compare-progress-photos'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (c) => const PhotoComparisonScreen(),
              ),
            ),
            icon: const Icon(Icons.compare_rounded),
            label: const Text('مقارنة صورتين'),
          ),
        ],
        const SizedBox(height: 24),
        for (final week in weeks.take(visibleWeeks)) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  week.start == current
                      ? 'هذا الأسبوع'
                      : 'أسبوع ${displayDate(week.start)}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (week.photos.isNotEmpty)
                Text(
                  week.photos.length == 1
                      ? 'صورة واحدة'
                      : week.photos.length == 2
                      ? 'صورتان'
                      : shown(
                          '${week.photos.length} ${week.photos.length <= 10 ? 'صور' : 'صورة'}',
                        ),
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            photoWeekRange(week.start),
            style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          if (week.photos.isEmpty)
            Panel(
              child: Column(
                children: [
                  const SizedBox(height: 12),
                  Icon(
                    Icons.photo_camera_back_outlined,
                    size: 42,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'مساحة لصورتك القادمة',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'أضف صورة واختر تاريخها؛ تُرتّب تلقائيًا حسب الأسبوع.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            )
          else
            LayoutBuilder(
              builder: (c, box) {
                final columns = box.maxWidth > 500 ? 3 : 2;
                final width = (box.maxWidth - (columns - 1) * 12) / columns;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final photo in week.photos.reversed)
                      SizedBox(
                        width: width,
                        child: Semantics(
                          button: true,
                          label:
                              'عرض ${photoPose(photo)}، ${displayDate(photo['date'] as String)}',
                          child: Material(
                            color: colors.surfaceContainer,
                            borderRadius: BorderRadius.circular(22),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              key: ValueKey('photo-${photo['id']}'),
                              onTap: () => openPhoto(photo),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  AspectRatio(
                                    aspectRatio: 3 / 4,
                                    child: ProgressPhoto(photo: photo),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          photoPose(photo),
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          displayDate(photo['date'] as String),
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: colors.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          const SizedBox(height: 28),
        ],
        if (weeks.length > visibleWeeks)
          TextButton.icon(
            onPressed: () => setState(() => visibleWeeks += 8),
            icon: const Icon(Icons.expand_more_rounded),
            label: const Text('عرض أسابيع أقدم'),
          ),
      ],
    );
  }
}

class PhotoDraft {
  final String date, note, pose;
  const PhotoDraft(this.date, this.note, this.pose);
}

Future<PhotoDraft?> showPhotoDraft(
  BuildContext context,
  AppData data, {
  required File file,
  Json? existing,
}) => showModalBottomSheet<PhotoDraft>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (c) => PhotoDraftSheet(data: data, file: file, existing: existing),
);

class PhotoDraftSheet extends StatefulWidget {
  final AppData data;
  final File file;
  final Json? existing;
  const PhotoDraftSheet({
    super.key,
    required this.data,
    required this.file,
    this.existing,
  });
  @override
  State<PhotoDraftSheet> createState() => _PhotoDraftSheetState();
}

class _PhotoDraftSheetState extends State<PhotoDraftSheet> {
  late String date =
      widget.existing?['date'] as String? ?? dateKey(widget.data.now());
  late String pose =
      widget.existing?['pose'] as String? ??
      (widget.existing == null ? 'front' : 'other');
  late final note = TextEditingController(
    text: widget.existing?['note'] as String? ?? '',
  );
  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .82,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.existing == null ? 'صورة جديدة' : 'تفاصيل الصورة',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: SizedBox(
                  height: 150,
                  child: Image.file(
                    widget.file,
                    cacheWidth: 600,
                    fit: BoxFit.contain,
                    errorBuilder: (c, e, s) =>
                        const Center(child: Text('تعذر قراءة الصورة')),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const ValueKey('photo-date'),
                icon: const Icon(Icons.calendar_today_outlined, size: 18),
                label: Text(displayDate(date)),
                onPressed: () async {
                  final now = widget.data.now();
                  final selected = DateTime.parse(date);
                  final chosen = await showDatePicker(
                    context: context,
                    initialDate: selected.isAfter(now) ? now : selected,
                    firstDate: DateTime(
                      selected.year < 2020 ? selected.year : 2020,
                    ),
                    lastDate: now,
                  );
                  if (chosen != null && mounted) {
                    setState(() => date = dateKey(chosen));
                  }
                },
              ),
              const SizedBox(height: 12),
              const Text(
                'الزاوية',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              Wrap(
                spacing: 8,
                children: photoPoseNames.entries
                    .map(
                      (e) => ChoiceChip(
                        label: Text(e.value),
                        selected: pose == e.key,
                        onSelected: (_) => setState(() => pose = e.key),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('photo-note'),
                controller: note,
                maxLines: 2,
                maxLength: 240,
                decoration: const InputDecoration(labelText: 'ملاحظة اختيارية'),
              ),
              const SizedBox(height: 12),
              AsyncButton(
                key: const ValueKey('save-photo-draft'),
                label: 'حفظ الصورة',
                icon: Icons.check_rounded,
                onPressed: () async => Navigator.pop(
                  context,
                  PhotoDraft(date, note.text.trim(), pose),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class ProgressPhotoScreen extends ConsumerWidget {
  final String id;
  const ProgressPhotoScreen({super.key, required this.id});
  @override
  Widget build(BuildContext context, WidgetRef ref) => dataView(ref, (data) {
    final photo = data.find(id);
    if (photo == null) {
      return const PageList(
        title: 'الصورة',
        children: [Empty('حُذفت الصورة من السجل.')],
      );
    }
    return PageList(
      title: 'صورة التطور',
      children: [
        Text(
          '${displayDate(photo['date'] as String)} · ${photoPose(photo)}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: AspectRatio(
            aspectRatio: 3 / 4,
            child: InteractiveViewer(
              minScale: 1,
              maxScale: 4,
              child: ProgressPhoto(photo: photo, full: true),
            ),
          ),
        ),
        if ((photo['note'] as String).isNotEmpty) Text(photo['note'] as String),
        const Text('كبّر الصورة بإصبعين', style: TextStyle(fontSize: 12)),
        OutlinedButton.icon(
          icon: const Icon(Icons.edit_outlined),
          label: const Text('تعديل التاريخ والتفاصيل'),
          onPressed: () => guard(context, () async {
            final draft = await showPhotoDraft(
              context,
              data,
              file: File(
                p.join(ref.read(rootProvider).path, photo['file'] as String),
              ),
              existing: photo,
            );
            if (draft != null) {
              await ref.read(repositoryProvider).change(id, (p) {
                p['date'] = draft.date;
                p['note'] = draft.note;
                p['pose'] = draft.pose;
              });
            }
          }),
        ),
        TextButton.icon(
          icon: const Icon(Icons.delete_outline),
          label: const Text('حذف الصورة'),
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: () => guard(context, () async {
            if (!await confirm(
              context,
              'حذف الصورة؟',
              'تُحذف من التطبيق. النسخ التي صدّرتها سابقًا تبقى في مكانها.',
              action: 'حذف',
            )) {
              return;
            }
            await ref.read(backupProvider).removePhoto(photo);
            if (context.mounted) Navigator.pop(context);
          }),
        ),
      ],
    );
  });
}

class PhotoComparisonScreen extends ConsumerStatefulWidget {
  const PhotoComparisonScreen({super.key});
  @override
  ConsumerState<PhotoComparisonScreen> createState() => _PhotoComparisonState();
}

class _PhotoComparisonState extends ConsumerState<PhotoComparisonScreen> {
  String? first, second;
  bool reveal = false;
  double split = .5;
  Future<void> choose(List<Json> photos, bool before, String excluded) async {
    final id = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              before ? 'الصورة الأولى' : 'الصورة الثانية',
              style: Theme.of(c).textTheme.titleLarge,
            ),
            for (final photo in photos.reversed.where(
              (p) => p['id'] != excluded,
            ))
              ListTile(
                leading: SizedBox(
                  width: 44,
                  height: 56,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: ProgressPhoto(photo: photo),
                  ),
                ),
                title: Text(displayDate(photo['date'] as String)),
                subtitle: Text(photoPose(photo)),
                onTap: () => Navigator.pop(c, photo['id']),
              ),
          ],
        ),
      ),
    );
    if (id != null && mounted) {
      setState(() {
        if (before) {
          first = id;
        } else {
          second = id;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) => dataView(ref, (data) {
    final photos = sortedProgressPhotos(data.of('photo'));
    if (photos.length < 2) {
      return const PageList(
        title: 'مقارنة الصور',
        children: [Empty('أضف صورتين لبدء المقارنة.')],
      );
    }
    final a = photos.where((p) => p['id'] == first).firstOrNull ?? photos.first;
    final b =
        photos
            .where((p) => p['id'] == second && p['id'] != a['id'])
            .firstOrNull ??
        photos.lastWhere((p) => p['id'] != a['id']);
    return PageList(
      title: 'مقارنة الصور',
      children: [
        CupertinoSlidingSegmentedControl<bool>(
          groupValue: reveal,
          children: const {
            false: Padding(
              padding: EdgeInsets.symmetric(vertical: 10, horizontal: 6),
              child: Text('جنبًا إلى جنب', style: TextStyle(fontSize: 13)),
            ),
            true: Padding(
              padding: EdgeInsets.symmetric(vertical: 10, horizontal: 6),
              child: Text('سحب للمقارنة', style: TextStyle(fontSize: 13)),
            ),
          },
          onValueChanged: (value) => setState(() => reveal = value ?? false),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final entry in [(a, true), (b, false)])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.$2 ? 'الأولى' : 'الثانية',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        '${displayDate(entry.$1['date'] as String)} · ${photoPose(entry.$1)}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      TextButton(
                        onPressed: () => choose(
                          photos,
                          entry.$2,
                          (entry.$2 ? b : a)['id'] as String,
                        ),
                        child: const Text('تغيير الصورة'),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainer,
            child: AspectRatio(
              aspectRatio: reveal ? 3 / 4 : 3 / 2,
              child: reveal
                  ? LayoutBuilder(
                      builder: (c, box) => GestureDetector(
                        key: const ValueKey('photo-comparison-canvas'),
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragUpdate: (details) => setState(
                          () =>
                              split = (split - details.delta.dx / box.maxWidth)
                                  .clamp(0, 1),
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ProgressPhoto(photo: b, full: true),
                            ClipRect(
                              clipper: _PhotoRevealClipper(split),
                              child: ProgressPhoto(photo: a, full: true),
                            ),
                            Positioned(
                              right: box.maxWidth * split - 1,
                              top: 0,
                              bottom: 0,
                              child: const SizedBox(
                                width: 2,
                                child: ColoredBox(color: Colors.white),
                              ),
                            ),
                            Positioned(
                              right: box.maxWidth * split - 19,
                              top: box.maxHeight / 2 - 24,
                              child: IgnorePointer(
                                child: Container(
                                  width: 38,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    color: const Color(0xCCF3F4F7),
                                    borderRadius: BorderRadius.circular(24),
                                    border: Border.all(color: Colors.white),
                                  ),
                                  child: const Icon(
                                    Icons.compare_arrows_rounded,
                                    color: Color(0xFF20232A),
                                    size: 23,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : Row(
                      children: [
                        Expanded(child: ProgressPhoto(photo: a, full: true)),
                        const SizedBox(width: 4),
                        Expanded(child: ProgressPhoto(photo: b, full: true)),
                      ],
                    ),
            ),
          ),
        ),
        if (reveal)
          Slider(
            key: const ValueKey('photo-comparison-slider'),
            value: split,
            semanticFormatterCallback: (value) =>
                '${(value * 100).round()} بالمئة من الصورة الأولى',
            onChanged: (value) => setState(() => split = value),
          ),
        const Text(
          'الصور تُعرض كاملة دون قص. اختر الزاوية نفسها للمقارنة.',
          style: TextStyle(fontSize: 12),
        ),
      ],
    );
  });
}

class _PhotoRevealClipper extends CustomClipper<Rect> {
  final double fraction;
  const _PhotoRevealClipper(this.fraction);
  @override
  Rect getClip(Size size) => Rect.fromLTWH(
    size.width * (1 - fraction),
    0,
    size.width * fraction,
    size.height,
  );
  @override
  bool shouldReclip(_PhotoRevealClipper oldClipper) =>
      oldClipper.fraction != fraction;
}
