import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/l10n.dart';
import '../../../../files/widgets/safe_path_text.dart' show safePathText;
import '../../../../theme/app_icons.dart';
import '../../../../theme/hermes_theme.dart';
import '../../../report_chat_bug.dart';
import '../../widgets/chat_data_part_frame.dart';
import '../../../widgets/tool_value_view.dart'
    show ToolValueCopyButton, ToolValuePanel;
import '../mcp_content.dart' show mcpAddressText;

/// The card of an MCP resource the app cannot load here, such as one named by
/// a `ui://` address: it names the address, copies it on request, and says it
/// cannot be loaded. Nothing is fetched.
class McpResourceCard extends StatefulWidget {
  const McpResourceCard({super.key, required this.uri, this.mimeType = ''});

  final String uri;
  final String mimeType;

  @override
  State<McpResourceCard> createState() => _McpResourceCardState();
}

class _McpResourceCardState extends State<McpResourceCard> {
  var _copied = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: mcpAddressText(widget.uri)));
    } on Object catch (error, stack) {
      reportChatBug(error, stack, 'an MCP resource copy');
      return;
    }
    if (!mounted) return;
    setState(() => _copied = true);
    _timer?.cancel();
    _timer = Timer(ToolValuePanel.copiedFor, () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final caption = chatDataPartCaption(context);
    final mime = widget.mimeType.trim();
    final address = mcpAddressText(widget.uri);
    final note = address.isEmpty
        ? l10n.chatMcpResourceUnreadable
        : l10n.chatMcpResourceUnavailable;
    return ChatDataPartFrame(
      semanticsLabel: note,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (address.isNotEmpty)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppIcon(
                  AppIcons.hub,
                  size: 16,
                  color: context.hermesColors.subtleText,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    safePathText(address),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall?.copyWith(color: scheme.onSurface),
                  ),
                ),
              ],
            ),
          if (mime.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2, left: 24),
              child: Text(safePathText(mime), style: caption),
            ),
          const SizedBox(height: 4),
          Text(
            note,
            style: caption.copyWith(color: context.hermesColors.subtleText),
          ),
          // An address the app cannot read safely has no copy form either.
          if (address.isNotEmpty) ...[
            const SizedBox(height: 2),
            ToolValueCopyButton(
              label: l10n.chatMcpResourceCopy,
              copied: _copied,
              onPressed: _copy,
            ),
          ],
        ],
      ),
    );
  }
}
