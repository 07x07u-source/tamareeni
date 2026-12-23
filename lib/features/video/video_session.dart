import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../core/playback.dart';
import '../../core/media_webview.dart';
import 'video_catalog.dart';

enum ClipPhase { loading, ready, playing, paused, buffering, ended, failed }

abstract class ExerciseVideoSession extends ChangeNotifier {
  ClipPhase phase = ClipPhase.loading;
  int? errorCode;
  bool get isFullscreen => false;
  Future<void> initialize(ExerciseVideo video);
  Future<void> pause();
  Widget view(BuildContext context);
}

typedef VideoSessionFactory = ExerciseVideoSession Function();

class YoutubeVideoSession extends ExerciseVideoSession {
  final String fullscreenTitle;
  YoutubeVideoSession({this.fullscreenTitle = 'فيديو التمرين'});
  final WebViewController controller = mediaWebView();
  Timer? _timeout;
  bool _closed = false;
  Route<void>? _fullscreen;
  NavigatorState? _fullscreenNavigator;

  @override
  bool get isFullscreen => _fullscreen != null;

  void _update(ClipPhase value, [int? code]) {
    if (_closed) return;
    if (value != ClipPhase.loading && value != ClipPhase.buffering) {
      _timeout?.cancel();
    }
    phase = value;
    if (value == ClipPhase.playing) unawaited(claimPlayback(this));
    errorCode = code;
    notifyListeners();
  }

  @override
  Future<void> initialize(ExerciseVideo video) async {
    registerPlayback(this, pause);
    _timeout = Timer(
      const Duration(seconds: 20),
      () => _update(ClipPhase.failed, -2),
    );
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setBackgroundColor(Colors.black);
    await controller.addJavaScriptChannel(
      'TamareeniVideo',
      onMessageReceived: (message) {
        if (_closed) return;
        try {
          final data = jsonDecode(message.message) as Map;
          final event = data['event'];
          final code = data['code'];
          if (event == 'ready') _update(ClipPhase.ready);
          if (event == 'error') {
            _update(ClipPhase.failed, code is int ? code : -1);
          }
          if (event == 'state') {
            _update(switch (code) {
              1 => ClipPhase.playing,
              2 => ClipPhase.paused,
              3 => ClipPhase.buffering,
              0 => ClipPhase.ended,
              _ => ClipPhase.ready,
            });
          }
        } catch (_) {
          // Ignore unrelated/malformed messages; the bounded load timeout remains.
        }
      },
    );
    await controller.setNavigationDelegate(
      NavigationDelegate(
        onWebResourceError: (error) {
          if (error.isForMainFrame == true) _update(ClipPhase.failed, -1);
        },
        onNavigationRequest: (request) {
          final uri = Uri.tryParse(request.url);
          return uri?.scheme == 'https' || request.url == 'about:blank'
              ? NavigationDecision.navigate
              : NavigationDecision.prevent;
        },
      ),
    );
    final platform = controller.platform;
    if (platform is AndroidWebViewController) {
      await platform.setMediaPlaybackRequiresUserGesture(false);
    }
    if (_closed) return;
    await controller.loadHtmlString(
      youtubeDocument(video),
      baseUrl: videoAppOrigin,
    );
  }

  @override
  Widget view(BuildContext context) {
    final platform = controller.platform;
    if (platform is AndroidWebViewController) {
      // Complete the native hide callback even when Android Back closes the route.
      // This avoids a black/stuck inline view after leaving YouTube fullscreen.
      unawaited(
        platform.setCustomWidgetCallbacks(
          onShowCustomWidget: (widget, onExit) {
            if (_closed || !context.mounted || _fullscreen != null) {
              onExit();
              return;
            }
            final navigator = Navigator.of(context, rootNavigator: true);
            final route = MaterialPageRoute<void>(
              fullscreenDialog: true,
              builder: (c) => Scaffold(
                backgroundColor: Colors.black,
                appBar: AppBar(
                  backgroundColor: Colors.black,
                  foregroundColor: Colors.white,
                  leading: CloseButton(onPressed: () => Navigator.pop(c)),
                  title: Text(fullscreenTitle),
                ),
                body: SafeArea(child: widget),
              ),
            );
            _fullscreen = route;
            unawaited(claimPlayback(this));
            setFullscreenPlayback(this, true);
            _fullscreenNavigator = navigator;
            unawaited(
              navigator.push(route).whenComplete(() {
                if (_fullscreen == route) {
                  _fullscreen = null;
                  setFullscreenPlayback(this, false);
                  _fullscreenNavigator = null;
                  onExit();
                }
              }),
            );
          },
          onHideCustomWidget: () {
            setFullscreenPlayback(this, false);
            final route = _fullscreen, navigator = _fullscreenNavigator;
            _fullscreen = null;
            _fullscreenNavigator = null;
            if (route != null &&
                navigator != null &&
                navigator.mounted &&
                route.isActive) {
              if (route.isCurrent) {
                navigator.pop();
              } else {
                navigator.removeRoute(route);
              }
            }
          },
        ),
      );
    }
    if (platform is AndroidWebViewController) {
      return WebViewWidget.fromPlatformCreationParams(
        params: AndroidWebViewWidgetCreationParams(
          controller: platform,
          displayWithHybridComposition: true,
        ),
      );
    }
    return WebViewWidget(controller: controller);
  }

  @override
  Future<void> pause() async {
    if (_closed) return;
    try {
      await controller.runJavaScript(
        'if(window.player && player.pauseVideo){player.pauseVideo();}',
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    setFullscreenPlayback(this, false);
    unregisterPlayback(this);
    _closed = true;
    _timeout?.cancel();
    unawaited(
      controller
          .runJavaScript(
            'if(window.player && player.destroy){player.destroy();}',
          )
          .catchError((Object _) {}),
    );
    super.dispose();
  }
}
