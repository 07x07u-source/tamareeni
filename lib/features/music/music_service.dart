import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/model.dart';
import 'music_model.dart';
import 'music_player.dart';

class MusicService extends ChangeNotifier with WidgetsBindingObserver {
  final MusicPlayer Function() factory;
  MusicPlayer? player;
  Json? current;
  String? error;
  bool _disposed = false;
  int _generation = 0;
  MusicService(this.factory) {
    WidgetsBinding.instance.addObserver(this);
  }
  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> start(Json row) async {
    validateMusicRecord(row);
    final ticket = ++_generation;
    await close(invalidate: false);
    if (_disposed || ticket != _generation) return;
    current = copy(row);
    error = null;
    MusicPlayer? next;
    try {
      next = factory();
      player = next;
      next.addListener(_changed);
      _changed();
      await next.initialize(parseMusicLink(row['url'] as String));
    } catch (_) {
      if (!_disposed && player == next) {
        error = 'تعذر إنشاء المشغّل. افتح الخدمة الرسمية أو حاول مجددًا.';
        _changed();
      }
    }
  }

  Future<void> pause() async {
    await player?.pause();
  }

  Future<void> close({bool invalidate = true}) async {
    if (invalidate) _generation++;
    final old = player;
    if (old != null) {
      try {
        await old.pause();
      } catch (_) {}
      if (identical(player, old)) {
        old.removeListener(_changed);
        old.dispose();
        player = null;
        current = null;
        error = null;
      }
    } else {
      current = null;
      error = null;
    }
    _changed();
  }

  Future<void> clear() async {
    await close();
    if (Platform.isAndroid || Platform.isIOS) {
      await WebViewCookieManager().clearCookies();
      final cleaner = WebViewController();
      await cleaner.clearLocalStorage();
      await cleaner.clearCache();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(pause());
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    WidgetsBinding.instance.removeObserver(this);
    final old = player;
    player = null;
    old?.removeListener(_changed);
    old?.dispose();
    super.dispose();
  }
}
