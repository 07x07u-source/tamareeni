import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import '../core/model.dart';
import '../data/repository.dart';
import '../features/progress/progress_model.dart';
import 'common.dart';

class ConsistencyCard extends ConsumerWidget {
  final AppData data;
  final bool compact;
  final VoidCallback? onPhotos;
  const ConsistencyCard({
    super.key,
    required this.data,
    this.compact = false,
    this.onPhotos,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(calendarPulseProvider);
    final colors = Theme.of(context).colorScheme;
    final now = data.now();
    final result = TrainingConsistency.from(data.sessions, now);
    final start = weekStart(now);
    Widget figure(String value, String label, {bool leading = false}) =>
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  shown(value),
                  key: leading ? const ValueKey('current-streak') : null,
                  style: TextStyle(
                    fontSize: leading ? 30 : 23,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                    color: leading && result.current > 0
                        ? colors.primary
                        : colors.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: 5),
              Text(
                label,
                style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
              ),
            ],
          ),
        );
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'استمراريتك',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: 'كيف تُحسب الاستمرارية؟',
                icon: const Icon(Icons.info_outline_rounded, size: 21),
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  showDragHandle: true,
                  isScrollControlled: true,
                  builder: (c) => SafeArea(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'كل يوم تدريب يُحسب',
                            style: Theme.of(c).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'الأيام المتتالية: تواريخ متتابعة فيها حصة مكتملة واحدة على الأقل. تكرار الحصص في اليوم نفسه يُحسب يومًا واحدًا.',
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'يبقى التتابع حتى نهاية اليوم إذا كانت آخر حصة مكتملة أمس. إذا فات يوم كامل دون حصة مكتملة، يبدأ التتابع من جديد.',
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'أيام الراحة والحصص الجزئية لا تضيف أيامًا إلى التتابع. اتبع أيام الراحة في خطتك؛ الرقم ليس هدفًا للتدريب اليومي. إجمالي أيام التدريب وأفضل تتابع يبقيان محفوظين في سجلك.',
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: () => Navigator.pop(c),
                            child: const Text('واضح'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              figure('${result.current}', 'أيام متتالية', leading: true),
              const SizedBox(width: 12),
              figure('${result.longest}', 'أفضل تتابع'),
              const SizedBox(width: 12),
              figure('${result.totalDays}', 'يوم تدريب'),
            ],
          ),
          if (!compact) ...[
            const SizedBox(height: 18),
            Row(
              children: List.generate(7, (i) {
                final date = start.add(Duration(days: i));
                final key = dateKey(date);
                final done = result.completedDates.contains(key);
                final today = key == dateKey(now);
                return Expanded(
                  child: Semantics(
                    label:
                        '${weekdays[date.weekday]} ${date.day}، ${done ? 'تدريب مكتمل' : 'دون تدريب مكتمل'}${today ? '، اليوم' : ''}',
                    child: ExcludeSemantics(
                      child: Column(
                        children: [
                          Text(
                            const [
                              '',
                              'ن',
                              'ث',
                              'ر',
                              'خ',
                              'ج',
                              'س',
                              'ح',
                            ][date.weekday],
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            width: 30,
                            height: 30,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: done ? colors.primary : colors.surface,
                              border: today
                                  ? Border.all(
                                      color: colors.primary,
                                      width: 1.5,
                                    )
                                  : null,
                            ),
                            child: done
                                ? Icon(
                                    Icons.check_rounded,
                                    size: 19,
                                    color: colors.onPrimary,
                                  )
                                : Text(
                                    shown('${date.day}'),
                                    textScaler: TextScaler.noScaling,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ],
          if (onPhotos != null) ...[
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onPhotos,
                icon: const Icon(Icons.add_photo_alternate_outlined, size: 20),
                label: Text(
                  progressPhotoWeeks(data.of('photo'), now)
                          .firstWhere((w) => w.start == dateKey(start))
                          .photos
                          .isEmpty
                      ? 'أضف صورة هذا الأسبوع'
                      : 'صور تطورك الأسبوعية',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
