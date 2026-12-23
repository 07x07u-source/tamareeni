import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/providers.dart';
import '../core/playback.dart';
import '../data/repository.dart';
import '../features/music/music_model.dart';
import '../features/video/video_session.dart' show ClipPhase;
import 'common.dart';
import 'gym.dart';
import 'home.dart';
import 'visuals.dart' show DetailFold;

Future<void> openMusicService(
  BuildContext context,
  WidgetRef ref,
  Uri url,
) async {
  if (ref.read(gymProvider).enabled) {
    message(
      context,
      'افتح الخدمة قبل وضع النادي، أو استخدم المشغّل الموجود داخل تماريني.',
    );
    return;
  }
  await ref.read(musicProvider).close();
  if (!await launchUrl(url, mode: LaunchMode.externalApplication) &&
      context.mounted) {
    message(
      context,
      'تعذر فتح الخدمة. تأكد من وجود متصفح أو تطبيق يدعم الرابط.',
    );
  }
}

class MusicScreen extends ConsumerStatefulWidget {
  const MusicScreen({super.key});
  @override
  ConsumerState<MusicScreen> createState() => _MusicScreenState();
}

class _MusicScreenState extends ConsumerState<MusicScreen> {
  String filter = 'all', query = '';
  Future<void> add() async {
    final values = await editForm(context, 'أضف موسيقاك', [
      const FormFieldSpec('title', 'اسم الأغنية أو القائمة', required: true),
      const FormFieldSpec('url', 'رابط YouTube أو Spotify', required: true),
    ], save: 'حفظ الرابط');
    if (values == null) return;
    final link = parseMusicLink(values['url'] as String);
    final row = {
      'id': 'music_${ids.v4()}',
      'title': values['title'],
      ...link.toJson(),
    };
    validateMusicRecord(row);
    await ref.read(repositoryProvider).put('music', row);
  }

