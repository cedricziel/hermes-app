import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../l10n/l10n.dart';
import '../../app_lock/app_lock_controller.dart';
import '../../theme/app_icons.dart';
import '../../widgets/adaptive_segmented_control.dart';
import '../../widgets/app_markdown_theme.dart';
import '../../widgets/bounded_markdown.dart';
import '../../widgets/hermes_code_block.dart';
import '../../widgets/named_icon_button.dart';
import '../media/file_export.dart';
import 'artifact_display.dart';
import 'artifact_index.dart';
import 'artifact_preview.dart';
import 'artifact_preview_host.dart';
import 'artifact_preview_policy.dart';
import 'artifact_telemetry.dart';

/// One artifact full screen: the title and kind, the versions of it the reply
/// holds, its source, and — where the platform has a sandboxed web view — a
/// live preview. The source is always available; the preview only on request.
class ArtifactViewer extends StatefulWidget {
  const ArtifactViewer({
    super.key,
    required this.versions,
    required this.initialIndex,
    this.previewHostFactory,
  });

  /// Every version of one artifact, in document order.
  final List<Artifact> versions;

  final int initialIndex;

  /// Builds the preview host; the tests pass a fake, so no engine is needed.
  final ArtifactPreviewHost Function()? previewHostFactory;

  @override
  State<ArtifactViewer> createState() => _ArtifactViewerState();
}

enum _Notice { previewFailed, linkBlocked }

