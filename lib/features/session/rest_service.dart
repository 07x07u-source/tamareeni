import 'dart:io';

import '../../core/model.dart';
import 'workout_alerts.dart';
import '../../core/platform.dart';
import '../../data/repository.dart';

class RestService {
  final Repository repo;
  final AndroidBridge bridge;
  RestService(this.repo, this.bridge);
  Future<void> afterSet(int seconds) async {
    if ((await repo.get('settings'))['autoRest'] != false) await start(seconds);
  }

  int _remainingMs(Json t, Json time) {
    final mono = ((t['bootMs'] as int) - (time['bootMs'] as int)).abs() < 5000;
    return ((t[mono ? 'monoEnd' : 'wallEnd'] as int) -
            (time[mono ? 'monoMs' : 'wallMs'] as int))
        .clamp(0, 3600000);
  }

  Future<void> pause() async {
    final time = await bridge.clock();
    await repo.db.transaction(() async {
      final t = await repo.get('timer');
      if (t['status'] != 'running') return;
      final left = _remainingMs(t, time);
      await repo.put('timer', {
        ...t,
        'status': left > 0 ? 'paused' : 'stopped',
        'leftMs': left.clamp(0, 3600000),
      });
    });
    await bridge.cancel(1);
  }

  Future<void> resume() async {
    final t = await repo.get('timer');
    if (t['status'] == 'paused') await _start(t['leftMs']);
  }

  Future<void> start(int seconds) => _start(seconds * 1000);
  Future<void> _start(int ms) async {
    final seconds = (ms / 1000).ceil();
    final c = await bridge.clock();
    final settings = await repo.get('settings');
    final timer = {
      'id': 'timer',
      'wallEnd': (c['wallMs'] as int) + ms,
      'monoEnd': (c['monoMs'] as int) + ms,
      'bootMs': c['bootMs'],
      'status': 'running',
      'durationSeconds': seconds,
    };
    await bridge.cancel(1);
    await repo.put('timer', timer);
    if (settings['notifications'] == true && settings['restAlert'] != false) {
      await bridge.alarm({
        'id': 1,
        'at': timer['wallEnd'],
        'title': 'انتهت الراحة',
        'body': 'ابدأ المجموعة التالية عندما تكون مستعدًا.',
        'sound': settings['sound'],
        'vibration': settings['vibration'],
      });
    }
  }

  Future<int> remaining() async {
    final timer = await repo.timer();
    if (timer?['status'] == 'paused') {
      return ((timer!['leftMs'] as int) / 1000).ceil();
    }
    if (timer == null || timer['status'] != 'running') return 0;
    final c = await bridge.clock();
    return restRemaining(
      timer,
      wallMs: c['wallMs'] as int,
      monotonicMs: c['monoMs'] as int,
      bootMs: c['bootMs'] as int,
    );
  }

  Future<void> stop() async {
    await bridge.cancel(1);
    if (await repo.timer() != null) {
      await repo.change('timer', (t) => t['status'] = 'stopped');
    }
  }

  Future<void> adjust(int seconds) async {
    final timer = await repo.timer();
    if (timer?['status'] == 'paused') {
      final left = (timer!['leftMs'] as int) + seconds * 1000;
      if (left <= 0) {
        await stop();
      } else {
        await repo.put('timer', {...timer, 'leftMs': left.clamp(1, 3600000)});
      }
      return;
    }
    if (timer == null || timer['status'] != 'running') return;
    final left = _remainingMs(timer, await bridge.clock()) + seconds * 1000;
    if (left <= 0) {
      await stop();
    } else {
      await _start(left.clamp(1, 3600000));
    }
  }

  Future<void> reconcile() async {
    final timer = await repo.timer();
    if (timer == null || timer['status'] != 'running') {
      await bridge.cancel(1);
      return;
    }
    final clock = await bridge.clock();
    final left = _remainingMs(timer, clock);
    if (left == 0) {
      await stop();
      return;
    }
    final settings = await repo.get('settings');
    await bridge.cancel(1);
    if (settings['notifications'] == true && settings['restAlert'] != false) {
      await bridge.alarm({
        'id': 1,
        'at': (clock['wallMs'] as int) + left,
        'title': 'انتهت الراحة',
        'body': 'ابدأ المجموعة التالية عندما تكون مستعدًا.',
        'sound': settings['sound'],
        'vibration': settings['vibration'],
      });
    }
  }

  Future<void> scheduleReminders() async {
    // iOS reconciles all weekly and meal requests in one shared queue.
    if (Platform.isIOS) return;
    final data = await repo.read();
    for (var id = 100; id < 200; id++) {
      await bridge.cancel(id);
    }
    if (data.settings['reminders'] != true) return;
    final now = data.now();
    var id = 100;
    for (final event in workoutAlerts(data, now).take(72)) {
      await bridge.alarm({
        ...event,
        'id': id++,
        'vibration': data.settings['vibration'],
      });
    }
    for (final reminder
        in data.of('reminder').where((r) => r['enabled'] == true)) {
      if (reminder['type'] == 'workout' &&
          data.settings['activeTemplate'] == pplTemplate) {
        continue;
      }
      for (final weekday in (reminder['days'] as List).toSet()) {
        if (id >= 200) break;
        var at = DateTime(
          now.year,
          now.month,
          now.day,
          reminder['hour'] as int,
          reminder['minute'] as int,
        );
        while (at.weekday != weekday ||
            !at.isAfter(
              DateTime(now.year, now.month, now.day, now.hour, now.minute),
            )) {
          at = at.add(const Duration(days: 1));
        }
        await bridge.alarm({
          'id': id++,
          'at': at.millisecondsSinceEpoch,
          'title': reminder['name'],
          'body': reminder['type'] == 'weight'
              ? 'سجل قياسك بتاريخ اليوم.'
              : 'موعد تمرينك؛ يمكنك إعادة الجدولة عند الحاجة.',
          'sound': data.settings['sound'],
          'vibration': data.settings['vibration'],
          'repeatWeekly': true,
          'weekday': weekday,
          'hour': reminder['hour'],
          'minute': reminder['minute'],
          'zone': data.settings['zone'],
        });
      }
    }
  }
}
