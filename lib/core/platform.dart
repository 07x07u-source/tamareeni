import 'dart:io';

import 'package:flutter/services.dart';

import 'model.dart';

// Keep the original bridge name so existing Android fakes and integrations work.
class AndroidBridge {
  bool get mobile => Platform.isAndroid || Platform.isIOS;
  Future<void> privacyLock() async {
    if (mobile) await channel.invokeMethod('privacyLock');
  }

  static const channel = MethodChannel('tamareeni/device');
  Future<Json> gymState() async => mobile
      ? Map<String, dynamic>.from(await channel.invokeMethod('gymState') as Map)
      : {'supported': false, 'pinned': false};
  Future<Json> startGym() async => mobile
      ? Map<String, dynamic>.from(await channel.invokeMethod('gymStart') as Map)
      : {'supported': false, 'pinned': false};
  Future<void> stopGym() async {
    if (mobile) await channel.invokeMethod('gymStop');
  }

  Future<Json> clock() async {
    if (!mobile) {
      final n = DateTime.now().millisecondsSinceEpoch;
      return {'wallMs': n, 'monoMs': n, 'bootMs': 0};
    }
    return Map<String, dynamic>.from(
      await channel.invokeMethod('clock') as Map,
    );
  }

  Future<bool> permission() async =>
      await channel.invokeMethod<bool>('permission') ?? false;
  Future<void> alarm(Json args) async {
    if (mobile) await channel.invokeMethod('alarm', args);
  }

  Future<void> cancel(int id) async {
    if (mobile) await channel.invokeMethod('cancel', {'id': id});
  }

  Future<String?> pick({bool image = false}) =>
      channel.invokeMethod<String>('pick', {'image': image});
  Future<bool> export(String path, String name, String mime) async =>
      await channel.invokeMethod<bool>('export', {
        'path': path,
        'name': name,
        'mime': mime,
      }) ??
      false;
}
