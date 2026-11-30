import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../files/widgets/safe_path_text.dart' show wellFormedText;
import '../../../theme/hermes_theme.dart';
import '../../../../l10n/l10n.dart';
import '../chat_data_part.dart';
import 'chat_data_part_frame.dart';

/// A table part: an optional header and rows of strings, scrolling sideways
/// when the columns do not fit.
class ChatDataPartTableView extends StatelessWidget {
  const ChatDataPartTableView({super.key, required this.part});

  final ChatTablePart part;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final columns = math.max(
      part.columns.length,
      part.rows.fold<int>(0, (widest, row) => math.max(widest, row.length)),
    );
    if (columns == 0) return const SizedBox.shrink();
    String cell(List<String> row, int index) =>
        index < row.length ? wellFormedText(row[index]) : '';
    final header = theme.textTheme.labelSmall!.copyWith(
      fontWeight: FontWeight.w600,
      color: context.hermesColors.subtleText,
    );
    final body = theme.textTheme.bodySmall;
    TableRow rowOf(List<String> cells, {bool headerRow = false, int? length}) =>
        TableRow(
          children: [
            for (var i = 0; i < (length ?? columns); i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                child: Text(
                  cell(cells, i),
                  style: headerRow ? header : body,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        );
    return ChatDataPartFrame(
      semanticsLabel: context.l10n.chatDataPartTableLabel(
        columns,
        part.rows.length,
      ),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          border: TableBorder(
            horizontalInside: BorderSide(color: scheme.outlineVariant),
          ),
          children: [
            if (part.columns.isNotEmpty) rowOf(part.columns, headerRow: true),
            for (final row in part.rows) rowOf(row),
          ],
        ),
      ),
    );
  }
}
