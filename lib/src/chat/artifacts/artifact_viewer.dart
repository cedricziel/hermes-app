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
import '../../files/widgets/safe_path_text.dart' show wellFormedText;
import '../../theme/app_icons.dart';
import '../../widgets/adaptive_segmented_control.dart';
import '../../widgets/app_banner.dart';
import '../../widgets/app_markdown_theme.dart';
import '../../widgets/bounded_markdown.dart';
import '../../widgets/hermes_code_block.dart';
import '../../widgets/named_icon_button.dart';
import '../media/file_export.dart';
import '../report_chat_bug.dart';
import 'artifact_display.dart';
import 'artifact_index.dart';
import 'artifact_preview.dart';
import 'artifact_preview_host.dart';
import 'artifact_preview_policy.dart';
import 'artifact_telemetry.dart';

/// One artifact full screen: the title and kind, the versions of it the reply
/// holds, its source, and — where the platform has a sandboxed web view and the
/// artifact is a document — a live preview. Source is the default and the
/// preview only ever starts on request.
class ArtifactViewer extends StatefulWidget {
  const ArtifactViewer({
    super.key,
    required this.versions,
    required this.initialIndex,
    this.previewHostFactory,
    this.initiallyPreviewing = false,
  });

  /// Every version of one artifact, in document order.
  final List<Artifact> versions;

  final int initialIndex;

  /// Builds the preview host; the tests and the catalog pass a fake, so no
  /// engine is needed.
  final ArtifactPreviewHost Function()? previewHostFactory;

  /// Opens on Preview instead of Source. The catalog uses it to show the
  /// preview state; the app always opens on Source.
  final bool initiallyPreviewing;

  @override
  State<ArtifactViewer> createState() => _ArtifactViewerState();
}

