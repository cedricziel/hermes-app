import '../../files/widgets/safe_path_text.dart' show wellFormedText;

import 'package:material_ui/material_ui.dart';

import '../../widgets/disclosure_tile.dart';
import '../chat_session_state.dart';
import '../../../l10n/l10n.dart';

class SessionStatusCard extends StatelessWidget {
  const SessionStatusCard({
    super.key,
    required this.state,
    this.onDetails,
    this.onReopen,
    this.initiallyOpen = false,
  });
  final ChatSessionState state;
  final VoidCallback? onDetails;
  final VoidCallback? onReopen;
  final bool initiallyOpen;

  @override
  Widget build(BuildContext context) {
    if (!state.visible) return const SizedBox.shrink();
    final control = state.control;
    final l10n = context.l10n;
    final unavailable = l10n.chatWidgetsSessionStatusUnavailable;
    final summary = [
      if (state.reclaimedReason != null) l10n.chatWidgetsSessionStatusReclaimed,
      if (state.resume case final progress?)
        l10n.chatWidgetsSessionStatusRestoring(progress.phase, progress.status),
      if (control?.goal case final goal?)
        l10n.chatWidgetsSessionStatusGoalLine(
          '${goal['status'] ?? unavailable}',
        ),
      if (control?.loop case final loop?)
        l10n.chatWidgetsSessionStatusLoopLine(
          '${loop['status'] ?? unavailable}',
        ),
      if (control?.heartbeat case final heartbeat?)
        l10n.chatWidgetsSessionStatusHeartbeatLine(
          '${heartbeat['status'] ?? unavailable}',
        ),
      ...state.waits.values,
    ].join(' · ');
    return DisclosureTile(
      dense: true,
      initiallyExpanded: initiallyOpen,
      onExpansionChanged: (open) {
        if (open) onDetails?.call();
      },
      title: Text(
        wellFormedText(summary),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (state.reclaimedReason case final reason?)
                SelectableText(
                  reason.isEmpty
                      ? l10n.chatWidgetsSessionStatusOtherClient
                      : reason,
                ),
              if (state.resume case final progress?) ...[
                Text(
                  l10n.chatWidgetsSessionStatusProgress(
                    progress.phase,
                    progress.status,
                  ),
                ),
                if (progress.message case final message?)
                  SelectableText(message),
              ],
              if (control?.goal case final goal?)
                ..._section(
                  context,
                  l10n.chatWidgetsSessionStatusGoalTitle,
                  goal,
                  {
                    'title': l10n.chatWidgetsSessionStatusFieldObjective,
                    'status': l10n.chatWidgetsSessionStatusFieldStatus,
                    'turns_used': l10n.chatWidgetsSessionStatusFieldTurnsUsed,
                    'max_turns': l10n.chatWidgetsSessionStatusFieldMaxTurns,
                    'paused_reason':
                        l10n.chatWidgetsSessionStatusFieldPausedReason,
                    'last_verdict':
                        l10n.chatWidgetsSessionStatusFieldLastVerdict,
                    'last_reason': l10n.chatWidgetsSessionStatusFieldLastReason,
                  },
                ),
              if (control?.loop case final loop?)
                ..._section(
                  context,
                  l10n.chatWidgetsSessionStatusLoopTitle,
                  loop,
                  {
                    'prompt': l10n.chatWidgetsSessionStatusFieldPrompt,
                    'status': l10n.chatWidgetsSessionStatusFieldStatus,
                    'mode': l10n.chatWidgetsSessionStatusFieldMode,
                    'ticks_fired': l10n.chatWidgetsSessionStatusFieldTicksFired,
                    'max_ticks': l10n.chatWidgetsSessionStatusFieldMaxTicks,
                    'interval_seconds':
                        l10n.chatWidgetsSessionStatusFieldIntervalSeconds,
                    'next_due_at': l10n.chatWidgetsSessionStatusFieldNextDue,
                    'paused_reason':
                        l10n.chatWidgetsSessionStatusFieldPausedReason,
                    'last_stop_reason':
                        l10n.chatWidgetsSessionStatusFieldLastStopReason,
                  },
                ),
              if (control?.heartbeat case final heartbeat?)
                ..._section(
                  context,
                  l10n.chatWidgetsSessionStatusHeartbeatTitle,
                  heartbeat,
                  {
                    'prompt': l10n.chatWidgetsSessionStatusFieldPrompt,
                    'status': l10n.chatWidgetsSessionStatusFieldStatus,
                    'fire_count': l10n.chatWidgetsSessionStatusFieldFireCount,
                    'interval_seconds':
                        l10n.chatWidgetsSessionStatusFieldIntervalSeconds,
                  },
                ),
              for (final text in state.waits.values) SelectableText(text),
              if (onReopen != null &&
                  (state.reclaimedReason != null ||
                      state.resume?.status == 'failed'))
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: onReopen,
                    child: Text(l10n.chatWidgetsSessionStatusReopen),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _section(
    BuildContext context,
    String title,
    Map<String, Object?> values,
    Map<String, String> labels,
  ) => [
    Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
    for (final entry in labels.entries)
      if (values[entry.key] case final value?)
        SelectableText('${entry.value}: ${_value(context, entry.key, value)}'),
    const SizedBox(height: 8),
  ];

  String _value(BuildContext context, String key, Object value) {
    if (key == 'next_due_at' &&
        value is num &&
        value.isFinite &&
        value > 0 &&
        value < 8640000000) {
      final time = DateTime.fromMillisecondsSinceEpoch((value * 1000).round())
          .toLocal();
      final l10n = MaterialLocalizations.of(context);
      return '${l10n.formatShortDate(time)} ${l10n.formatTimeOfDay(TimeOfDay.fromDateTime(time))}';
    }
    return value.toString();
  }
}
