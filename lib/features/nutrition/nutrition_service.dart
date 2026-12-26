import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/model.dart';
import '../../core/platform.dart';
import '../session/rest_service.dart';
import '../../data/repository.dart';
import 'nutrition_repository.dart';
import 'ios_schedule.dart';

import 'package:timezone/timezone.dart' as tz;

class NutritionService extends ChangeNotifier {
  bool get mobile => Platform.isAndroid || Platform.isIOS;
  final Repository repo;
  final Directory root;
  static const channel = MethodChannel('tamareeni/nutrition');
  Json state = {};
  double? navigationInset;
  String? launchRoute;
  bool _busy = false;
  bool _refreshAgain = false;
  bool _disposed = false;
  bool active;
  StreamSubscription<AppData>? subscription;
  Timer? debounce;
  String? scheduleFingerprint;
  NutritionService(this.repo, this.root, {this.active = true}) {
    subscription = repo.watch().listen((data) {
      final fingerprint = jsonEncode(
        data.rows
            .where(
              (r) => [
                'schedule',
                'session',
                'daily',
                'reminder',
                'day',
                'settings',
                'nutrition_settings',
                'nutrition_plan',
                if (Platform.isIOS) ...[
                  'nutrition_occurrence',
                  'nutrition_intake',
                  'nutrition_fluid',
                  'nutrition_supplement',
                ],
              ].contains(r['_kind']),
            )
            .map(
              (r) => [
                r['id'],
                if (r['_kind'] == 'session') r['status'] else r['_updated'],
              ],
            )
            .toList(),
      );
      if (fingerprint != scheduleFingerprint) {
        scheduleFingerprint = fingerprint;
        debounce?.cancel();
        debounce = Timer(const Duration(milliseconds: 350), () {
          if (!_disposed) unawaited(refresh());
        });
      }
    });
    if (mobile) {
      channel.setMethodCallHandler((call) async {
        if (call.method == 'timeChanged') await refresh();
        if (call.method == 'changed') repo.notifyExternalChange();
        if (call.method == 'bars') {
          navigationInset = (call.arguments as num).toDouble();
          notifyListeners();
        }
        if (call.method == 'route') {
          launchRoute = call.arguments as String;
          notifyListeners();
        }
      });
    }
  }
  Future<void> refresh() async {
    if (_disposed || !active) {
      return;
    }
    if (_busy) {
      _refreshAgain = true;
      return;
    }
    _busy = true;
    try {
      repo.notifyExternalChange();
      if (mobile) {
        if (Platform.isIOS) {
          final reduce = await channel.invokeMethod<bool>('reduceTransparency');
          if (reduce != null &&
              (await repo.get('settings'))['opaque'] != reduce) {
            await repo.change('settings', (s) => s['opaque'] = reduce);
          }
        }
        final zone = await channel.invokeMethod<String>('zone');
        if (zone != null) {
          // Reject an unsupported device alias before persisting an unusable zone.
          tz.getLocation(zone);
        }
        final data = await repo.read();
        final settings = nutritionSettings(data);
        if (Platform.isIOS &&
            data.settings['zoneMode'] == 'device' &&
            zone != null &&
            data.settings['zone'] != zone) {
          await repo.change('settings', (s) => s['zone'] = zone);
        }
        if (settings['zoneMode'] == 'device' &&
            zone != null &&
            settings['zone'] != zone) {
          await repo.put('nutrition_settings', {...settings, 'zone': zone});
        }
      }
      await NutritionRepository(repo).ensureHorizon();
      if (mobile) {
        if (Platform.isAndroid && active && !_disposed) {
          await RestService(repo, AndroidBridge()).scheduleReminders();
        }
        final args = Platform.isIOS
            ? iosReminderPlan(await repo.read(), DateTime.now())
            : {'path': '${root.path}/tamareeni.sqlite'};
        if (!active || _disposed) return;
        state = Map<String, dynamic>.from(
          await channel.invokeMethod('sync', args) as Map,
        );
        if (Platform.isIOS && state['notifications'] == true) {
          state['through'] = args['through'];
          state['deferred'] = args['deferred'];
        }
        final route = await channel.invokeMethod<String>('takeRoute');
        if (route != null) launchRoute = route;
      }
      if (!_disposed) notifyListeners();
    } catch (e) {
      state = {'error': e is PlatformException ? e.message : e.toString()};
      if (!_disposed) notifyListeners();
    } finally {
      _busy = false;
      if (_refreshAgain && !_disposed) {
        _refreshAgain = false;
        unawaited(refresh());
      }
    }
  }

  Future<bool> enablePermission() async =>
      !mobile ? false : await channel.invokeMethod<bool>('permission') ?? false;
  Future<void> command(String method) async {
    if (mobile) await channel.invokeMethod(method);
    await refresh();
  }

  @override
  void dispose() {
    _disposed = true;
    debounce?.cancel();
    unawaited(subscription?.cancel());
    if (mobile) channel.setMethodCallHandler(null);
    super.dispose();
  }
}
