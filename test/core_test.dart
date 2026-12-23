import 'package:flutter_test/flutter_test.dart';
import 'package:tamareeni/core/model.dart';
import 'package:tamareeni/data/seed.dart';

void main() {
  test('only individually confirmed sides contribute volume, copying other side is still draft', () {
    final ex = {
      ...seedExercises().firstWhere((e) => e['id'] == 'hammer'),
      'mode': 'separate',
    };
    final set = {
      'status': 'draft',
      'type': 'work',
      'grams': 7500,
      'right': 12,
      'left': 12,
      'completedSides': ['right'],
    };
    expect(volume(set, ex), 90);
    expect(confirmedSet(set)['left'], isNull);
    expect(
      volume({
        ...set,
        'completedSides': ['right', 'left'],
        'status': 'completed',
      }, ex),
      180,
    );
  });
  test('decimal Arabic and Persian input, blank and invalid stay null', () {
    expect(grams('٧٫٥'), 7500);
    expect(grams('7.5'), 7500);
    expect(grams('۷.۵'), 7500);
    expect(grams(''), isNull);
    expect(number('NaN'), isNull);
    expect(number('-3'), isNull);
    expect(grams('0'), 0);
  });
  test('23 variants, 20 default slots, exact day and set exceptions', () {
    final ex = seedExercises(), days = seedDays(ex);
    expect(ex.length, 23);
    expect(days.length, 4);
    expect(days.expand((d) => maps(d['exercises'])).length, 20);
    expect(days.first['weekday'], 6);
    expect(ex.firstWhere((e) => e['id'] == 'side_plank')['mode'], 'separate');
    expect(ex.firstWhere((e) => e['id'] == 'wrist_flex')['targetSets'], 1);
    expect(suggestedSets('side_plank', 3), isNull);
    expect(suggestedSets('leg_press', 3), isNull);
    expect(suggestedSets('lateral_raise', 3), isNull);
    expect(suggestedSets('leg_press', 2), isNull);
  });
  test('per hand bilateral volume never doubles twice', () {
    final ex = seedExercises().firstWhere((e) => e['id'] == 'hammer');
    final set = {
      'grams': 7500,
      'value': 12,
      'status': 'completed',
      'type': 'work',
    };
    expect(volume(set, ex), 180);
    expect(
      volume({...set, 'right': 12, 'left': 12}, {...ex, 'mode': 'separate'}),
      180,
    );
    expect(
      volume({...set, 'right': 12, 'left': null}, {...ex, 'mode': 'separate'}),
      90,
    );
    expect(
      setValid(
        {...set, 'right': 12, 'left': null},
        {...ex, 'mode': 'separate'},
      ),
      false,
    );
    expect(volume({...set, 'status': 'draft'}, ex), isNull);
    expect(volume({...set, 'type': 'warmup'}, ex), isNull);
    expect(volume(set, {...ex, 'load': 'body'}), isNull);
    expect(volume(set, {...ex, 'load': 'assistance'}), isNull);
    expect(volume(set, {...ex, 'unit': 'seconds'}), isNull);
  });
  test('static seconds require both sides, never volume', () {
    final e = seedExercises().firstWhere((e) => e['id'] == 'side_plank');
    expect(setValid({'right': 20, 'left': 15}, e), true);
    expect(setValid({'right': 20}, e), false);
    expect(
      volume({
        'right': 20,
        'left': 15,
        'status': 'completed',
        'type': 'work',
      }, e),
      isNull,
    );
  });
  test('timer uses monotonic clock through wall changes and bounded reboot fallback', () {
    final t = {'monoEnd': 190000, 'wallEnd': 1000090000, 'bootMs': 999900000};
    expect(
      restRemaining(
        t,
        wallMs: 1000030000,
        monotonicMs: 130000,
        bootMs: 999900000,
      ),
      60,
    );
    expect(
      restRemaining(
        t,
        wallMs: 1001000000,
        monotonicMs: 130000,
        bootMs: 999900000,
      ),
      60,
    );
    expect(
      restRemaining(
        t,
        wallMs: 1000100000,
        monotonicMs: 5000,
        bootMs: 1000095000,
      ),
      0,
    );
  });
  test('pause duration excluded and negative clock change bounded', () {
    final s = {'status': 'paused', 'elapsedMs': 50000, 'resumedAt': 0};
    expect(elapsedSeconds(s, DateTime.fromMillisecondsSinceEpoch(9999999)), 50);
    expect(
      elapsedSeconds({
        'status': 'running',
        'elapsedMs': 0,
        'resumedAt': 5000,
      }, DateTime.fromMillisecondsSinceEpoch(1000)),
      0,
    );
  });
  test('averages omit absent measurements and Sunday starts week', () {
    expect(average([54, 56]), 55);
    expect(average([]), isNull);
    expect(dateKey(weekStart(DateTime(2026, 11, 29))), '2026-11-29');
  });
}
