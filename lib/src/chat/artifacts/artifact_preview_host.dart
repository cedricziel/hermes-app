import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../report_chat_bug.dart';

/// Runs one sandboxed document. The viewer owns an instance for as long as the
/// preview is on screen and tears it down after.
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

  /// Unloads the page and clears the cookies, cache and local storage it used.
  void dispose();
}

/// The real host: an engine web view with no bridge, no file access and no
/// downloads, which follows nothing after the document it was given.
///
/// `webview_flutter` has no destroy call, so teardown unloads the page (which
/// stops its scripts and timers) before the platform view is dropped and the
/// store is cleared.
final class WebViewArtifactPreviewHost implements ArtifactPreviewHost {
  WebViewArtifactPreviewHost();

  final _controller = WebViewController();

  @override
  Widget build() => WebViewWidget(controller: _controller);

  @override
  void load(
    String document, {
    required VoidCallback onReady,
    required VoidCallback onFailed,
    required ValueChanged<Uri> onExternalLink,
  }) {
    _controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) => onReady(),
          onNavigationRequest: (request) {
            // Never navigate: the document was loaded as content, so anything
            // that asks to move the page — a meta refresh, a script, a link —
            // leaves the sandbox and is refused. An http(s) destination is
            // offered to the browser instead.
            final uri = Uri.tryParse(request.url);
            if (uri != null &&
                (uri.scheme == 'http' || uri.scheme == 'https')) {
              onExternalLink(uri);
            }
            return NavigationDecision.prevent;
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame ?? false) onFailed();
          },
        ),
      )
      ..loadHtmlString(document);
  }

  @override
  void dispose() {
    _teardown().ignore();
  }

  Future<void> _teardown() async {
    try {
      await _controller.loadHtmlString('');
      await _controller.clearCache();
      await _controller.clearLocalStorage();
      await WebViewCookieManager().clearCookies();
    } on Object catch (error, stack) {
      // The page is gone with the widget either way; the failure is reported
      // rather than swallowed.
      reportChatBug(error, stack, 'artifact.preview.teardown');
    }
  }
}
