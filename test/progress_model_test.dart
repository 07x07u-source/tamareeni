import 'package:flutter_test/flutter_test.dart';
import 'package:tamareeni/core/model.dart';
import 'package:tamareeni/features/progress/progress_model.dart';

Json session(String date, [String status = 'completed']) => {
  'localDate': date,
  'status': status,
};
Json photo(String id, String date, [int updated = 0]) => {
  'id': id,
  'date': date,
  '_updated': updated,
};

void main() {
  test('new account has no invented consistency', () {
    final result = TrainingConsistency.from([], DateTime(2026, 11, 30));
    expect([result.current, result.longest, result.totalDays], [0, 0, 0]);
  });
  test('duplicates, partial sessions, cancelled sessions and future dates never inflate days', () {
    final result = TrainingConsistency.from([
      session('2026-11-28'),
      session('2026-11-29'),
      session('2026-11-29'),
      session('2026-11-30'),
      session('2026-11-30', 'partial'),
      session('2026-12-01'),
      session('2026-11-27', 'cancelled'),
      session('2026-11-26', 'running'),
      {...session('2026-11-25'), '_deleted': true},
    ], DateTime(2026, 11, 30, 23, 59));
    expect([result.current, result.longest, result.totalDays], [3, 3, 3]);
  });
  test('yesterday keeps a streak alive until today ends; one missed day resets current only', () {
    final sessions = [
      session('2026-11-27'),
      session('2026-11-28'),
      session('2026-11-29'),
    ];
    expect(
      TrainingConsistency.from(sessions, DateTime(2026, 11, 30)).current,
      3,
    );
    final afterMissing = TrainingConsistency.from(
      sessions,
      DateTime(2026, 12, 1),
    );
    expect(
      [afterMissing.current, afterMissing.longest, afterMissing.totalDays],
      [0, 3, 3],
    );
  });
  test('a new run does not erase the longer historical streak', () {
    final result = TrainingConsistency.from([
      session('2026-11-21'),
      session('2026-11-22'),
      session('2026-11-23'),
      session('2026-11-29'),
      session('2026-11-30'),
    ], DateTime(2026, 11, 30));
    expect([result.current, result.longest, result.totalDays], [2, 3, 5]);
  });
  test(
    'calendar dates survive month/year boundaries and different time offsets',
    () {
      final result = TrainingConsistency.from([
        session('2026-12-30'),
        session('2026-12-31'),
        session('2027-01-01'),
        session('invalid'),
        session('2026-02-31'),
      ], DateTime.utc(2027, 1, 1, 0, 5));
      // Explicit calendar input avoids treating an elapsed 24h period as a day.
      final calendar = TrainingConsistency.from([
        session('2026-12-30'),
        session('2026-12-31'),
        session('2027-01-01'),
      ], DateTime(2027, 1, 1, 0, 5));
      expect(calendar.current, 3);
      expect([result.current, result.totalDays], [3, 3]);
    },
  );
  test('photo weeks begin Sunday; all images stay in their original week, newest weeks first', () {
    final photos = [
      photo('c', '2026-11-30'),
      photo('b', '2026-11-28'),
      photo('a', '2026-11-27'),
    ];
    final weeks = progressPhotoWeeks(photos, DateTime(2026, 11, 30));
    expect(weeks.map((w) => w.start), ['2026-11-29', '2026-11-22']);
    expect(weeks.first.photos.map((p) => p['id']), ['c']);
    expect(weeks.last.photos.map((p) => p['id']), ['a', 'b']);
    expect(
      photos.first['id'],
      'c',
      reason: 'grouping must not mutate caller order',
    );
  });
  test('current empty week remains actionable; old metadata and same-day images are preserved', () {
    final rows = [
      photo('b', '2026-11-20', 2),
      photo('a', '2026-11-20', 1),
      {...photo('deleted', '2026-11-30'), '_deleted': true},
    ];
    final weeks = progressPhotoWeeks(rows, DateTime(2026, 11, 30));
    expect(weeks.first.start, '2026-11-29');
    expect(weeks.first.photos, isEmpty);
    expect(weeks.last.photos.map((p) => p['id']), ['a', 'b']);
    expect(photoPose(rows.first), 'صورة');
  });
}