  @override
  Widget build(BuildContext context) => dataView(ref, (data) {
    final service = ref.watch(musicProvider);
    final rows = data
        .of('music')
        .where(
          (r) =>
              (filter == 'all' || r['provider'] == filter) &&
              (r['title'] as String).toLowerCase().contains(
                query.toLowerCase(),
              ),
        )
        .toList();
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) => PageList(
        title: 'موسيقاك',
        actions: [
          IconButton(
            tooltip: 'إضافة أغنية أو قائمة',
            onPressed: () => guard(context, add),
            icon: const Icon(Icons.add_rounded),
          ),
        ],
        children: [
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.headphones_rounded, size: 32),
                const SizedBox(height: 12),
                Text(
                  'إيقاعك أثناء التدريب',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                const Text(
                  'احفظ روابطك وشغّلها في المشغّل الرسمي؛ يبقى أثناء تنقلك بين شاشات تماريني.',
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => guard(
                        context,
                        () => openMusicService(
                          context,
                          ref,
                          Uri.parse('https://music.youtube.com/'),
                        ),
                      ),
                      icon: const Icon(Icons.play_circle_outline),
                      label: const Text('YouTube'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => guard(
                        context,
                        () => openMusicService(
                          context,
                          ref,
                          Uri.parse('https://open.spotify.com/'),
                        ),
                      ),
                      icon: const Icon(Icons.headphones_outlined),
                      label: const Text('Spotify'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          TextField(
            decoration: const InputDecoration(
              hintText: 'ابحث في روابطك',
              prefixIcon: Icon(Icons.search_rounded),
            ),
            onChanged: (v) => setState(() => query = v),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final item in {
                'all': 'الكل',
                'youtube': 'YouTube',
                'spotify': 'Spotify',
              }.entries)
                ChoiceChip(
                  label: Text(item.value),
                  selected: filter == item.key,
                  onSelected: (_) => setState(() => filter = item.key),
                ),
            ],
          ),
          if (rows.isEmpty)
            Empty(
              data.of('music').isEmpty
                  ? 'ابدأ برابط أغنية أو قائمة من YouTube أو Spotify.'
                  : 'لا توجد روابط تطابق بحثك.',
              TextButton.icon(
                onPressed: () => guard(context, add),
                icon: const Icon(Icons.add),
                label: const Text('أضف رابطًا'),
              ),
            ),
          for (final row in rows)
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        row['provider'] == 'spotify'
                            ? Icons.headphones_rounded
                            : Icons.play_circle_fill_rounded,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          row['title'] as String,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'خيارات الرابط',
                        onSelected: (choice) => guard(context, () async {
                          if (choice == 'open') {
                            await openMusicService(
                              context,
                              ref,
                              Uri.parse(row['url'] as String),
                            );
                          }
                          if (choice == 'edit') {
                            if (!context.mounted) return;
                            final v = await editForm(context, 'اسم الرابط', [
                              FormFieldSpec(
                                'title',
                                'الاسم',
                                initial: row['title'] as String,
                                required: true,
                              ),
                            ]);
                            if (v != null) {
                              final updated = {...row, 'title': v['title']};
                              validateMusicRecord(updated);
                              await ref
                                  .read(repositoryProvider)
                                  .put('music', updated);
                            }
                          }
                          if (choice == 'delete' &&
                              context.mounted &&
                              await confirm(
                                context,
                                'حذف الرابط',
                                'يُحذف من تماريني فقط؛ لا يتغير حسابك في الخدمة.',
                                action: 'حذف',
                              )) {
                            if (service.current?['id'] == row['id']) {
                              await service.close();
                            }
                            await ref
                                .read(repositoryProvider)
                                .remove(row['id'] as String);
                          }
                        }),
                        itemBuilder: (c) => const [
                          PopupMenuItem(
                            value: 'open',
                            child: Text('افتح في الخدمة'),
                          ),
                          PopupMenuItem(
                            value: 'edit',
                            child: Text('تعديل الاسم'),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text('حذف الرابط'),
                          ),
                        ],
                      ),
                    ],
                  ),
                  Text(
                    '${row['provider'] == 'spotify' ? 'Spotify' : 'YouTube'} · ${row['mediaType'] == 'playlist' ? 'قائمة تشغيل' : 'رابط محفوظ'}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  AsyncButton(
                    label: service.current?['id'] == row['id']
                        ? 'أعد تحميل المشغّل'
                        : 'تشغيل داخل تماريني',
                    icon: Icons.play_arrow_rounded,
                    onPressed: () => service.start(row),
                  ),
                  if (row['provider'] == 'spotify')
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'قد يقتصر التضمين على المعاينة حسب حسابك والجهاز.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  TextButton.icon(
                    onPressed: () => guard(
                      context,
                      () => openMusicService(
                        context,
                        ref,
                        Uri.parse(row['url'] as String),
                      ),
                    ),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: Text(
                      row['provider'] == 'spotify'
                          ? 'افتحه في Spotify'
                          : 'افتحه في YouTube',
                    ),
                  ),
                ],
              ),
            ),
          const DetailFold(
            title: 'طريقة التشغيل والحسابات',
            children: [
              Text(
                'YouTube: يبقى الفيديو ظاهرًا أثناء التنقل، ويتوقف عند إخفائه أو مغادرة التطبيق. لا يُشغّل صوت فيديو مخفيًا.\n\nSpotify: التضمين الرسمي قد يتيح معاينة قصيرة فقط وفق حسابك ودعم الوسائط المحمية. للتشغيل الكامل افتح تطبيق Spotify بحسابك، ثم عد إلى تماريني؛ تشغيل الخلفية هناك تديره الخدمة.\n\nاربط حساباتك قبل تفعيل وضع النادي. لا نحفظ كلمات مرورك أو نحمّل الأغاني، والنسخة الاحتياطية تحفظ الروابط وأسماءها فقط.',
              ),
            ],
          ),
        ],
      ),
    );
  });
}

class MusicDock extends ConsumerStatefulWidget {
  final bool bottomSafe;
  final VoidCallback onLibrary;
  const MusicDock({super.key, required this.onLibrary, this.bottomSafe = true});
  @override
  ConsumerState<MusicDock> createState() => _MusicDockState();
}

