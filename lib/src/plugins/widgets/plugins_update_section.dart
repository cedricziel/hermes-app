import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../theme/app_icons.dart';
import '../../widgets/app_banner.dart';
import '../../widgets/grouped_action_row.dart';
import '../../widgets/grouped_list.dart';
import '../plugin_updates.dart';

/// Where the auto-update switch stands, as the section draws it.
enum PluginsAutoUpdateViewKind {
  /// No route, no switch.
  hidden,

  /// No answer yet, no switch.
  loading,

  /// The read failed; the row offers Try again.
  failed,

  /// A value was read; the switch shows it.
  ready,
}

class PluginsAutoUpdateView {
  const PluginsAutoUpdateView({
    required this.kind,
    this.enabled = false,
    this.checkHours,
    this.saving = false,
    this.lost = false,
    this.refused = false,
    this.problem,
  });

  const PluginsAutoUpdateView.hidden()
    : this(kind: PluginsAutoUpdateViewKind.hidden);

  final PluginsAutoUpdateViewKind kind;
  final bool enabled;
  final int? checkHours;
  final bool saving;

  /// The PUT's answer was lost and the value was confirmed by reading.
  final bool lost;

  /// The PUT was refused; [problem] may still be null.
  final bool refused;

  /// Hermes' own refusal reason; null with [lost] false means none was given.
  final String? problem;
}

/// Where the update-all run stands, as the section draws it.
enum PluginsUpdateRunViewKind { idle, running, done, unconfirmed, refused }

class PluginsUpdateRunView {
  const PluginsUpdateRunView({required this.kind, this.summary, this.problem});

  const PluginsUpdateRunView.idle() : this(kind: PluginsUpdateRunViewKind.idle);

  final PluginsUpdateRunViewKind kind;
  final PluginUpdateAllSummary? summary;

  /// Hermes' own refusal reason, when it gave one.
  final String? problem;
}

/// The Plugins screen's update controls: the auto-update switch, the Update all
/// action and the last run's summary. Plain model and callbacks; it reads
/// nothing but its theme and the strings.
class PluginsUpdateSection extends StatelessWidget {
  const PluginsUpdateSection({
    super.key,
    required this.pluginCount,
    required this.updateCount,
    this.autoUpdate = const PluginsAutoUpdateView.hidden(),
    this.run = const PluginsUpdateRunView.idle(),
    this.showUpdateAll = true,
    this.onUpdateAll,
    this.onAutoUpdateChanged,
    this.onRetryAutoUpdate,
  });

  /// How many plugins the hub lists; Update all is disabled at zero.
  final int pluginCount;

  /// How many installed plugins the server offers to update.
  final int updateCount;

  final PluginsAutoUpdateView autoUpdate;
  final PluginsUpdateRunView run;

  /// False once the server answered the run with 404 or 405.
  final bool showUpdateAll;

