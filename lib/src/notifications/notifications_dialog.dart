import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/l10n.dart';
import '../agent_messages/agent_message_watcher.dart'
    show agentMessagesSupported;
import '../live_activities/live_activities.dart';
import '../background/background_check_controller.dart';
import '../widgets/dialog_presentation.dart';
import 'background_check_section.dart';
import '../widgets/grouped_dialog.dart';
import '../widgets/grouped_list.dart';
import 'notification_settings.dart';
import 'system_notification_settings.dart';
import 'widgets/open_settings_button.dart';

/// [openSettings] opens the system's notification settings for the button
/// shown after the permission was denied, where the platform has any.
Future<void> showNotificationsDialog(
  BuildContext context, {
  OpenNotificationSettings openSettings = openSystemNotificationSettings,
}) {
  final settings = context.read<NotificationSettings>();
  LiveActivities? liveActivities;
  try {
    liveActivities = context.read<LiveActivities?>();
  } on ProviderNotFoundException {
    liveActivities = null;
  }
  BackgroundCheckController? checks;
  try {
    checks = context.read<BackgroundCheckController>();
  } on ProviderNotFoundException {
    checks = null;
  }
  if (checks != null) {
    checks.refresh();
  }
  return showAppDialog<void>(
    context: context,
    builder: (_) => ChangeNotifierProvider.value(
      value: settings,
      child: _NotificationsDialog(
        liveActivities: liveActivities,
        checks: checks,
        openSettings: openSettings,
      ),
    ),
  );
}

/// Whether a request notification shows its text and answers it with buttons:
/// not on Windows and Linux, which post plain notifications.
@visibleForTesting
bool answersFromNotification(TargetPlatform platform) =>
    platform != TargetPlatform.windows && platform != TargetPlatform.linux;

/// Whether a finished reply's notification has a Reply button: iPhone, iPad
/// and Mac.
@visibleForTesting
bool repliesFromNotification(TargetPlatform platform) =>
    platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;

class _NotificationsDialog extends StatelessWidget {
  const _NotificationsDialog({
    this.liveActivities,
    this.checks,
    required this.openSettings,
  });
  final BackgroundCheckController? checks;
  final OpenNotificationSettings openSettings;

  /// Null where there are no Live Activities, which hides their switch.
  final LiveActivities? liveActivities;

  @override
  Widget build(BuildContext context) => checks == null
      ? _build(context)
      : ListenableBuilder(
          listenable: checks!,
          builder: (context, _) => _build(context),
        );

  Widget _build(BuildContext context) {
    final settings = context.watch<NotificationSettings>();
    final platform = Theme.of(context).platform;
    final denied =
        settings.enabled &&
        (checks?.permission == false ||
            (checks?.permission == null && settings.permissionDenied));
    return GroupedDialog(
      title: 'Notifications',
      children: [
        GroupedSection(
          footer: answersFromNotification(platform)
              ? 'When a reply finishes or Hermes needs you, while the app is '
                    'not in front. Replies show a preview. Approvals and '
                    'questions show the command or the question and can be '
                    'answered from the notification; the text stays hidden on '
                    'a locked screen when the system hides previews there.'
                    '${repliesFromNotification(platform) ? ' ${context.l10n.notificationsReplyFootnote}' : ''}'
              : 'When a reply finishes or Hermes needs you, while the app is '
                    'not in front. Replies show a preview. Approvals and '
                    'questions only say that Hermes needs you; open the app '
                    'to answer.',
          children: [
            GroupedSwitchRow(
              key: const Key('notify-me'),
              title: 'Notify me',
              warning: denied ? context.l10n.notificationsDeniedWarning : null,
              value: settings.enabled,
              onChanged: (value) => settings.setEnabled(value),
            ),
            if (denied && canOpenNotificationSettings(platform))
              OpenSettingsButton(onPressed: openSettings),
          ],
        ),
        GroupedSection(
          footer:
              'When a scheduled task finishes or fails, while the app is open. '
              'Mute single tasks from their page.',
          children: [
            GroupedSwitchRow(
              key: const Key('schedule-alerts'),
              title: 'Scheduled tasks',
              value: settings.scheduleAlerts,
              onChanged: settings.enabled
                  ? (value) => settings.setScheduleAlerts(value)
                  : null,
            ),
          ],
        ),
        if (agentMessagesSupported(platform))
          GroupedSection(
            footer:
                'When a Hermes profile starts a chat for you, while the app is '
                '${platform == TargetPlatform.android || platform == TargetPlatform.iOS ? 'open or when the system lets it check in the background' : 'open'}. '
                'The text stays hidden while App Lock is on.',
            children: [
              GroupedSwitchRow(
                key: const Key('agent-messages'),
                title: 'Messages from Hermes',
                value: settings.agentMessages,
                onChanged: settings.enabled
                    ? (value) => settings.setAgentMessages(value)
                    : null,
              ),
            ],
          ),
        if (liveActivities case final activities?)
          GroupedSection(
            footer:
                'Follow reply progress on the Lock Screen and in the Dynamic '
                'Island. Completed replies include a short preview, subject '
                'to iOS privacy settings and App Lock.',
            children: [
              ValueListenableBuilder<bool?>(
                valueListenable: activities.systemAllowed,
                builder: (context, allowed, _) => GroupedSwitchRow(
                  key: const Key('live-activities'),
                  title: 'Live Activities',
                  warning: allowed == false
                      ? 'Turn on Live Activities for Pocketwing in system '
                            'settings.'
                      : null,
                  value: settings.liveActivities,
                  onChanged: (value) => settings.setLiveActivities(value),
                ),
              ),
            ],
          ),
        if (checks case final current?)
          ListenableBuilder(
            listenable: current,
            builder: (context, _) => BackgroundCheckSection(
              platform: current.platform,
              permission: current.permission,
              capability: current.capability,
              status: current.status,
            ),
          ),
        const GroupedDialogNote(
          'Alerts arrive while Pocketwing is running, including for a short '
          'time after you leave it.',
        ),
      ],
    );
  }
}
