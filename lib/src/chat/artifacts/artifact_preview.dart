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
    required this.onOpenLink,
    required this.onFailed,
    this.hostFactory,
    this.loadTimeout = const Duration(seconds: 10),
  });

  /// The sandboxed document, not the artifact's own text.
  final String document;

  /// A link the user tapped: the viewer offers the browser, never navigation.
  final ValueChanged<Uri> onOpenLink;

  /// The preview could not be shown; the viewer falls back to Source.
  final VoidCallback onFailed;

  /// Builds the host; the tests pass a fake, so no engine is needed.
  final ArtifactPreviewHost Function()? hostFactory;

  /// After this long without a page finish, the preview counts as failed.
  final Duration loadTimeout;

  @override
  State<ArtifactPreview> createState() => _ArtifactPreviewState();
}

class _ArtifactPreviewState extends State<ArtifactPreview> {
  late final ArtifactPreviewHost _host;
  Timer? _timeout;
  var _ready = false;
  var _reported = false;

  @override
  void initState() {
    super.initState();
    _host = (widget.hostFactory ?? WebViewArtifactPreviewHost.new)();
    _timeout = Timer(widget.loadTimeout, _fail);
    _host.load(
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
    _host.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        _host.build(),
        if (!_ready) const Center(child: CircularProgressIndicator.adaptive()),
      ],
    );
  }
}
