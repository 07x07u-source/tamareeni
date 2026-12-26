import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/model.dart';
import '../data/seed.dart';
import '../features/video/video_catalog.dart';
import '../features/video/machine_media.dart';
import '../features/video/video_session.dart';
import 'common.dart';
import 'posters.dart';
import 'calf_guide.dart';

class ExercisePlayer extends StatefulWidget {
  final Json exercise;
  final VideoSessionFactory? sessionFactory;
  const ExercisePlayer({
    super.key,
    required this.exercise,
    this.sessionFactory,
  });
  @override
  State<ExercisePlayer> createState() => ExercisePlayerState();
}

class ExercisePlayerState extends State<ExercisePlayer>
    with WidgetsBindingObserver {
  ExerciseVideoSession? session;
  String? failure;
  bool _initializing = false;
  ExerciseVideo? get video => videoFor(widget.exercise);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(covariant ExercisePlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.exercise['id'] != widget.exercise['id']) _close();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(session?.pause());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled &&
        !(session?.isFullscreen ?? false)) {
      unawaited(session?.pause());
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _close() {
    final old = session;
    session = null;
    old?.removeListener(_changed);
    old?.dispose();
    _initializing = false;
    failure = null;
  }

  Future<void> startVideo() async {
    if (video == null ||
        (_initializing && session?.phase != ClipPhase.failed)) {
      return;
    }
    _close();
    _initializing = true;
    ExerciseVideoSession? next;
    try {
      next = (widget.sessionFactory ?? YoutubeVideoSession.new)();
      session = next;
      next.addListener(_changed);
      setState(() {});
      await next.initialize(video!);
    } catch (_) {
      if (mounted && session == next) {
        setState(
          () => failure =
              'تعذّر تحميل الفيديو. تحقّق من الاتصال أو افتحه في YouTube.',
        );
      }
    } finally {
      if (mounted && session == next) setState(() => _initializing = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final clip = video;
    final colors = Theme.of(context).colorScheme;
    if (clip == null) {
      if (widget.exercise['id'] == 'supported_db_calf') {
        return const SupportedCalfGuide();
      }
      if (machinePhotoIds.contains(widget.exercise['id'])) {
        return LocalMovementPhotos(widget.exercise);
      }
      return Panel(
        child: Text(
          widget.exercise['steps'] as String? ??
              'أضف وصف طريقة الأداء لهذا التمرين.',
        ),
      );
    }
    final failed = failure != null || session?.phase == ClipPhase.failed;
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: ColoredBox(
        color: colors.surfaceContainer,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (c, box) {
                // YouTube requires a viewport of at least 200 × 200 pixels.
                final height = math.max(210.0, box.maxWidth * 9 / 16);
                return SizedBox(
                  height: height,
                  child: session == null
                      ? Stack(
                          fit: StackFit.expand,
                          children: [
                            ExcludeSemantics(
                              child: clip.videoDuration == null
                                  ? ExercisePoster(
                                      widget.exercise['id'] as String,
                                    )
                                  : Image.network(
                                      clip.videoThumbnail,
                                      fit: BoxFit.cover,
                                      cacheWidth: 480,
                                      errorBuilder: (c, e, s) => ExercisePoster(
                                        widget.exercise['id'] as String,
                                      ),
                                    ),
                            ),
                            Center(
                              child: FilledButton.icon(
                                key: const ValueKey('load-exercise-video'),
                                onPressed: startVideo,
                                icon: const Icon(Icons.play_arrow_rounded),
                                label: const Text('تشغيل الفيديو'),
                              ),
                            ),
                          ],
                        )
                      : ColoredBox(
                          color: Colors.black,
                          child: KeyedSubtree(
                            key: ObjectKey(session),
                            child: session!.view(c),
                          ),
                        ),
                );
              },
            ),
            if (session?.phase == ClipPhase.loading ||
                session?.phase == ClipPhase.buffering)
              const LinearProgressIndicator(minHeight: 2),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    clip.author,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 5),
                  if (clip.videoDuration != null)
                    Text(
                      '${clip.title} · ${clip.videoDuration} ث',
                      textDirection: TextDirection.ltr,
                    ),
                  if (session == null)
                    Text(
                      'فيديو عبر الإنترنت · يبدأ عند ضغطك فقط',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  if (failed) ...[
                    const SizedBox(height: 8),
                    Text(
                      failure ?? 'تعذّر تشغيل هذا الفيديو هنا. جرّب إعادة المحاولة أو افتحه في YouTube.',
                      style: TextStyle(color: colors.error, fontSize: 13),
                    ),
                    TextButton.icon(
                      key: const ValueKey('retry-exercise-video'),
                      onPressed: startVideo,
                      icon: const Icon(Icons.refresh),
                      label: const Text('إعادة المحاولة'),
                    ),
                  ],
                  if (clip.note != null) ...[
                    const SizedBox(height: 8),
                    Text(clip.note!, style: const TextStyle(fontSize: 12)),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final group
                          in widget.exercise['primary'] as List? ?? [])
                        Chip(
                          label: Text(
                            muscles[group] ?? '$group',
                            style: const TextStyle(fontSize: 11),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                  TextButton.icon(
                    onPressed: () => guard(context, () async {
                      await session?.pause();
                      if (!await launchUrl(
                        clip.watchUrl,
                        mode: LaunchMode.externalApplication,
                      )) {
                        throw const FormatException(
                          'لا يوجد تطبيق متاح لفتح الرابط.',
                        );
                      }
                    }),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('فتح في YouTube'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class LocalMovementPhotos extends StatelessWidget {
  final Json exercise;
  const LocalMovementPhotos(this.exercise, {super.key});
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'صور الأداء · محفوظة دون إنترنت',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        for (final frame in [0, 1])
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              children: [
                AspectRatio(
                  aspectRatio: 4 / 3,
                  child: ColoredBox(
                    color: const Color(0xFFF2F3F0),
                    child: Image.asset(
                      'assets/posters/${exercise['id']}_$frame.jpg',
                      fit: BoxFit.contain,
                      cacheWidth: 800,
                      semanticLabel:
                          '${exercise['name']} — ${frame == 0 ? 'البداية' : 'الأداء'}',
                      errorBuilder: (_, e, s) => const Center(
                        child: Text('تعذر فتح الصورة؛ اتبع الشرح النصي أدناه.'),
                      ),
                    ),
                  ),
                ),
                Text(
                  frame == 0 ? 'وضع البداية' : 'اتجاه الحركة ثم العودة بتحكم',
                ),
              ],
            ),
          ),
        const Text(
          'مثال توضيحي عام؛ قد يختلف جهاز النادي. هذه صور وليست فيديو. الشرح العربي أسفلها متاح دائمًا.',
        ),
        TextButton(
          onPressed: () => launchUrl(
            Uri.parse('https://github.com/yuhonas/free-exercise-db'),
            mode: LaunchMode.externalApplication,
          ),
          child: const Text('مصدر الصور وترخيص الملكية العامة'),
        ),
      ],
    ),
  );
}
