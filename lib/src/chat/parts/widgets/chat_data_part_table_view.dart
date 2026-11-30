import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../../files/widgets/safe_path_text.dart' show wellFormedText;
import '../../../theme/hermes_theme.dart';
import '../chat_data_part.dart';
import 'chat_data_part_frame.dart';

/// A table part: an optional header and rows of strings. The first
/// [pageSize] rows are drawn, a button adds the rest; a cell is cut to
/// [maxCellChars] so untrusted text cannot make layout take seconds, and the
/// whole table scrolls sideways with bounded columns.
class ChatDataPartTableView extends StatefulWidget {
  const ChatDataPartTableView({super.key, required this.part});

  final ChatTablePart part;

  /// Rows shown before Show more adds the rest.
  static const pageSize = 50;

  /// Characters a cell paints; the payload keeps all of it for a later
  /// detail view, but a 2,000-character cell is never measured.
  static const maxCellChars = 120;

  @override
  State<ChatDataPartTableView> createState() => _ChatDataPartTableViewState();
}

class _ChatDataPartTableViewState extends State<ChatDataPartTableView> {
  var _shown = ChatDataPartTableView.pageSize;

  static String cellText(String text) {
    final safe = wellFormedText(text);
    final characters = safe.characters;
    if (characters.length <= ChatDataPartTableView.maxCellChars) return safe;
    return '${characters.take(ChatDataPartTableView.maxCellChars)}…';
  }

  double _columnWidth(BuildContext context) =>
      (140 * MediaQuery.textScalerOf(context).scale(1)).clamp(96.0, 280.0);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final part = widget.part;
    final width = part.width;
    if (width == 0) return const SizedBox.shrink();
    final visible = math.min(_shown, part.rows.length);
    final more = math.min(
      ChatDataPartTableView.pageSize,
      part.rows.length - visible,
    );
    String cell(List<String> row, int index) =>
        index < row.length ? cellText(row[index]) : '';
    final header = theme.textTheme.labelSmall!.copyWith(
      fontWeight: FontWeight.w600,
      color: context.hermesColors.subtleText,
    );
    final body = theme.textTheme.bodySmall;
    TableRow rowOf(List<String> cells, {bool headerRow = false, int? length}) =>
        TableRow(
          children: [
            for (var i = 0; i < (length ?? width); i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                child: Text(
                  cell(cells, i),
                  style: headerRow ? header : body,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        );
    final columnWidth = _columnWidth(context);
    return ChatDataPartFrame(
      semanticsLabel: context.l10n.chatDataPartTableLabel(
        width,
        part.rows.length,
      ),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Table(
              columnWidths: {
                for (var i = 0; i < width; i++)
                  i: FixedColumnWidth(columnWidth),
              },
              border: TableBorder(
                horizontalInside: BorderSide(color: scheme.outlineVariant),
              ),
              children: [
                if (part.columns.isNotEmpty)
                  rowOf(part.columns, headerRow: true),
                for (final row in part.rows.take(visible)) rowOf(row),
              ],
            ),
          ),
          if (more > 0)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(
                  context.l10n.chatWidgetsRowsShowingRows(
                    visible,
                    part.rows.length,
                  ),
                  style: chatDataPartCaption(context),
                ),
                TextButton(
                  onPressed: () => setState(() => _shown = visible + more),
                  child: Text(context.l10n.chatWidgetsRowsShowMore(more)),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
