import 'package:material_ui/material_ui.dart';

import '../../files/widgets/safe_path_text.dart' show wellFormedText;
import '../../../l10n/l10n.dart';
import '../../theme/app_icons.dart';
import '../../theme/focus_ring.dart';
import '../../theme/hermes_theme.dart';
import 'artifact_display.dart';
import 'artifact_index.dart';
import 'artifact_telemetry.dart';
import 'artifact_viewer.dart';

/// A reply's artifact where its fenced block would be: the title, the kind and
/// the size, and a tap to open it. Never rendered content — the text is only
/// ever shown as source, in the viewer.
class ArtifactCard extends StatelessWidget {
  const ArtifactCard({
    super.key,
    required this.artifact,
    required this.versions,
  });

  final Artifact artifact;

  /// Every version of [artifact] in its reply, in document order.
  final List<Artifact> versions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final l10n = context.l10n;
    final title = wellFormedText(artifactDisplayTitle(context, artifact));
    final kind = artifactKindLabel(context, artifact.kind);
    final lines = l10n.chatArtifactCardLines(artifact.lineCount);
    final language = artifact.language;
    final meta = _showsLanguage(artifact)
        ? '$kind · ${language.toUpperCase()} · $lines'
        : '$kind · $lines';
    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      label: l10n.chatArtifactCardLabel(title, kind, lines),
      hint: l10n.chatArtifactCardOpen,
      onTap: () => _open(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Material(
          type: MaterialType.transparency,
          child: FocusRing(
            radius: kHermesRadius - 2,
            child: InkWell(
              borderRadius: BorderRadius.circular(kHermesRadius),
              onTap: () => _open(context),
              child: Ink(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(kHermesRadius),
                  border: Border.all(color: scheme.outlineVariant),
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
                ),
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    AppIcon(
                      AppIcons.artifact,
                      size: 20,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleSmall,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            meta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    AppIcon(
                      AppIcons.chevronRight,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Whether the fence's language adds anything to the kind: `htm`, `xhtml`
  /// and `xml` say nothing the card's kind label does not.
  static bool _showsLanguage(Artifact artifact) {
    final language = artifact.language;
    if (language.isEmpty) return false;
    const synonyms = {
      'html': {'html', 'htm', 'xhtml'},
      'svg': {'svg', 'xml'},
      'code': {'code'},
    };
    return !(synonyms[artifact.kind.name]?.contains(language) ?? false);
  }

  Future<void> _open(BuildContext context) async {
    artifactTelemetryOf(context)
        .crumbs('artifact.opened', {'kind': artifact.kind.name});
    final found = versions.indexOf(artifact);
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => ArtifactViewer(
          versions: versions,
          initialIndex: found < 0 ? 0 : found,
        ),
      ),
    );
  }
}
