import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

final fullscreenPlaybackOwner = ValueNotifier<Object?>(null);
void setFullscreenPlayback(Object owner, bool active) {
  if (SchedulerBinding.instance.schedulerPhase ==
      SchedulerPhase.persistentCallbacks) {
    SchedulerBinding.instance.addPostFrameCallback(
      (_) => setFullscreenPlayback(owner, active),
    );
    return;
  }
  if (active) {
    fullscreenPlaybackOwner.value = owner;
  } else if (identical(fullscreenPlaybackOwner.value, owner)) {
    fullscreenPlaybackOwner.value = null;
  }
}

// One audible in-app player at a time. No media is downloaded or extracted.
final _players = <Object, Future<void> Function()>{};
void registerPlayback(Object owner, Future<void> Function() pause) =>
    _players[owner] = pause;
void unregisterPlayback(Object owner) => _players.remove(owner);
Future<void> claimPlayback(Object owner) async {
  for (final entry in _players.entries.toList()) {
    if (entry.key == owner) continue;
    try {
      await entry.value();
    } catch (_) {
      /* A disposed WebView cannot block the new player. */
    }
  }
}
