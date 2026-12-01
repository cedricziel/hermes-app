import 'package:material_ui/material_ui.dart';

import '../../../../files/widgets/safe_path_text.dart' show wellFormedText;
import '../../../../../l10n/l10n.dart';
import '../../../../theme/app_icons.dart';
import '../../../../theme/focus_ring.dart';
import '../../../../theme/hermes_theme.dart';
import '../../../artifacts/artifact_index.dart';
import '../../../artifacts/artifact_viewer.dart';
import '../mcp_content.dart';

/// The card of an HTML resource an MCP server returned: its title and kind,
/// and a tap that opens the existing artifact viewer on the source. The
/// sandboxed preview only starts inside the viewer, after an explicit Preview
/// tap; this card never loads or renders the page itself.
class McpAppCard extends StatelessWidget {
  const McpAppCard({super.key, required this.item});

  final McpAppItem item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final l10n = context.l10n;
    final title = wellFormedText(item.title ?? l10n.chatMcpAppUntitled);
    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      label: l10n.chatMcpAppSemantics(title),
      hint: l10n.chatMcpAppOpen,
      onTap: () => _open(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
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
                            l10n.chatMcpAppKind,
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

  Future<void> _open(BuildContext context) async {
    final title = item.title ?? context.l10n.chatMcpAppUntitled;
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => ArtifactViewer(
          versions: [
            Artifact(
              kind: ArtifactKind.html,
              language: 'html',
              // The resource's own text, byte for byte: Source and Save show
              // what the server sent.
              body: item.html,
              title: title,
              lineCount: _lineCount(item.html),
            ),
          ],
          initialIndex: 0,
        ),
      ),
    );
  }

  static int _lineCount(String body) {
    if (body.isEmpty) return 0;
    var lines = 1;
    for (var i = 0; i < body.length; i++) {
      if (body.codeUnitAt(i) == 0x0A) lines++;
    }
    return lines;
  }
}