class _ArtifactViewerState extends State<ArtifactViewer>
    with WidgetsBindingObserver {
  late int _index;
  var _preview = false;
  var _previewFailed = false;
  Uri? _blockedLink;
  ArtifactPreviewHost? _host;

  Artifact get _artifact => widget.versions[_index];

  bool get _canPreview =>
      supportsArtifactPreview(defaultTargetPlatform) &&
      isPreviewableArtifact(_artifact.kind);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _index = widget.initialIndex.clamp(0, widget.versions.length - 1);
    final previewing = widget.initiallyPreviewing && _canPreview;
    if (previewing) _startPreview();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final crumbs = artifactTelemetryOf(context).crumbs;
      if (previewing) {
        crumbs('artifact.preview_requested', {'kind': _artifact.kind.name});
      } else {
        crumbs('artifact.source_opened', {'kind': _artifact.kind.name});
      }
    });
  }

  /// Leaving the app unloads the preview: its page is not kept while the app
  /// is in the background, and the user asks for it again. `inactive` alone —
  /// a window losing focus, the notification shade — is not leaving.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    const left = {
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.detached,
    };
    if (!left.contains(state) || _host == null) return;
    setState(_stopPreview);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _host?.dispose();
    _host = null;
    super.dispose();
  }

  /// Stops the page now: the host is unloaded and cleared here, not on the
  /// next frame, because while the app is in the background there is no frame.
  void _stopPreview() {
    _host?.dispose();
    _host = null;
    _preview = false;
    _previewFailed = false;
    _blockedLink = null;
  }

  bool _startPreview() {
    if (_host != null) return true;
    try {
      _host = (widget.previewHostFactory ?? WebViewArtifactPreviewHost.new)();
    } on Object catch (error, stack) {
      reportChatBug(error, stack, 'artifact.preview.create');
      _host = null;
      _preview = false;
      _previewFailed = true;
      return false;
    }
    _preview = true;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final artifact = _artifact;
    final l10n = context.l10n;
    final locked = _appLocked(context);
    if (locked && _preview) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_preview) return;
        setState(_stopPreview);
      });
    }
    final canPreview = _canPreview;
    return Scaffold(
      appBar: AppBar(
        leading: NamedIconButton(
          label: l10n.chatArtifactViewerClose,
          icon: AppIcons.close,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(
          wellFormedText(artifactDisplayTitle(context, artifact)),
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
            if (canPreview) _modeBar(context) else _unavailableNote(context),
            if (!locked && _preview && canPreview) _previewNote(context),
            if (_previewFailed || _blockedLink != null) _notice(context),
            Expanded(child: locked ? _source(context) : _content(context)),
          ],
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final host = _host;
    if (!_preview || !_canPreview || host == null) return _source(context);
    final artifact = _artifact;
    return ArtifactPreview(
      key: ValueKey('artifact-preview-${artifact.body.hashCode}'),
      document: sandboxedArtifactDocument(artifact.body, kind: artifact.kind),
      host: host,
      onOpenLink: _offerLink,
      onFailed: _previewDidFail,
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
        _stopPreview();
      });

  Widget _modeBar(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: AdaptiveSegmentedControl<bool>(
        value: _preview,
        segments: {
          false: l10n.chatArtifactSource,
          true: l10n.chatArtifactPreview,
        },
        semanticLabel: l10n.chatArtifactPreviewAndSource,
        onChanged: (preview) {
          if (preview == _preview) return;
          setState(() {
            if (!preview) {
              _stopPreview();
              return;
            }
            _previewFailed = false;
            _blockedLink = null;
            _startPreview();
          });
          if (preview && _preview) {
            artifactTelemetryOf(context).crumbs('artifact.preview_requested', {
              'kind': _artifact.kind.name,
            });
          }
        },
      ),
    );
  }

  Widget _previewNote(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Text(
        context.l10n.chatArtifactPreviewNote,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: scheme.onSurfaceVariant),
      ),
    );
  }

  Widget _unavailableNote(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final reason = supportsArtifactPreview(defaultTargetPlatform)
        ? l10n.chatArtifactPreviewUnsupportedKind
        : l10n.chatArtifactPreviewUnavailable;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        reason,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: scheme.onSurfaceVariant),
      ),
    );
  }

  Widget _notice(BuildContext context) {
    final l10n = context.l10n;
    final link = _blockedLink;
    if (link != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: AppBanner(
          tone: AppBannerTone.neutral,
          title: l10n.chatArtifactPreviewLinkBlocked,
          detail: link.host.isEmpty ? '' : link.host,
          action: TextButton(
            onPressed: () => _openLink(link),
            child: Text(l10n.chatArtifactPreviewOpenLink),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: AppBanner(
        tone: AppBannerTone.error,
        title: l10n.chatArtifactPreviewFailed,
        action: TextButton(
          onPressed: () => setState(() {
            _previewFailed = false;
            if (_startPreview()) {
              artifactTelemetryOf(context).crumbs(
                'artifact.preview_requested',
                {'kind': _artifact.kind.name},
              );
            }
          }),
          child: Text(l10n.chatArtifactPreviewRetry),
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
          name: _codeLanguage(artifact),
          codes: artifact.body,
          highlightCode: budget.admit(artifact.body),
          style: style,
          scalesItsOwnText: true,
        ),
      ),
    );
  }

  String _codeLanguage(Artifact artifact) {
    if (artifact.language.isNotEmpty) return artifact.language;
    return switch (artifact.kind) {
      ArtifactKind.html => 'html',
      ArtifactKind.svg => 'svg',
      ArtifactKind.code => '',
    };
  }

  void _previewDidFail() {
    if (!mounted) return;
    artifactTelemetryOf(context).events('artifact.preview.failed', {
      'reason': 'load_error',
      'kind': _artifact.kind.name,
    });
    setState(() {
      _host?.dispose();
      _host = null;
      _preview = false;
      _previewFailed = true;
      _blockedLink = null;
    });
  }

  /// The engine already refused the navigation, so the page is intact: the
  /// banner offers the browser and the preview stays where it is.
  void _offerLink(Uri uri) {
    if (!mounted) return;
    setState(() => _blockedLink = uri);
  }

  Future<void> _openLink(Uri uri) async {
    setState(() => _blockedLink = null);
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Object catch (error, stack) {
      reportChatBug(error, stack, 'artifact.preview.open_link');
    }
  }

  bool get _canShare =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.android;

  bool _appLocked(BuildContext context) {
    try {
      return Provider.of<AppLockController>(context, listen: true).covered;
    } on ProviderNotFoundException {
      return false;
    }
  }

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
    final telemetry = artifactTelemetryOf(context);
    final l10n = context.l10n;
    File? temp;
    try {
      temp = await _stage(artifact);
      final saved = await FileExport().saveCopy(
        artifactFileName(artifact),
        temp,
      );
      if (saved) {
        telemetry.events('artifact.saved', {
          'kind': artifact.kind.name,
          'how': 'save',
        });
      }
    } on Object catch (error, stack) {
      reportChatBug(error, stack, 'artifact.save_failed');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.chatArtifactSaveFailed)));
      }
    } finally {
      temp?.delete().ignore();
    }
  }

  Future<void> _share() async {
    final artifact = _artifact;
    final telemetry = artifactTelemetryOf(context);
    File? temp;
    try {
      temp = await _stage(artifact);
      final result = await SharePlus.instance.share(
        ShareParams(
          files: [XFile(temp.path)],
          subject: artifactFileName(artifact),
        ),
      );
      if (result.status != ShareResultStatus.dismissed) {
        telemetry.events('artifact.saved', {
          'kind': artifact.kind.name,
          'how': 'share',
        });
      }
    } on Object catch (error, stack) {
      reportChatBug(error, stack, 'artifact.share_failed');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.chatArtifactSaveFailed)),
        );
      }
    } finally {
      temp?.delete().ignore();
    }
  }

  /// Writes the artifact to a temp file whose name and extension come from the
  /// artifact alone; the caller deletes it as soon as the sheet returns.
  Future<File> _stage(Artifact artifact) async {
    final directory = await getTemporaryDirectory();
    final file = File(
      '${directory.path}${Platform.pathSeparator}${artifactFileName(artifact)}',
    );
    return file.writeAsString(artifact.body, flush: true);
  }
}
