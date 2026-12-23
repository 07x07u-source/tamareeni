import '../../core/model.dart';

// Calendar dates are deliberately reconstructed without times: DST and elapsed
// hours must not change whether two recorded training dates are consecutive.
DateTime calendarDay(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);

class TrainingConsistency {
  final Set<String> completedDates;
  final int current;
  final int longest;
  int get totalDays => completedDates.length;
  const TrainingConsistency(this.completedDates, this.current, this.longest);

  factory TrainingConsistency.from(List<Json> sessions, DateTime now) {
    final today = calendarDay(now);
    final dates = <String>{};
    for (final session in sessions) {
      if (session['status'] != 'completed' || session['_deleted'] == true) {
        continue;
      }
      final raw = session['localDate'];
      final parsed = raw is String ? DateTime.tryParse(raw) : null;
      if (parsed == null || dateKey(parsed) != raw) continue;
      final day = calendarDay(parsed);
      if (!day.isAfter(today)) dates.add(dateKey(day));
    }
    final sorted = dates.toList()..sort();
    var longest = 0;
    var run = 0;
    DateTime? previous;
    for (final key in sorted) {
      final day = DateTime.parse('${key}T00:00:00Z');
      run = previous != null && day.difference(previous).inDays == 1
          ? run + 1
          : 1;
      if (run > longest) longest = run;
      previous = day;
    }
    var cursor = dates.contains(dateKey(today))
        ? today
        : today.subtract(const Duration(days: 1));
    var current = 0;
    while (dates.contains(dateKey(cursor))) {
      current++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return TrainingConsistency(Set.unmodifiable(dates), current, longest);
  }
}

const photoPoseNames = {
  'front': 'أمام',
  'side': 'جانب',
  'back': 'خلف',
  'other': 'أخرى',
};

String photoPose(Json photo) => photoPoseNames[photo['pose']] ?? 'صورة';

class PhotoWeek {
  final String start;
  final List<Json> photos;
  const PhotoWeek(this.start, this.photos);
}

List<Json> sortedProgressPhotos(Iterable<Json> rows) =>
    rows.where((p) => p['_deleted'] != true).toList()..sort((a, b) {
      final date = (a['date'] as String).compareTo(b['date'] as String);
      if (date != 0) return date;
      final updated = (a['_updated'] as int? ?? 0).compareTo(
        b['_updated'] as int? ?? 0,
      );
      return updated != 0
          ? updated
          : (a['id'] as String).compareTo(b['id'] as String);
    });

List<PhotoWeek> progressPhotoWeeks(Iterable<Json> photos, DateTime now) {
  final grouped = <String, List<Json>>{dateKey(weekStart(now)): []};
  for (final photo in sortedProgressPhotos(photos)) {
    final week = dateKey(weekStart(DateTime.parse(photo['date'] as String)));
    (grouped[week] ??= []).add(photo);
  }
  final keys = grouped.keys.toList()..sort((a, b) => b.compareTo(a));
  return keys.map((key) => PhotoWeek(key, grouped[key]!)).toList();
}
