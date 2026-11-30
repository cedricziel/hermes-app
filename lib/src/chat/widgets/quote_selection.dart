import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show SelectedContent;

import '../../../l10n/l10n.dart';
import '../../macos/menu_selection_area.dart';
import '../../theme/app_icons.dart';
import '../../theme/platform_chrome.dart';
import '../../widgets/named_icon_button.dart';

/// How much of a selection one Quote inserts, in UTF-16 code units that never
/// split a grapheme.
const int kQuoteSelectionMaxChars = 4000;

/// [selected] as a quoted Markdown block: every line led by `> `, then one
/// blank line. Null for a selection with nothing but whitespace.
///
/// The text itself is copied as it is, line for line, only capped at
/// [maxChars]; nothing in it is interpolated or rewritten. The cap never cuts
/// a surrogate pair, a combining sequence or a joined emoji, and CRLF line
/// endings become LF so the quote has one line ending.
String? quoteBlockFor(
  String selected, {
  int maxChars = kQuoteSelectionMaxChars,
}) {
  final text = _capAtGrapheme(selected, maxChars);
  if (text.trim().isEmpty) return null;
  final quoted = text
      .split(RegExp(r'\r\n|\r|\n'))
      .map((line) => '> $line')
      .join('\n');
  return '$quoted\n\n';
}

/// [text] cut to at most [maxChars] UTF-16 code units, on a grapheme cluster
/// boundary so no character is left half-written.
String _capAtGrapheme(String text, int maxChars) {
  if (text.length <= maxChars) return text;
  final buffer = StringBuffer();
  var length = 0;
  for (final cluster in text.characters) {
    if (length + cluster.length > maxChars) break;
    buffer.write(cluster);
    length += cluster.length;
  }
  return buffer.toString();
}

/// [items] with a Quote entry for [selectedText] appended, or [items] itself
/// when the selection is empty. The platform's own entries stay first, so
/// Copy leads.
List<ContextMenuButtonItem> quoteMenuItems(
  List<ContextMenuButtonItem> items, {
  required String? selectedText,
  required String label,
  required VoidCallback onQuote,
}) {
  if (selectedText == null || selectedText.trim().isEmpty) return items;
  return [...items, ContextMenuButtonItem(label: label, onPressed: onQuote)];
}

/// [value] with the quote of [selected] inserted at its cursor.
///
/// Everything the composer already holds stays: the text on both sides of the
/// cursor is kept exactly, and the quote lands between them with a blank line
/// around it. The returned selection sits after the inserted block. Null when
/// there is nothing to quote, in which case the composer is untouched.
TextEditingValue? insertQuoteIn(
  TextEditingValue value,
  String selected, {
  int maxChars = kQuoteSelectionMaxChars,
}) {
  final block = quoteBlockFor(selected, maxChars: maxChars);
  if (block == null) return null;
  final text = value.text;
  final cursor = value.selection.isValid
      ? value.selection.baseOffset.clamp(0, text.length)
      : text.length;
  final before = text.substring(0, cursor);
  final after = text.substring(cursor);
  final lead = before.isEmpty || before.endsWith('\n') ? '' : '\n\n';
  final insertion = '$lead$block';
  return TextEditingValue(
    text: '$before$insertion$after',
    selection: TextSelection.collapsed(offset: cursor + insertion.length),
    composing: TextRange.empty,
  );
}

/// Inserts the quote of [selected] into [controller] at its cursor and leaves
/// the cursor after it. Sends nothing and stores nothing.
void quoteIntoComposer(
  TextEditingController controller,
  String selected, {
  FocusNode? focusNode,
}) {
  final next = insertQuoteIn(controller.value, selected);
  if (next == null) return;
  controller.value = next;
  focusNode?.requestFocus();
}

/// An assistant message's text with selection, and Quote where the surface
/// has a composer ([onQuote] non-null).
///
/// A touch platform gets Quote in the selection toolbar. A desktop platform
/// gets a small floating button over the message while a selection is non-
/// empty, since its selection shows no toolbar by itself. With no [onQuote]
/// this is a plain [MenuSelectionArea]: no Quote is offered anywhere.
class QuotableSelection extends StatefulWidget {
  const QuotableSelection({super.key, required this.child, this.onQuote});

  final Widget child;

  /// Null on a surface with no composer: no Quote is offered.
  final ValueChanged<String>? onQuote;

  @override
  State<QuotableSelection> createState() => _QuotableSelectionState();
}

class _QuotableSelectionState extends State<QuotableSelection> {
  final _selectionKey = GlobalKey<SelectionAreaState>();
  String? _selected;

  bool get _hasText => (_selected?.trim().isNotEmpty ?? false);

  void _onSelectionChanged(SelectedContent? content) {
    final text = content?.plainText;
    final next = text == null || text.trim().isEmpty ? null : text;
    if (next == _selected) return;
    setState(() => _selected = next);
  }

  void _quote() {
    final text = _selected;
    final onQuote = widget.onQuote;
    if (text == null || onQuote == null) return;
    setState(() => _selected = null);
    _selectionKey.currentState?.selectableRegion.clearSelection();
    onQuote(text);
  }

  Widget _menu(BuildContext context, SelectableRegionState state) {
    final selected = _selected;
    final offers = widget.onQuote != null && selected != null;
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: state.contextMenuAnchors,
      buttonItems: quoteMenuItems(
        state.contextMenuButtonItems,
        selectedText: offers ? selected : null,
        label: context.l10n.chatWidgetsQuote,
        onQuote: () {
          state.hideToolbar();
          _quote();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onQuote == null) {
      return MenuSelectionArea(child: widget.child);
    }
    final desktop = !isTouchPlatform(context);
    return MenuSelectionArea(
      selectionKey: _selectionKey,
      onSelectionChanged: _onSelectionChanged,
      contextMenuBuilder: _menu,
      child: Stack(
        children: [
          widget.child,
          if (desktop && _hasText)
            Positioned(
              top: 0,
              right: 0,
              child: _QuoteButton(onPressed: _quote),
            ),
        ],
      ),
    );
  }
}

class _QuoteButton extends StatelessWidget {
  const _QuoteButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return NamedIconButton(
      label: context.l10n.chatWidgetsQuote,
      icon: AppIcons.quote,
      iconSize: 16,
      onPressed: onPressed,
      constraints: const BoxConstraints.tightFor(width: 32, height: 32),
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        backgroundColor: scheme.surfaceContainerHighest,
        minimumSize: const Size.square(32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}
