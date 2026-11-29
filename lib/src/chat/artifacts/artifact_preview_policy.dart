import 'package:flutter/foundation.dart';

import 'artifact_index.dart';

/// The networks an artifact preview may load scripts, styles, fonts or data
/// from, and nothing else. A page it writes can reach these and nowhere else —
/// not the Hermes server, not the machine it runs on.
const kArtifactPreviewNetworks = <String>[
  'https://cdn.jsdelivr.net',
  'https://unpkg.com',
  'https://esm.sh',
  'https://cdnjs.cloudflare.com',
];

/// Everything the preview itself may do, and nothing more: inline script and
/// style (a chart is script), images and media only from the artifact or an
/// allowed network, no frames, no forms, no base URL, no plugins.
final String kArtifactPreviewCsp =
    "default-src 'none'; "
    "script-src 'unsafe-inline' ${kArtifactPreviewNetworks.join(' ')}; "
    "style-src 'unsafe-inline' ${kArtifactPreviewNetworks.join(' ')}; "
    "img-src data: blob: ${kArtifactPreviewNetworks.join(' ')}; "
    'font-src data: https://fonts.gstatic.com; '
    'media-src data: blob:; '
    "connect-src ${kArtifactPreviewNetworks.join(' ')}; "
    "frame-src 'none'; object-src 'none'; form-action 'none'; "
    "base-uri 'none';";

/// Whether this platform has a web view the app can sandbox. Windows and Linux
/// have none in the plugin the app uses, so they show the source instead.
bool supportsArtifactPreview(TargetPlatform? platform) => switch (platform) {
  TargetPlatform.android || TargetPlatform.iOS || TargetPlatform.macOS => true,
  _ => false,
};

/// [body] wrapped in the document the preview loads: the policy first in the
/// head, then the artifact as written. A document with a head keeps it, one
/// with only `<html>` gains a head, and a fragment or an SVG is wrapped.
String sandboxedArtifactDocument(String body, {required ArtifactKind kind}) {
  final head =
      '<meta http-equiv="Content-Security-Policy" content="$kArtifactPreviewCsp">'
      '<meta name="viewport" content="width=device-width, initial-scale=1">'
      '<style>html,body{margin:0;padding:16px;'
      'font:16px/1.5 system-ui,-apple-system,sans-serif;'
      'color:#18181b;background:#ffffff}</style>';
  if (kind == ArtifactKind.html) {
    final lower = body.toLowerCase();
    final headAt = lower.indexOf('<head');
    if (headAt >= 0) {
      final close = body.indexOf('>', headAt);
      if (close > headAt) {
        return body.replaceRange(close + 1, close + 1, head);
      }
    }
    final htmlAt = lower.indexOf('<html');
    if (htmlAt >= 0) {
      final close = body.indexOf('>', htmlAt);
      if (close > htmlAt) {
        return body.replaceRange(close + 1, close + 1, '<head>$head</head>');
      }
    }
  }
  return '<!DOCTYPE html><html><head>$head</head><body>$body</body></html>';
}
