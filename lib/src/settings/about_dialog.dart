import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../l10n/l10n.dart';
import '../widgets/dialog_presentation.dart';
import '../widgets/grouped_dialog.dart';
import '../widgets/grouped_list.dart';
import 'report_bug_link.dart';

Future<void> showAppAboutDialog(BuildContext context) async {
  final version = await PackageInfo.fromPlatform().then<String?>(
    (info) => info.version,
    onError: (_) => null,
  );
  if (!context.mounted) return;
  final shown = version ?? context.l10n.settingsAboutVersionUnavailable;
  await showAppDialog<void>(
    context: context,
    builder: (_) => AppAboutDialog(version: shown),
  );
}

/// Shows the app's version, a way to report a bug and that the app is
/// independent of Nous Research.
class AppAboutDialog extends StatelessWidget {
  const AppAboutDialog({
    super.key,
    required this.version,
    this.openLink,
    this.onLicenses,
  });

  final String version;
  final LinkOpener? openLink;

  /// Opens the licenses page; Flutter's own unless a test supplies one.
  final VoidCallback? onLicenses;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return GroupedDialog(
      title: l10n.settingsAboutTitle,
      children: [
        GroupedSection(
          children: [
            GroupedRow(
              wrapWhenStacked: true,
              title: l10n.settingsAboutVersion,
              value: version,
            ),
            GroupedRow(
              key: const Key('about-licenses'),
              title: l10n.settingsAboutLicenses,
              onTap:
                  onLicenses ??
                  () => showLicensePage(
                    context: context,
                    applicationName: 'Pocketwing',
                    applicationVersion: version,
                  ),
            ),
            GroupedRow(
              key: const Key('report-bug'),
              title: l10n.settingsReportBug,
              onTap: () => openIssueTracker(openLink),
            ),
          ],
        ),
        GroupedDialogNote(l10n.settingsAboutNotAffiliated),
      ],
    );
  }
}
