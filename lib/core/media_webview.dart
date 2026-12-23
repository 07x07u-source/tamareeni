import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

WebViewController mediaWebView() {
  if (WebViewPlatform.instance is WebKitWebViewPlatform) {
    return WebViewController.fromPlatformCreationParams(
      WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
      ),
    );
  }
  return WebViewController();
}
