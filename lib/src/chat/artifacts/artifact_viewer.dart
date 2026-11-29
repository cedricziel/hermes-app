import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../l10n/l10n.dart';
import '../../theme/app_icons.dart';
import '../../widgets/app_markdown_theme.dart';
import '../../widgets/bounded_markdown.dart';
import '../../widgets/hermes_code_block.dart';
import '../media/file_export.dart';
import 'artifact_display.dart';
import 'artifact_index.dart';
import 'artifact_telemetry.dart';

/// One artifact's source, full screen: the title and kind, the versions of it
/// the reply holds, and Copy, Save and Share. The text is shown as source and
/// nothing else — nothing here executes or fetches an artifact.
class ArtifactViewer extends StatefulWidget {
  const ArtifactViewer({
    super.key,
    required this.versions,
    required this.initialIndex,
  });

  /// Every version of one artifact, in document order.
  final List<Artifact> versions;

  final int initialIndex;

  @override
  State<ArtifactViewer> createState() => _ArtifactViewerState();
}

class _ArtifactViewerState extends State<ArtifactViewer> {
  late int _index;
  File? _temp;

  Artifact get _artifact => widget.versions[_index];

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.versions.length - 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      artifactTelemetryOf(context)
          .crumbs('artifact.source_opened', {'kind': _artifact.kind.name});
    });
  }

  @override
  void dispose() {
    final temp = _temp;
    if (temp != null) {
      try {
        temp.delete().ignore();
      } on Object {
        // A temp file is best effort.
      }
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final artifact = _artifact;
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: l10n.artifactViewerClose,
          icon: const AppIcon(AppIcons.close),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(
          artifactDisplayTitle(context, artifact),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: l10n.artifactViewerCopy,
            icon: const AppIcon(AppIcons.copy),
            onPressed: _copy,
          ),
          IconButton(
            tooltip: l10n.artifactViewerSave,
            icon: const AppIcon(AppIcons.download),
            onPressed: _save,
          ),
          if (_canShare)
            IconButton(
              tooltip: l10n.artifactViewerShare,
              icon: const AppIcon(AppIcons.attach),
              onPressed: _share,
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (widget.versions.length > 1) _versionBar(context),
            Expanded(child: _source(context)),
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
          IconButton(
            tooltip: l10n.artifactViewerPrevious,
            icon: const AppIcon(AppIcons.chevronLeft),
            onPressed: _index > 0 ? () => setState(() => _index--) : null,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              l10n.artifactViewerVersion(_index + 1, widget.versions.length),
            ),
          ),
          IconButton(
            tooltip: l10n.artifactViewerNext,
            icon: const AppIcon(AppIcons.chevronRight),
            onPressed: _index < widget.versions.length - 1
                ? () => setState(() => _index++)
                : null,
          ),
        ],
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

  bool get _canShare =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.android;

  void _copy() {
    final l10n = context.l10n;
    final telemetry = artifactTelemetryOf(context);
    Clipboard.setData(ClipboardData(text: _artifact.body));
    telemetry.events('artifact.copied', {'kind': _artifact.kind.name});
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l10n.artifactViewerCopied)));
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
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.artifactSaveFailed)));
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
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.artifactSaveFailed)));
    }
  }
}
