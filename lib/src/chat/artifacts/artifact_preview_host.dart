import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Runs one sandboxed document. The viewer owns an instance for as long as the
/// preview is on screen and throws it away after.
///
/// The interface exists so the preview's state machine is tested without a web
/// engine: the app's own host is a thin wrapper around `webview_flutter`, and
/// a fake host drives the tests.
abstract interface class ArtifactPreviewHost {
  /// The widget that shows the document.
  Widget build();

  /// Loads [document], reporting the first page finish, a main-frame failure,
  /// and a link the user tapped that the preview must not follow.
  void load(
    String document, {
    required VoidCallback onReady,
    required VoidCallback onFailed,
    required ValueChanged<Uri> onExternalLink,
  });

  /// Destroys the web view and clears the cookies, cache and local storage it
  /// used.
  void dispose();
}

/// The real host: an engine web view with no bridge, no file access and no
/// downloads, whose only navigation is refused after the first load.
final class WebViewArtifactPreviewHost implements ArtifactPreviewHost {
  WebViewArtifactPreviewHost();

  final _controller = WebViewController();
  var _loadingInitial = false;

  @override
  Widget build() => WebViewWidget(controller: _controller);

  @override
  void load(
    String document, {
    required VoidCallback onReady,
    required VoidCallback onFailed,
    required ValueChanged<Uri> onExternalLink,
  }) {
    _loadingInitial = true;
    _controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            _loadingInitial = false;
            onReady();
          },
          onNavigationRequest: (request) {
            if (_loadingInitial) return NavigationDecision.navigate;
            final uri = Uri.tryParse(request.url);
            if (uri != null &&
                (uri.scheme == 'http' || uri.scheme == 'https')) {
              onExternalLink(uri);
            }
            return NavigationDecision.prevent;
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame ?? true) {
              _loadingInitial = false;
              onFailed();
            }
          },
        ),
      )
      ..loadHtmlString(document);
  }

  @override
  void dispose() {
    _controller.clearCache().ignore();
    _controller.clearLocalStorage().ignore();
    WebViewCookieManager().clearCookies().ignore();
  }
}
