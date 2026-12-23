import 'dart:io';

import '../../core/model.dart';
import '../../core/platform.dart';
import '../../data/repository.dart';

class RestService {
  final Repository repo;
  final AndroidBridge bridge;
  RestService(this.repo, this.bridge);
  Future<void> start(int seconds) async {
    final c = await bridge.clock();
    final data = await repo.read();
    final timer = {
      'id': 'timer',
      'wallEnd': (c['wallMs'] as int) + seconds * 1000,
      'monoEnd': (c['monoMs'] as int) + seconds * 1000,
      'bootMs': c['bootMs'],
      'status': 'running',
      'durationSeconds': seconds,
    };
    await bridge.cancel(1);
    await repo.put('timer', timer);
    if (data.settings['notifications'] == true) {
      await bridge.alarm({
        'id': 1,
        'at': timer['wallEnd'],
        'title': 'انتهت الراحة',
        'body': 'ابدأ المجموعة التالية عندما تكون مستعدًا.',
        'sound': data.settings['sound'],
        'vibration': data.settings['vibration'],
      });
    }
  }

  Future<int> remaining() async {
    final data = await repo.read();
    final timer = data.find('timer');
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
    final d = await repo.read();
    if (d.find('timer') != null) {
      await repo.change('timer', (t) => t['status'] = 'stopped');
    }
  }

  Future<void> adjust(int seconds) async {
    final left = await remaining();
    if (left + seconds <= 0) {
      await stop();
    } else {
      await start((left + seconds).clamp(1, 3600));
    }
  }

  Future<void> reconcile() async {
    final left = await remaining();
    if (left == 0) {
      await stop();
      return;
    }
    final data = await repo.read();
    await bridge.cancel(1);
    if (data.settings['notifications'] == true) {
      await bridge.alarm({
        'id': 1,
        'at': DateTime.now().millisecondsSinceEpoch + left * 1000,
        'title': 'انتهت الراحة',
        'body': 'ابدأ المجموعة التالية عندما تكون مستعدًا.',
        'sound': data.settings['sound'],
        'vibration': data.settings['vibration'],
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
    for (final reminder
        in data.of('reminder').where((r) => r['enabled'] == true)) {
      for (final weekday in reminder['days'] as List) {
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
