import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../../files/widgets/safe_path_text.dart' show wellFormedText;
import '../../../theme/app_icons.dart';
import '../../../theme/hermes_theme.dart';
import '../../../widgets/busy_bar.dart';
import '../chat_data_part.dart';
import 'chat_data_part_frame.dart';

/// A progress part: a labelled bar and the steps that were reported.
class ChatDataPartProgressView extends StatelessWidget {
  const ChatDataPartProgressView({super.key, required this.part});

  final ChatProgressPart part;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final percent = part.percent;
    return ChatDataPartFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (part.label.isNotEmpty)
            Text(
              wellFormedText(part.label),
              style: theme.textTheme.bodyMedium!.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          if (percent != null)
            Padding(
              padding: EdgeInsets.only(top: part.label.isEmpty ? 0 : 8),
              child: Row(
                children: [
                  Expanded(
                    child: ExcludeSemantics(
                      child: BusyBar(
                        value: part.fraction,
                        minHeight: 4,
                        backgroundColor: theme.colorScheme.outlineVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    l10n.chatDataPartProgressPercent(percent.round()),
                    style: chatDataPartCaption(context).copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          if (part.steps.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(
                top: part.label.isEmpty && percent == null ? 0 : 8,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [for (final step in part.steps) _StepRow(step: step)],
              ),
            ),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.step});

  final ChatDataStep step;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final subtle = context.hermesColors.subtleText;
    final (icon, colour, state) = switch (step.state) {
      ChatDataStepState.done => (
        AppIcons.checkCircleFilled,
        context.hermesColors.success,
        l10n.chatDataPartStepDone,
      ),
      ChatDataStepState.active => (
        AppIcons.radioOn,
        theme.colorScheme.primary,
        l10n.chatDataPartStepActive,
      ),
      ChatDataStepState.pending => (
        AppIcons.radioOff,
        subtle,
        l10n.chatDataPartStepPending,
      ),
    };
    return Semantics(
      container: true,
      label: '${wellFormedText(step.label)}, $state',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: AppIcon(icon, size: 16, color: colour),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  wellFormedText(step.label),
                  style: theme.textTheme.bodySmall!.copyWith(
                    color: step.state == ChatDataStepState.pending
                        ? subtle
                        : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
