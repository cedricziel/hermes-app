import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../widgets/adaptive_dialog.dart';
import '../chat_branch_family.dart';

/// Asks whether to take back the turns after an earlier prompt so it can be
/// changed. The body names how many turns are dropped, as a count only, and
/// says that files are not restored; Cancel is the default. True only when the
/// user confirmed.
Future<bool> confirmPromptEdit(BuildContext context, PromptEditPlan plan) {
  final l10n = context.l10n;
  return showDestructiveConfirm(
    context,
    title: l10n.chatPromptEditTitle,
    message: l10n.chatPromptEditMessage(plan.droppedTurns),
    confirmLabel: l10n.chatPromptEditConfirm,
    cancelLabel: l10n.widgetsCancel,
  );
}
