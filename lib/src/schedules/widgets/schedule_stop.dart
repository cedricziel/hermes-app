import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../theme/app_icons.dart';
import '../../theme/platform_chrome.dart';
import '../../widgets/adaptive_dialog.dart';
import '../../widgets/dialog_presentation.dart';
import '../../widgets/grouped_list.dart';

/// What the detail knows about a job's live run.
enum StopRunState {
  /// A run is going and can be stopped.
  live,

  /// The cancel was sent and its answer is awaited.
  stopping,
}

/// The detail's Stop row: a live run can be stopped, and a sent cancel waits
/// for the server. The detail draws no row at all while nothing is running.
///
/// [error] is a line under the row, such as a stop whose answer was lost.
class ScheduleStopRow extends StatelessWidget {
  const ScheduleStopRow({
    super.key,
    required this.state,
    required this.onStop,
    this.error,
  });

  final StopRunState state;
  final VoidCallback onStop;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final stopping = state == StopRunState.stopping;
    return GroupedRow(
      key: const Key('job-stop-run'),
      leading: const AppIcon(AppIcons.stop),
      title: stopping ? l10n.schedulesStopRunStopping : l10n.schedulesStopRun,
      subtitle: stopping
          ? l10n.schedulesStopRunWaiting
          : l10n.schedulesStopRunLive,
      error: error,
      trailing: stopping
          ? const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
            )
          : null,
      chevron: false,
      enabled: !stopping,
      onTap: onStop,
    );
  }
}

/// The question before a run is stopped: Cancel is the safe answer and the
/// stop is never filled.
class StopRunDialog extends StatelessWidget {
  const StopRunDialog({
    super.key,
    required this.title,
    required this.message,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.onCancel,
    required this.onConfirm,
  });

  final String title;
  final String message;
  final String cancelLabel;
  final String confirmLabel;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) => AppAlertDialog(
    scrollable: true,
    title: Text(title),
    content: Text(message),
    actions: [
      AppDialogAction(
        isDefault: platformChromeOf(context).isApple,
        onPressed: onCancel,
        child: Text(cancelLabel),
      ),
      AppDialogAction(
        isDestructive: true,
        onPressed: onConfirm,
        child: Text(confirmLabel),
      ),
    ],
  );
}

/// Asks before stopping the live run of [jobTitle]. Answers true only when
/// the person chose to stop it; a dismissal sends nothing.
Future<bool> confirmStopRun(BuildContext context, String jobTitle) async {
  final l10n = context.l10n;
  final confirmed = await showAppDialog<bool>(
    context: context,
    builder: (dialog) => StopRunDialog(
      title: l10n.schedulesStopRunConfirmTitle,
      message: l10n.schedulesStopRunConfirmMessage(jobTitle),
      cancelLabel: l10n.schedulesStopRunKeepRunning,
      confirmLabel: l10n.schedulesStopRun,
      onCancel: () => Navigator.pop(dialog, false),
      onConfirm: () => Navigator.pop(dialog, true),
    ),
  );
  return confirmed ?? false;
}
