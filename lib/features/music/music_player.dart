import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../core/playback.dart';
import '../../core/media_webview.dart';
import '../video/video_catalog.dart' show videoAppOrigin;
import '../video/video_session.dart' show ClipPhase;
import 'music_model.dart';

abstract class MusicPlayer extends ChangeNotifier {
  ClipPhase phase = ClipPhase.loading;
  String? failure;
  Future<void> initialize(MusicLink link);
  Future<void> pause();
  Widget view(BuildContext context);
}

class OfficialMusicPlayer extends MusicPlayer {
  final controller = mediaWebView();
  bool _disposed = false;
  Timer? _timeout;
  void _update(ClipPhase value, [String? error]) {
    if (_disposed) return;
    phase = value;
    failure = error;
    if (value != ClipPhase.loading && value != ClipPhase.buffering) {
      _timeout?.cancel();
    }
    if (value == ClipPhase.playing) unawaited(claimPlayback(this));
    notifyListeners();
  }

  @override
  Future<void> initialize(MusicLink link) async {
    registerPlayback(this, pause);
    _timeout = Timer(
      const Duration(seconds: 25),
      () => _update(
        ClipPhase.failed,
        'تعذر تحميل المشغّل. أعد المحاولة أو افتح الخدمة الرسمية.',
      ),
    );
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setBackgroundColor(Colors.black);
    await controller.addJavaScriptChannel(
      'TamareeniMusic',
      onMessageReceived: (message) {
        if (_disposed) return;
        try {
          final event = jsonDecode(message.message) as Map;
          if (event['event'] == 'ready') _update(ClipPhase.ready);
          if (event['event'] == 'error') {
            _update(
              ClipPhase.failed,
              'المحتوى غير متاح داخل التضمين. جرّب فتحه في الخدمة الرسمية.',
            );
          }
          if (event['event'] == 'state') {
            _update(switch (event['state']) {
              1 => ClipPhase.playing,
              2 => ClipPhase.paused,
              0 => ClipPhase.ended,
              _ => ClipPhase.ready,
            });
          }
        } catch (_) {}
      },
    );
    await controller.setNavigationDelegate(
      NavigationDelegate(
        onWebResourceError: (error) {
          if (error.isForMainFrame == true) {
            _update(ClipPhase.failed, 'تحقق من الإنترنت ثم أعد المحاولة.');
          }
        },
        onNavigationRequest: (request) {
          final uri = Uri.tryParse(request.url);
          if (request.url == 'about:blank') return NavigationDecision.navigate;
          if (uri?.scheme != 'https') return NavigationDecision.prevent;
          if (request.isMainFrame &&
              uri!.host != Uri.parse(videoAppOrigin).host) {
            unawaited(pause());
            _update(
              ClipPhase.failed,
              'لفتح الحساب أو التطبيق، اختر «افتح في الخدمة» من مكتبتك قبل وضع النادي.',
            );
            return NavigationDecision.prevent;
          }
          final host = uri!.host;
          final trusted = [
            'youtube.com',
            'youtube-nocookie.com',
            'google.com',
            'spotify.com',
            'spotifycdn.com',
            'scdn.co',
            'com.yaser.tamareeni',
          ].any((h) => host == h || host.endsWith('.$h'));
          return trusted
              ? NavigationDecision.navigate
              : NavigationDecision.prevent;
        },
      ),
    );
    if (controller.platform case final AndroidWebViewController android) {
      await android.setMediaPlaybackRequiresUserGesture(false);
    }
    if (!_disposed) {
      await controller.loadHtmlString(
        musicDocument(link),
        baseUrl: videoAppOrigin,
      );
    }
  }

  @override
  Future<void> pause() async {
    if (_disposed) return;
    try {
      await controller.runJavaScript(
        'if(window.pauseMusic){window.pauseMusic();}',
      );
    } catch (_) {}
  }

  @override
  Widget view(BuildContext context) {
    if (controller.platform case final AndroidWebViewController android) {
      return WebViewWidget.fromPlatformCreationParams(
        params: AndroidWebViewWidgetCreationParams(
          controller: android,
          displayWithHybridComposition: true,
        ),
      );
    }
    return WebViewWidget(controller: controller);
  }

  @override
  void dispose() {
    _disposed = true;
    _timeout?.cancel();
    unregisterPlayback(this);
    unawaited(
      controller
          .runJavaScript(
            'if(window.pauseMusic){window.pauseMusic();}if(window.player&&player.destroy){player.destroy();}document.body.innerHTML="";',
          )
          .catchError((Object _) {}),
    );
    super.dispose();
  }
}

String musicDocument(MusicLink link) {
  // All interpolated identifiers have passed a strict provider-specific parser.
  const head =
      '<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1"><style>html,body,#player{margin:0;padding:0;width:100%;height:100%;background:#000;overflow:hidden}iframe{border:0;width:100%;height:100%}</style></head><body><div id="player"></div>';
  const report =
      'function report(v){TamareeniMusic.postMessage(JSON.stringify(v));}';
  if (link.provider == 'spotify') {
    return '''$head<script>$report
window.onSpotifyIframeApiReady=function(api){api.createController(document.getElementById('player'),{uri:${jsonEncode(link.spotifyUri)},width:'100%',height:80},function(c){window.player=c;window.pauseMusic=function(){c.pause();};c.addListener('ready',function(){report({event:'ready'});});c.addListener('playback_update',function(e){report({event:'state',state:e.data.isPaused?2:1});});});};
</script><script src="https://open.spotify.com/embed/iframe-api/v1" async></script></body></html>''';
  }
  final options = jsonEncode({
    if (link.type == 'video') 'videoId': link.mediaId,
    'playerVars': {
      if (link.type == 'playlist') ...{
        'listType': 'playlist',
        'list': link.mediaId,
      },
      'origin': videoAppOrigin,
      'autoplay': 0,
      'controls': 1,
      'playsinline': 1,
      'fs': 0,
    },
  });
  return '''$head<script>$report
window.onYouTubeIframeAPIReady=function(){var options=$options;options.events={onReady:function(){window.pauseMusic=function(){player.pauseVideo();};report({event:'ready'});},onStateChange:function(e){report({event:'state',state:e.data});},onError:function(){report({event:'error'});}};window.player=new YT.Player('player',options);};
</script><script src="https://www.youtube.com/iframe_api"></script></body></html>''';
}