  final VoidCallback? onUpdateAll;
  final ValueChanged<bool>? onAutoUpdateChanged;
  final VoidCallback? onRetryAutoUpdate;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (!showUpdateAll &&
        (autoUpdate.kind == PluginsAutoUpdateViewKind.hidden ||
            autoUpdate.kind == PluginsAutoUpdateViewKind.loading)) {
      return const SizedBox.shrink();
    }
    final banner = _banner(l10n);
    final summary = run.kind == PluginsUpdateRunViewKind.done
        ? run.summary
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?banner,
        GroupedSection(
          header: l10n.pluginsUpdatesHeader,
          children: [
            ..._autoUpdateRows(l10n),
            if (showUpdateAll)
              GroupedActionRow(
                key: const Key('plugins-update-all'),
                title: l10n.pluginsUpdateAll,
                icon: AppIcons.refresh,
                spinnerWhileWorking: true,
                touchTargetButtons: true,
                subtitle: updateCount > 0
                    ? l10n.pluginsUpdateAllCandidates(updateCount)
                    : l10n.pluginsUpdateAllCheckAll,
                onPressed:
                    pluginCount == 0 ||
                        run.kind == PluginsUpdateRunViewKind.running
                    ? null
                    : onUpdateAll,
                status: run.kind == PluginsUpdateRunViewKind.running
                    ? GroupedActionStatus(
                        phase: GroupedActionPhase.working,
                        text: l10n.pluginsUpdateAllRunning,
                      )
                    : null,
              ),
          ],
        ),
        if (summary != null &&
            (summary.results.isNotEmpty || summary.skipped.isNotEmpty))
          GroupedSection(
            header: l10n.pluginsUpdateAllResultsHeader,
            footer: summary.needsReview > 0
                ? l10n.pluginsUpdateAllReviewNote
                : null,
            children: [
              for (final result in summary.results)
                GroupedRow(
                  key: ValueKey('plugin-update-result-${result.name}'),
                  title: result.name,
                  value: _statusWord(l10n, result.status),
                  subtitle: result.detail.isEmpty ? null : result.detail,
                  subtitleMaxLines: 2,
                ),
              for (final skipped in summary.skipped)
                GroupedRow(
                  key: ValueKey('plugin-update-skipped-${skipped.name}'),
                  title: skipped.name,
                  value: l10n.pluginsUpdateStatusSkipped,
                  subtitle: skipped.reason.isEmpty ? null : skipped.reason,
                  subtitleMaxLines: 2,
                ),
            ],
          ),
      ],
    );
  }

  List<Widget> _autoUpdateRows(AppLocalizations l10n) {
    final auto = autoUpdate;
    final error = auto.lost
        ? l10n.pluginsAutoUpdateLost
        : auto.problem ?? (auto.refused ? l10n.pluginsAutoUpdateRefused : null);
    return switch (auto.kind) {
      PluginsAutoUpdateViewKind.hidden ||
      PluginsAutoUpdateViewKind.loading => const [],
      PluginsAutoUpdateViewKind.failed => [
        GroupedActionRow(
          key: const Key('plugins-auto-update-retry'),
          title: l10n.pluginsTryAgain,
          icon: AppIcons.refresh,
          subtitle: l10n.pluginsAutoUpdateReadFailed,
          onPressed: onRetryAutoUpdate,
          touchTargetButtons: true,
        ),
      ],
      PluginsAutoUpdateViewKind.ready => [
        GroupedSwitchRow(
          key: const Key('plugins-auto-update'),
          title: l10n.pluginsAutoUpdateTitle,
          subtitle: auto.saving
              ? l10n.pluginsAutoUpdateSaving
              : switch (auto.checkHours) {
                  final hours? => l10n.pluginsAutoUpdateSubtitleHours(hours),
                  null => l10n.pluginsAutoUpdateSubtitle,
                },
          subtitleMaxLines: null,
          value: auto.enabled,
          onChanged: auto.saving ? null : onAutoUpdateChanged,
          error: error,
        ),
      ],
    };
  }

  Widget? _banner(AppLocalizations l10n) {
    switch (run.kind) {
      case PluginsUpdateRunViewKind.idle:
      case PluginsUpdateRunViewKind.running:
        return null;
      case PluginsUpdateRunViewKind.unconfirmed:
        return AppBanner(
          key: const Key('plugins-update-banner'),
          tone: AppBannerTone.warning,
          title: l10n.pluginsUpdateAllLostTitle,
          detail: l10n.pluginsUpdateAllLostDetail,
        );
      case PluginsUpdateRunViewKind.refused:
        return AppBanner(
          key: const Key('plugins-update-banner'),
          tone: AppBannerTone.error,
          title: run.problem ?? l10n.pluginsUpdateAllFailed,
        );
      case PluginsUpdateRunViewKind.done:
        final summary = run.summary ?? const PluginUpdateAllSummary();
        final parts = [
          if (summary.needsReview > 0)
            l10n.pluginsUpdateAllNeedsReview(summary.needsReview),
          if (summary.skippedCount > 0)
            l10n.pluginsUpdateAllSkipped(summary.skippedCount),
          if (summary.failed > 0)
            l10n.pluginsUpdateAllFailedCount(summary.failed),
        ];
        final nothingNamed = !summary.namesAnything;
        final title = nothingNamed
            ? l10n.pluginsUpdateAllFinished
            : summary.updated > 0
            ? l10n.pluginsUpdateAllDone(summary.updated)
            : summary.needsReview > 0 ||
                  summary.skippedCount > 0 ||
                  summary.failed > 0
            ? l10n.pluginsUpdateAllFinished
            : l10n.pluginsUpdateAllNone;
        return AppBanner(
          key: const Key('plugins-update-banner'),
          tone: nothingNamed
              ? AppBannerTone.neutral
              : summary.failed > 0
              ? AppBannerTone.error
              : summary.needsReview > 0 || summary.skippedCount > 0
              ? AppBannerTone.warning
              : AppBannerTone.success,
          title: title,
          detail: parts.join(' · '),
        );
    }
  }

  static String _statusWord(AppLocalizations l10n, PluginUpdateStatus status) =>
      switch (status) {
        PluginUpdateStatus.updated => l10n.pluginsUpdateStatusUpdated,
        PluginUpdateStatus.current => l10n.pluginsUpdateStatusCurrent,
        PluginUpdateStatus.needsReview => l10n.pluginsUpdateStatusNeedsReview,
        PluginUpdateStatus.failed => l10n.pluginsUpdateStatusFailed,
        PluginUpdateStatus.finished => l10n.pluginsUpdateStatusFinished,
      };
}
