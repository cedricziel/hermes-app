import 'package:material_ui/material_ui.dart';

import '../chat_data_part.dart';
import 'chat_data_part_frame.dart';

/// A facts part: a short list of label/value rows.
class ChatDataPartFactsView extends StatelessWidget {
  const ChatDataPartFactsView({super.key, required this.part});

  final ChatFactsPart part;

  @override
  Widget build(BuildContext context) {
    return ChatDataPartFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final row in part.rows)
            ChatDataPartFactRow(label: row.label, value: row.value),
        ],
      ),
    );
  }
}
