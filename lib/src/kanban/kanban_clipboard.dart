import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';

/// Puts [id] on the clipboard and says so. A clipboard the system refuses says
/// that instead; neither path throws into a caller that has awaited.
Future<void> copyKanbanTaskId(BuildContext context, String id) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await Clipboard.setData(ClipboardData(text: id));
  } on Object {
    if (context.mounted) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.kanbanSomethingWentWrong)),
      );
    }
    return;
  }
  if (!context.mounted) return;
  messenger.showSnackBar(SnackBar(content: Text(l10n.kanbanCardMenuIdCopied)));
}
