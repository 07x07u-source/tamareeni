import 'package:flutter/material.dart';

import '../core/model.dart';
import 'common.dart';
import 'exercise_video.dart';
import 'posters.dart';

export 'exercise_video.dart';
export 'posters.dart';

Duration motionTime(BuildContext context, [int milliseconds = 240]) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: milliseconds);
String dayArtwork(Json day) {
  final id = day['id'] as String? ?? '';
  if (id.startsWith('ppl_legs')) return 'legs';
  if (id.startsWith('ppl_pull')) return 'back';
  if (id.startsWith('ppl_push')) return 'chest';
  if (const ['legs', 'chest', 'back', 'shoulders'].contains(id)) return id;
  final ids = maps(day['exercises']).map((e) => e['id']);
  if (ids.contains('leg_press')) return 'legs';
  if (ids.contains('lat_pulldown')) return 'back';
  if (ids.contains('shoulder_press')) return 'shoulders';
  return 'chest';
}

Color dayAccent(Json day) => switch (dayArtwork(day)) {
  'legs' => const Color(0xff32ba81),
  'back' => const Color(0xff4e9cf7),
  _ => const Color(0xffff776e),
};
String bannerTitle(Json day) => switch (day['name']) {
  'أرجل فقط' => 'يوم الأرجل',
  'صدر وترايسبس وبطن' => 'صدر وترايسبس',
  'ظهر وبايسبس وساعدان' => 'ظهر وبايسبس',
  'أكتاف وبطن وجوانب' => 'أكتاف وبطن',
  _ => day['name'] as String,
};
String dayPoster(Json day) => switch (day['id']) {
  'ppl_push_b' => 'flat_db',
  'ppl_pull_b' => 'db_shrug',
  'ppl_legs_b' => 'leg_curl',
  _ => switch (dayArtwork(day)) {
    'legs' => 'leg_press',
    'back' => 'lat_pulldown',
    'shoulders' => 'lateral_raise',
    _ => 'chest_press',
  },
};

class DayBanner extends StatelessWidget {
  final Json day;
  final String? eyebrow, subtitle;
  final VoidCallback? onTap;
  final Widget? action;
  final bool compact;
  const DayBanner({
    super.key,
    required this.day,
    this.eyebrow,
    this.subtitle,
    this.onTap,
    this.action,
    this.compact = false,
  });
  @override
  Widget build(BuildContext context) {
    final large = MediaQuery.textScalerOf(context).scale(14) > 19;
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Material(
        color: const Color(0xFF202A26),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        eyebrow ?? weekdays[day['weekday'] as int],
                        style: const TextStyle(
                          color: lime,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        bannerTitle(day),
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: compact ? 21 : 25,
                          fontWeight: FontWeight.w800,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        subtitle ?? '${maps(day['exercises']).length} تمارين',
                        style: const TextStyle(
                          color: Color(0xFFC6D1C9),
                          fontSize: 12,
                        ),
                      ),
                      if (action != null) ...[
                        const SizedBox(height: 16),
                        action!,
                      ] else if (onTap != null) ...[
                        const SizedBox(height: 8),
                        const Icon(Icons.arrow_back_rounded, color: lime),
                      ],
                    ],
                  ),
                ),
                if (!large) ...[
                  const SizedBox(width: 14),
                  Expanded(
                    flex: 2,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: AspectRatio(
                        aspectRatio: compact ? .78 : .64,
                        child: ExcludeSemantics(
                          child: ExercisePoster(
                            dayPoster(day),
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ExerciseThumb extends StatelessWidget {
  final String id;
  final double size;
  const ExerciseThumb(this.id, {super.key, this.size = 76});
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(14),
    child: SizedBox.square(
      dimension: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(child: ExercisePoster(id)),
          const Positioned(
            bottom: 3,
            left: 3,
            child: Icon(
              Icons.play_circle_fill,
              color: Color(0xFF364A3E),
              size: 20,
            ),
          ),
        ],
      ),
    ),
  );
}

class TrainingDayGrid extends StatelessWidget {
  final List<Json> days;
  final ValueChanged<Json> onSelected;
  const TrainingDayGrid({
    super.key,
    required this.days,
    required this.onSelected,
  });
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (c, box) {
      final wide =
          box.maxWidth >= 310 && MediaQuery.textScalerOf(c).scale(14) < 19;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final day in days)
            SizedBox(
              width: wide ? (box.maxWidth - 12) / 2 : box.maxWidth,
              child: _TrainingDayTile(day: day, onTap: () => onSelected(day)),
            ),
        ],
      );
    },
  );
}

class _TrainingDayTile extends StatelessWidget {
  final Json day;
  final VoidCallback onTap;
  const _TrainingDayTile({required this.day, required this.onTap});
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(22),
    child: Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 120,
              child: ExcludeSemantics(
                child: ExercisePoster(dayPoster(day), fit: BoxFit.cover),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    weekdays[day['weekday'] as int],
                    style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    bannerTitle(day),
                    style: TextStyle(
                      color: Color.lerp(
                        dayAccent(day),
                        Theme.of(context).colorScheme.onSurface,
                        Theme.of(context).brightness == Brightness.light
                            ? 0.48
                            : 0.2,
                      ),
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${maps(day['exercises']).length} تمارين',
                    style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class DetailFold extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Widget> children;
  const DetailFold({
    super.key,
    required this.title,
    required this.children,
    this.icon = Icons.info_outline,
  });
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(18),
    child: Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        leading: Icon(icon, size: 21),
        title: Text(
          title,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        children: children,
      ),
    ),
  );
}

Future<void> showExerciseDemo(
  BuildContext context,
  Json exercise,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (c) => SafeArea(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .86),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              exercise['name'] as String,
              style: Theme.of(c).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            ExercisePlayer(exercise: exercise),
            const SizedBox(height: 12),
            for (final k in ['setup', 'steps', 'errors', 'breathing', 'safety'])
              if (exercise[k] != null)
                Text('${k == 'errors' ? 'تجنّب · ' : ''}${exercise[k]}'),
          ],
        ),
      ),
    ),
  ),
);
