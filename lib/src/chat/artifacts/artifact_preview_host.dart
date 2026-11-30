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
  /// and a link the user tapped that the preview must not follow. A failure to
  /// set up or load is reported through [onFailed].
  Future<void> load(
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
  Future<void> load(
    String document, {
    required VoidCallback onReady,
    required VoidCallback onFailed,
    required ValueChanged<Uri> onExternalLink,
  }) async {
    try {
      await _controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await _controller.setNavigationDelegate(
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
      );
      await _controller.loadHtmlString(document);
    } on Object catch (error, stack) {
      reportChatBug(error, stack, 'artifact.preview.load');
      onFailed();
    }
  }

  @override
  void dispose() {
    _teardown().ignore();
  }

  Future<void> _teardown() async {
    // A non-empty document: the controller asserts on an empty string. Loading
    // it stops the artifact's scripts and timers before the store is cleared.
    await _attempt(
      () => _controller.loadHtmlString('<!DOCTYPE html><html></html>'),
    );
    // Each clear on its own, so one failure cannot skip the others.
    await _attempt(_controller.clearCache);
    await _attempt(_controller.clearLocalStorage);
    await _attempt(WebViewCookieManager().clearCookies);
  }

  Future<void> _attempt(Future<Object?> Function() run) async {
    try {
      await run();
    } on Object catch (error, stack) {
      reportChatBug(error, stack, 'artifact.preview.teardown');
    }
  }
}
