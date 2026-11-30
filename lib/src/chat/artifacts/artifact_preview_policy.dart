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
  'https://cdn.tailwindcss.com',
];

/// Everything the preview itself may do, and nothing more: inline script and
/// style (a chart is script), images and media only from the artifact or an
/// allowed network, no frames, no forms, no base URL, no plugins.
final String kArtifactPreviewCsp =
    "default-src 'none'; "
    "script-src 'unsafe-inline' ${kArtifactPreviewNetworks.join(' ')}; "
    "style-src 'unsafe-inline' https://fonts.googleapis.com "
    '${kArtifactPreviewNetworks.join(' ')}; '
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

/// Whether this artifact is a document the preview can render. A block of
/// source is not: putting it in a page would execute any `<script>` in it.
bool isPreviewableArtifact(ArtifactKind kind) =>
    kind == ArtifactKind.html || kind == ArtifactKind.svg;

final _doctype = RegExp(r'<!doctype[^>]*>', caseSensitive: false);

/// The head an artifact preview starts with: the policy, a viewport, and the
/// page's own neutral styling.
final String _previewHead =
    '<meta http-equiv="Content-Security-Policy" content="$kArtifactPreviewCsp">'
    '<meta name="viewport" content="width=device-width, initial-scale=1">'
    '<style>html,body{margin:0;padding:16px;'
    'font:16px/1.5 system-ui,-apple-system,sans-serif;'
    'color:#18181b;background:#ffffff}</style>';

/// [body] as the preview loads it: the policy is the first thing in the
/// document, never found by searching for the artifact's own `<head>` — a
/// `<!-- <head> -->` comment or a `title="<head>"` attribute would otherwise
/// carry it somewhere it is not a policy at all.
///
/// An HTML document keeps its own `<!DOCTYPE>` first, so standards mode holds,
/// and the head goes straight after it; anything else is wrapped.
String sandboxedArtifactDocument(String body, {required ArtifactKind kind}) {
  if (kind != ArtifactKind.html) {
    return '<!DOCTYPE html><html><head>$_previewHead</head>'
        '<body>$body</body></html>';
  }
  // Only a doctype near the top is the document's own; one quoted deep in the
  // body is text, and putting the head there would leave the page unpoliced.
  final doctype = _doctype.firstMatch(
    body.length > 1024 ? body.substring(0, 1024) : body,
  );
  if (doctype != null) {
    return body.replaceRange(doctype.end, doctype.end, _previewHead);
  }
  return '$_previewHead$body';
}
