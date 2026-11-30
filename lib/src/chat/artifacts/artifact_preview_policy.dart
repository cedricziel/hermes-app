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

/// Where a doctype the document starts with ends, after a BOM, whitespace, an
/// XML prolog and leading comments; null when the document does not start
/// with one.
///
/// A linear scan, not a pattern: each comment may end at any later `-->`, so a
/// regex of alternatives backtracks exponentially on a document of many short
/// comments — and this runs on the UI isolate, before any frame.
int? doctypeEndOfDocumentStart(String body) {
  var i = body.startsWith('\uFEFF') ? 1 : 0;
  while (i < body.length) {
    final unit = body.codeUnitAt(i);
    if (unit == 0x20 ||
        unit == 0x09 ||
        unit == 0x0A ||
        unit == 0x0D ||
        unit == 0x0B ||
        unit == 0x0C ||
        unit == 0xA0) {
      i++;
      continue;
    }
    if (body.startsWith('<!--', i)) {
      final end = body.indexOf('-->', i + 4);
      if (end < 0) return null;
      i = end + 3;
      continue;
    }
    if (body.startsWith('<?', i)) {
      final end = body.indexOf('?>', i + 2);
      if (end < 0) return null;
      i = end + 2;
      continue;
    }
    break;
  }
  const doctype = '<!doctype';
  if (i + doctype.length > body.length) return null;
  if (body.substring(i, i + doctype.length).toLowerCase() != doctype) {
    return null;
  }
  final end = body.indexOf('>', i);
  return end < 0 ? null : end + 1;
}

/// The head an artifact preview starts with: the policy, a viewport, and the
/// page's own neutral styling.
final String _previewHead =
    '<meta http-equiv="Content-Security-Policy" content="$kArtifactPreviewCsp">'
    '<meta name="viewport" content="width=device-width, initial-scale=1">'
    '<style>html,body{margin:0;padding:16px;'
    'font:16px/1.5 system-ui,-apple-system,sans-serif;'
    'color:#18181b;background:#ffffff}</style>';

/// [body] as the preview loads it: the policy is the first thing in the
/// document. Nothing in the artifact is searched for a place to put it — a
/// `<!-- <head> -->` comment, a `title="<head>"` attribute or a
/// `var t = "<!DOCTYPE html>"` sample would carry it somewhere it is not a
/// policy at all, and the page would load with no policy.
///
/// The one exception is a doctype that the document actually starts with
/// (after a BOM and whitespace): the head goes straight after it, so standards
/// mode holds. Anything else is prefixed at position 0.
String sandboxedArtifactDocument(String body, {required ArtifactKind kind}) {
  if (kind != ArtifactKind.html) {
    return '<!DOCTYPE html><html><head>$_previewHead</head>'
        '<body>$body</body></html>';
  }
  final doctypeEnd = doctypeEndOfDocumentStart(body);
  if (doctypeEnd != null) {
    return body.replaceRange(doctypeEnd, doctypeEnd, _previewHead);
  }
  return '$_previewHead$body';
}
