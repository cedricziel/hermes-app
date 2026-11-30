import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../../l10n/l10n.dart';
import '../../../../files/widgets/safe_path_text.dart' show wellFormedText;
import '../../../../telemetry/breadcrumbs.dart';
import '../../../../theme/hermes_theme.dart';
import '../../../chat_models.dart';
import '../../../tool_image_loader.dart' show decodeWidthStep;
import '../../../widgets/tool_image_tile.dart';
import '../../../widgets/tool_value_view.dart';
import '../../../widgets/code_tool_body.dart'
    show CodeNote, CodeNoteTone, CodeNoteView;
import '../mcp_content.dart';
import '../mcp_content_ingress.dart';
import 'mcp_app_card.dart';
import 'mcp_resource_card.dart';

/// The results whose breadcrumb was already recorded, so a card remounted by
/// the chat list does not count the same result again.
final _recorded = Expando<bool>();

/// What one tool call's MCP result shows in its opened card: each text, image,
/// HTML app, JSON, unavailable resource and unknown item in order, the
/// omission note, and the error line a result that reported `isError` gets.
///
/// A plain model: it holds the parsed result and no controller. It records the
/// breadcrumb `chat.mcp.rendered` once per result with counts only.
class McpContentView extends StatefulWidget {
  const McpContentView({super.key, required this.result});

  final McpContentResult result;

  /// The body for [call], or null when its result is not an MCP one (or holds
  /// nothing at all), which leaves the card's own body in place.
  static Widget? of(ToolCall call) {
    final result = resolveMcpContent(call);
    return result == null || result.isEmpty
        ? null
        : McpContentView(result: result);
  }

  @override
  State<McpContentView> createState() => _McpContentViewState();
}

class _McpContentViewState extends State<McpContentView> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _record();
  }

  @override
  void didUpdateWidget(McpContentView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.result, widget.result)) _record();
  }

  void _record() {
    final result = widget.result;
    if (_recorded[result] ?? false) return;
    _recorded[result] = true;
    _crumbs()('chat.mcp.rendered', {
      'items': result.items.length,
      'omitted': result.omitted,
      'error': result.isError,
    });
  }

  Breadcrumbs _crumbs() {
    try {
      return context.read<Breadcrumbs>();
    } on ProviderNotFoundException {
      return Breadcrumbs.none;
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = widget.result;
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outline)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (result.isError)
            CodeNoteView(CodeNote(CodeNoteTone.error, l10n.chatMcpToolError)),
          for (final (index, item) in result.items.indexed) ...[
            if (index > 0) const SizedBox(height: 8),
            _item(context, item, index),
          ],
          if (result.omitted > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                l10n.chatMcpOmitted(result.omitted),
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: context.hermesColors.subtleText),
              ),
            ),
        ],
      ),
    );
  }

  Widget _item(BuildContext context, McpContentItem item, int index) {
    final l10n = context.l10n;
    return switch (item) {
      McpTextItem(:final text) => ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 220),
        child: SingleChildScrollView(
          child: SelectableText(
            wellFormedText(text),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ),
      McpImageItem() => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: _McpImage(
            item: item,
            name: l10n.chatWidgetsImageNumbered(
              index + 1,
              widget.result.items.length,
            ),
          ),
        ),
      ),
      McpAppItem() => McpAppCard(item: item),
      McpJsonItem(:final text) => ToolValuePanel(
        label: l10n.chatMcpJsonLabel,
        text: text,
        language: 'json',
      ),
      McpResourceItem(:final uri, :final mimeType) => McpResourceCard(
        uri: uri,
        mimeType: mimeType,
      ),
      McpUnsupportedItem(:final label) => CodeNoteView(
        CodeNote(
          CodeNoteTone.info,
          label.isEmpty
              ? l10n.chatMcpUnsupportedContent
              : l10n.chatMcpUnsupportedItem(wellFormedText(label)),
        ),
      ),
    };
  }
}

/// One MCP image, decoded while this widget is mounted: a collapsed card keeps
/// no bytes, and closing the card drops them again. The base64 itself comes
/// from the tool result, so the model does not hold a second copy of it.
class _McpImage extends StatefulWidget {
  const _McpImage({required this.item, required this.name});

  final McpImageItem item;
  final String name;

  @override
  State<_McpImage> createState() => _McpImageState();
}

class _McpImageState extends State<_McpImage> {
  Uint8List? _bytes;

  /// The provider the tile drew, so closing the card can drop its frames too.
  ImageProvider? _provider;

  @override
  void initState() {
    super.initState();
    _bytes = decodeMcpImage(widget.item.data);
  }

  @override
  void didUpdateWidget(_McpImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.item, widget.item)) return;
    _release();
    _bytes = decodeMcpImage(widget.item.data);
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  void _release() {
    final provider = _provider;
    _bytes = null;
    _provider = null;
    if (provider != null) {
      unawaited(provider.evict(cache: PaintingBinding.instance.imageCache));
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) {
      // Nothing to retry (the same bytes cannot decode), so this is a note
      // rather than the gallery's failed tile, which offers a tap.
      return Semantics(
        label: '${widget.name}. ${context.l10n.chatWidgetsImageCouldntLoad}',
        excludeSemantics: true,
        child: CodeNoteView(
          CodeNote(
            CodeNoteTone.warning,
            context.l10n.chatWidgetsImageCouldntLoad,
          ),
        ),
      );
    }
    return ToolImageTile(
      state: ToolImageState.loaded,
      name: widget.name,
      image: (width) {
        final provider = ResizeImage.resizeIfNeeded(
          decodeWidthStep(width),
          null,
          MemoryImage(bytes),
        );
        _provider = provider;
        return provider;
      },
    );
  }
}
