import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/model.dart';
import '../../core/platform.dart';
import '../../data/repository.dart';

class GymService extends ChangeNotifier {
  final Repository repo;
  final AndroidBridge bridge;
  final DateTime Function() now;
  String? sessionId, error;
  bool pinned = false, pending = false, busy = false;
  bool _disposed = false, _polling = false;
  Timer? _timer;
  StreamSubscription<AppData>? _watcher;
  DateTime? _deadline;
  int _epoch = 0;
  bool get enabled => sessionId != null;
  GymService(this.repo, this.bridge, {DateTime Function()? clock})
    : now = clock ?? DateTime.now;
  void _emit() {
    if (!_disposed) notifyListeners();
  }

  void _watch() {
    if (_disposed) return;
    _timer ??= Timer.periodic(
      Duration(seconds: defaultTargetPlatform == TargetPlatform.iOS ? 3 : 1),
      (_) => unawaited(reconcile()),
    );
    _watcher ??= repo.watch().listen(
      (data) {
        final target = sessionId == null ? null : data.find(sessionId!);
        if (enabled && !busy && (target == null || !active(target))) {
          unawaited(stop().catchError((Object _) {}));
        }
      },
      onError: (Object e) {
        error = 'تعذر قراءة الحصة. يمكنك إيقاف وضع النادي يدويًا.';
        _emit();
      },
    );
  }

  Future<void> restore() async {
    final ticket = _epoch;
    try {
      final native = await bridge.gymState();
      if (_disposed || ticket != _epoch || native['pinned'] != true) return;
      final data = await repo.read();
      if (_disposed || ticket != _epoch) return;
      if (data.current == null) {
        await bridge.stopGym();
        return;
      }
      sessionId = data.current!['id'] as String;
      pinned = true;
      _watch();
      _emit();
    } catch (_) {
      /* A platform error does not block opening the app. */
    }
  }

  Future<void> enable(String id) async {
    if (busy || enabled || _disposed) return;
    final data = await repo.read();
    if (busy || enabled || _disposed) return;
    final session = data.find(id);
    if (session == null || !active(session) || data.current?['id'] != id) {
      throw StateError('ابدأ حصة أو استأنفها قبل وضع النادي.');
    }
    busy = true;
    _epoch++;
    error = null;
    _emit();
    try {
      final native = await bridge.startGym();
      if (_disposed) return;
      if (native['supported'] != true) {
        throw UnsupportedError('تثبيت الشاشة متاح في Android فقط.');
      }
      sessionId = id;
      pinned = native['pinned'] == true;
      pending = !pinned;
      _deadline = now().add(
        Duration(
          seconds: defaultTargetPlatform == TargetPlatform.iOS ? 90 : 20,
        ),
      );
      _watch();
    } catch (e) {
      error = defaultTargetPlatform == TargetPlatform.iOS
          ? 'تعذر متابعة الوصول الموجّه.'
          : 'تعذر تفعيل تثبيت الشاشة. تأكد من إتاحته في إعدادات Android.';
      rethrow;
    } finally {
      busy = false;
      _emit();
    }
  }

  Future<void> reconcile() async {
    if (_disposed || busy || _polling || !enabled) return;
    _polling = true;
    final ticket = _epoch;
    final targetId = sessionId!;
    try {
      final native = await bridge.gymState();
      if (_disposed || ticket != _epoch) return;
      final actual = native['pinned'] == true;
      if (actual) {
        if (!pinned || pending) {
          pinned = true;
          pending = false;
          error = null;
          _emit();
        }
        final data = await repo.read();
        if (!_disposed &&
            ticket == _epoch &&
            !active(data.find(targetId) ?? {})) {
          await stop();
        }
      } else if (pinned || (pending && now().isAfter(_deadline!))) {
        await stop();
      }
    } catch (_) {
      error = 'تعذر التحقق من التثبيت؛ استخدم اختصار الجهاز للخروج عند الحاجة.';
      _emit();
    } finally {
      _polling = false;
    }
  }

  Future<void> stop() async {
    if (busy) return;
    _epoch++;
    busy = true;
    try {
      await bridge.stopGym();
      if (_disposed) return;
      sessionId = null;
      pinned = false;
      pending = false;
      error = null;
      _timer?.cancel();
      _timer = null;
      await _watcher?.cancel();
      _watcher = null;
    } catch (_) {
      error = 'تعذر فك التثبيت. يمكنك استخدام اختصار الجهاز.';
      rethrow;
    } finally {
      busy = false;
      _emit();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    unawaited(_watcher?.cancel());
    super.dispose();
  }
}
