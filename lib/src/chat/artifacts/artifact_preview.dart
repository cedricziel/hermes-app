import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'artifact_preview_host.dart';

/// One artifact rendered live, inside the sandbox its document carries. It
/// reports the first page finish as readiness, turns a main-frame failure into
/// [onFailed], and hands a tapped link to [onOpenLink] instead of following it.
class ArtifactPreview extends StatefulWidget {
  const ArtifactPreview({
    super.key,
    required this.document,
    required this.host,
    required this.onOpenLink,
    required this.onFailed,
    this.loadTimeout = const Duration(seconds: 10),
  });

  /// The sandboxed document, not the artifact's own text.
  final String document;

  /// A link the user tapped: the viewer offers the browser, never navigation.
  final ValueChanged<Uri> onOpenLink;

  /// The preview could not be shown; the viewer falls back to Source.
  final VoidCallback onFailed;

  /// The host this preview runs in. The viewer owns it, so it can unload the
  /// page the moment the app leaves the foreground instead of waiting for a
  /// frame that will not come.
  final ArtifactPreviewHost host;

  /// After this long without a page finish, the preview counts as failed.
  final Duration loadTimeout;

  @override
  State<ArtifactPreview> createState() => _ArtifactPreviewState();
}

class _ArtifactPreviewState extends State<ArtifactPreview> {
  Timer? _timeout;
  var _ready = false;
  var _reported = false;

  @override
  void initState() {
    super.initState();
    _timeout = Timer(widget.loadTimeout, _fail);
    widget.host.load(
      widget.document,
      onReady: () {
        _timeout?.cancel();
        if (!mounted) return;
        setState(() => _ready = true);
      },
      onFailed: _fail,
      onExternalLink: widget.onOpenLink,
    );
  }

  void _fail() {
    _timeout?.cancel();
    if (_reported) return;
    _reported = true;
    if (mounted) widget.onFailed();
  }

  @override
  void dispose() {
    _timeout?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.host.build(),
        if (!_ready) const Center(child: CircularProgressIndicator.adaptive()),
      ],
    );
  }
}