class _ArtifactViewerState extends State<ArtifactViewer>
    with WidgetsBindingObserver {
  late int _index;
  File? _temp;
  var _preview = false;
  _Notice? _notice;
  Uri? _link;

  Artifact get _artifact => widget.versions[_index];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _index = widget.initialIndex.clamp(0, widget.versions.length - 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      artifactTelemetryOf(context)
          .crumbs('artifact.source_opened', {'kind': _artifact.kind.name});
    });
  }

  /// Leaving the app destroys the preview: a page that was on screen is not
  /// kept while the app is in the background, and the user asks for it again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return;
    if (!mounted || !_preview) return;
    setState(() {
      _preview = false;
      _notice = null;
      _link = null;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final temp = _temp;
    if (temp != null) temp.delete().ignore();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final artifact = _artifact;
    final l10n = context.l10n;
    final supported = supportsArtifactPreview(defaultTargetPlatform);
    final locked = _appLocked(context);
    if (locked && _preview) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_preview) return;
        setState(() {
          _preview = false;
          _notice = null;
          _link = null;
        });
      });
    }
    return Scaffold(
      appBar: AppBar(
        leading: NamedIconButton(
          label: l10n.chatArtifactViewerClose,
          icon: AppIcons.close,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(
          artifactDisplayTitle(context, artifact),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          NamedIconButton(
            label: l10n.chatArtifactViewerCopy,
            icon: AppIcons.copy,
            onPressed: _copy,
          ),
          NamedIconButton(
            label: l10n.chatArtifactViewerSave,
            icon: AppIcons.download,
            onPressed: _save,
          ),
          if (_canShare)
            NamedIconButton(
              label: l10n.chatArtifactViewerShare,
              icon: AppIcons.attach,
              onPressed: _share,
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (widget.versions.length > 1) _versionBar(context),
            if (supported)
              _modeBar(context, artifact)
            else
              _unavailableNote(context),
            if (_notice != null) _noticeBar(context),
            Expanded(
              child: _preview && supported && !locked
                  ? ArtifactPreview(
                      key: ValueKey('artifact-preview-${artifact.ordinal}'),
                      document: sandboxedArtifactDocument(
                        artifact.body,
                        kind: artifact.kind,
                      ),
                      hostFactory: widget.previewHostFactory,
                      onOpenLink: _offerLink,
                      onFailed: _previewFailed,
                    )
                  : _source(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _versionBar(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          NamedIconButton(
            label: l10n.chatArtifactViewerPrevious,
            icon: AppIcons.chevronLeft,
            onPressed: _index > 0 ? _showVersion(_index - 1) : null,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              l10n.chatArtifactViewerVersion(
                _index + 1,
                widget.versions.length,
              ),
            ),
          ),
          NamedIconButton(
            label: l10n.chatArtifactViewerNext,
            icon: AppIcons.chevronRight,
            onPressed: _index < widget.versions.length - 1
                ? _showVersion(_index + 1)
                : null,
          ),
        ],
      ),
    );
  }

  VoidCallback _showVersion(int index) =>
      () => setState(() {
        _index = index;
        _notice = null;
        _link = null;
      });

  Widget _modeBar(BuildContext context, Artifact artifact) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: AdaptiveSegmentedControl<bool>(
        value: _preview,
        segments: {
          false: l10n.chatArtifactSource,
          true: l10n.chatArtifactPreview,
        },
        semanticLabel: l10n.chatArtifactPreview,
        onChanged: (preview) {
          if (preview == _preview) return;
          setState(() {
            _preview = preview;
            _notice = null;
            _link = null;
          });
          if (preview) {
            artifactTelemetryOf(context).crumbs('artifact.preview_requested', {
              'kind': artifact.kind.name,
            });
          }
        },
      ),
    );
  }

  Widget _unavailableNote(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        context.l10n.chatArtifactPreviewUnavailable,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: scheme.onSurfaceVariant),
      ),
    );
  }

  Widget _noticeBar(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final link = _link;
    final message = _notice == _Notice.linkBlocked
        ? l10n.chatArtifactPreviewLinkBlocked
        : l10n.chatArtifactPreviewFailed;
    return Material(
      color: scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            if (link != null)
              TextButton(
                onPressed: () => _openLink(link),
                child: Text(l10n.chatArtifactPreviewOpenLink),
              )
            else if (_notice == _Notice.previewFailed)
              TextButton(
                onPressed: () => setState(() {
                  _notice = null;
                  _preview = true;
                }),
                child: Text(l10n.chatArtifactPreviewRetry),
              ),
          ],
        ),
      ),
    );
  }

  Widget _source(BuildContext context) {
    const config = GptMarkdownConfig();
    final style =
        (resolvedStyleSheet(context, config).codeBlock ??
                const CodeBlockStyle())
            .resolve(Theme.of(context).colorScheme);
    final budget = CodeHighlightBudget();
    final artifact = _artifact;
    return AppMarkdownTheme(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: HermesCodeBlock(
          name: artifact.language,
          codes: artifact.body,
          highlightCode: budget.admit(artifact.body),
          style: style,
          scalesItsOwnText: true,
        ),
      ),
    );
  }

  void _previewFailed() {
    final artifact = _artifact;
    artifactTelemetryOf(context).events('artifact.preview.failed', {
      'reason': 'load_error',
      'kind': artifact.kind.name,
    });
    if (!mounted) return;
    setState(() {
      _preview = false;
      _notice = _Notice.previewFailed;
    });
  }

  void _offerLink(Uri uri) {
    if (!mounted) return;
    setState(() {
      _link = uri;
      _notice = _Notice.linkBlocked;
    });
  }

  Future<void> _openLink(Uri uri) async {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  bool _appLocked(BuildContext context) {
    try {
      return Provider.of<AppLockController>(context, listen: true).covered;
    } on ProviderNotFoundException {
      return false;
    }
  }

  bool get _canShare =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.android;

  void _copy() {
    final l10n = context.l10n;
    final telemetry = artifactTelemetryOf(context);
    Clipboard.setData(ClipboardData(text: _artifact.body));
    telemetry.events('artifact.copied', {'kind': _artifact.kind.name});
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l10n.chatArtifactViewerCopied)));
  }

  Future<void> _save() async {
    final artifact = _artifact;
    final name = artifactFileName(artifact);
    final telemetry = artifactTelemetryOf(context);
    final l10n = context.l10n;
    try {
      final directory = await getTemporaryDirectory();
      final file = File('${directory.path}${Platform.pathSeparator}$name');
      await file.writeAsString(artifact.body, flush: true);
      _temp = file;
      final saved = await FileExport().saveCopy(name, file);
      if (saved) {
        telemetry.events('artifact.saved', {
          'kind': artifact.kind.name,
          'how': 'save',
        });
      }
    } on Exception {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.chatArtifactSaveFailed)));
    }
  }

  Future<void> _share() async {
    final artifact = _artifact;
    final name = artifactFileName(artifact);
    final telemetry = artifactTelemetryOf(context);
    try {
      final directory = await getTemporaryDirectory();
      final file = File('${directory.path}${Platform.pathSeparator}$name');
      await file.writeAsString(artifact.body, flush: true);
      _temp = file;
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)], subject: name),
      );
      telemetry.events('artifact.saved', {
        'kind': artifact.kind.name,
        'how': 'share',
      });
    } on Exception {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.chatArtifactSaveFailed)),
      );
    }
  }
}
