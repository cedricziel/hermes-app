import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../l10n/l10n.dart';
import '../../files/widgets/safe_path_text.dart' show wellFormedText;
import '../../theme/app_icons.dart';
import '../../widgets/app_markdown_theme.dart';
import '../../widgets/bounded_markdown.dart';
import '../../widgets/named_icon_button.dart';
import '../../widgets/hermes_code_block.dart';
import '../media/file_export.dart';
import '../report_chat_bug.dart';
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
  Widget build(BuildContext context) {
    final artifact = _artifact;
    final l10n = context.l10n;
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
          NamedIconButton(
            label: l10n.chatArtifactViewerPrevious,
            icon: AppIcons.chevronLeft,
            onPressed: _index > 0 ? () => setState(() => _index--) : null,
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
          name: artifact.language.isNotEmpty
              ? artifact.language
              : switch (artifact.kind) {
                  ArtifactKind.html => 'html',
                  ArtifactKind.svg => 'svg',
                  ArtifactKind.code => '',
                },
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
