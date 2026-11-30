import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../models/model_provider_option.dart';
import '../../models/widgets/model_picker.dart';
import '../kanban_errors.dart';
import '../kanban_models.dart';

/// Asks for [task]'s model and effort and sends the pick through the caller's
/// callbacks: a listed pick, with null for the profile default, to [onChoice],
/// or a typed name to [onName]. Nothing is sent when the user changes none.
///
/// A server that lists no models falls back to a typed name, as the task panel
/// always has.
Future<void> pickKanbanTaskModel(
  BuildContext context, {
  required KanbanTask task,
  required Future<ModelOptions> Function() loadOptions,
  required Future<void> Function(ModelChoice? choice) onChoice,
  required Future<void> Function(String name) onName,
}) async {
  final options = await loadOptions();
  if (!context.mounted) return;
  if (options.providers.isEmpty) {
    final name = await askKanbanText(
      context,
      title: context.l10n.kanbanTaskModel,
      hint: context.l10n.kanbanTaskModelHint,
      initial: task.modelOverride,
      confirm: context.l10n.kanbanSaveAction,
    );
    if (name == null) return;
    if (!context.mounted) return;
    await onName(name);
    return;
  }
  final model = task.modelOverride;
  var picked = model == null
      ? null
      : ModelChoice(
          task.providerOverride ?? '',
          model,
          effort: task.reasoningEffort,
        );
  var touched = false;
  await showModelPicker(
    context,
    options: options,
    selected: picked,
    onChanged: (choice) {
      picked = choice;
      touched = true;
    },
    onUseDefault: () {
      picked = null;
      touched = true;
    },
  );
  if (touched && context.mounted) await onChoice(picked);
}