class _MusicDockState extends ConsumerState<MusicDock> {
  bool _videoVisible = true;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final media = MediaQuery.of(context);
    final visible =
        media.size.height >= 520 &&
        media.size.width - media.viewPadding.horizontal >= 200 &&
        media.viewInsets.bottom == 0;
    if (_videoVisible &&
        !visible &&
        ref.read(musicProvider).current?['provider'] == 'youtube') {
      final service = ref.read(musicProvider);
      final player = service.player;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_videoVisible && identical(service.player, player)) {
          unawaited(service.pause());
        }
      });
    }
    _videoVisible = visible;
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(musicProvider);
    return ListenableBuilder(
      listenable: Listenable.merge([service, fullscreenPlaybackOwner]),
      builder: (context, _) {
        final row = service.current, player = service.player;
        if (row == null) return const SizedBox.shrink();
        final youtube = row['provider'] == 'youtube';
        final hidden =
            MediaQuery.viewInsetsOf(context).bottom > 0 ||
            (youtube && !_videoVisible);
        final child = player == null
            ? const SizedBox.shrink()
            : SizedBox(
                height: youtube ? 200 : 80,
                width: double.infinity,
                child: player.view(context),
              );
        return Offstage(
          offstage: fullscreenPlaybackOwner.value != null,
          child: Material(
            color: Theme.of(context).colorScheme.surfaceContainer,
            child: SafeArea(
              top: false,
              bottom: widget.bottomSafe,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'مكتبتي الموسيقية',
                        onPressed: widget.onLibrary,
                        icon: const Icon(Icons.queue_music_rounded),
                      ),
                      Expanded(
                        child: Text(
                          hidden && youtube
                              ? 'الفيديو متوقف حتى يظهر المشغّل'
                              : row['title'] as String,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      IconButton(
                        tooltip: 'إيقاف الموسيقى مؤقتًا',
                        onPressed: () => guard(context, service.pause),
                        icon: const Icon(Icons.pause_rounded),
                      ),
                      IconButton(
                        tooltip: 'إغلاق مشغّل الموسيقى',
                        onPressed: () => guard(context, service.close),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  if (service.error != null ||
                      player?.phase == ClipPhase.failed)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        service.error ??
                            player?.failure ??
                            'تعذر التشغيل؛ افتح مكتبتك للمحاولة مجددًا.',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  Offstage(offstage: hidden, child: child),
                  if (youtube && hidden)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text(
                        'أغلق لوحة المفاتيح أو اعرض الهاتف طوليًا لمتابعة الفيديو.',
                        style: TextStyle(fontSize: 11),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class TrainingSurface extends ConsumerWidget {
  final Widget? navigation;
  final Widget child;
  final VoidCallback onMusic, onSession;
  const TrainingSurface({
    super.key,
    required this.child,
    required this.onMusic,
    required this.onSession,
    this.navigation,
  });
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gym = ref.watch(gymProvider), music = ref.watch(musicProvider);
    return ListenableBuilder(
      listenable: Listenable.merge([gym, music, fullscreenPlaybackOwner]),
      child: child,
      builder: (context, child) {
        final fullscreen = fullscreenPlaybackOwner.value != null;
        final showNavigation =
            navigation != null &&
            !fullscreen &&
            MediaQuery.viewInsetsOf(context).bottom == 0;
        return Column(
          children: [
            Offstage(
              offstage: fullscreen,
              child: GymBanner(onSession: onSession),
            ),
            Expanded(
              // Scaffold measures the live player and capsule, reserves their
              // space for scrolling, and lets content continue behind the glass.
              child: Scaffold(
                backgroundColor: Colors.transparent,
                extendBody: true,
                // Route snackbars belong inside the Navigator. Registering them
                // on the outer scaffold would paint them over modal dialogs.
                body: ScaffoldMessenger(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final media = MediaQuery.of(context);
                      return MediaQuery(
                        data: media.copyWith(
                          size: Size(
                            constraints.maxWidth,
                            constraints.maxHeight,
                          ),
                          padding: media.padding.copyWith(
                            top: gym.enabled && !fullscreen
                                ? 0
                                : media.padding.top,
                          ),
                          viewPadding: media.viewPadding.copyWith(
                            top: gym.enabled && !fullscreen
                                ? 0
                                : media.viewPadding.top,
                          ),
                        ),
                        child: child!,
                      );
                    },
                  ),
                ),
                bottomNavigationBar: fullscreen
                    ? null
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          MusicDock(
                            onLibrary: onMusic,
                            bottomSafe: !showNavigation,
                          ),
                          if (showNavigation) navigation!,
                        ],
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}
