import 'package:material_ui/material_ui.dart';
import 'package:hermes_app/src/theme/breakpoints.dart';

import '../../l10n/l10n.dart';
import 'installed_plugin.dart';
import 'plugin_actions.dart';
import 'plugin_detail.dart';
import 'plugins_controller.dart';
import 'plugins_refresh.dart';
import 'sheet_host.dart';
import 'widgets/plugin_row.dart';
import 'widgets/plugins_update_section.dart';
import '../theme/platform_chrome.dart';
import '../tools/widgets/tools_difference_sheet.dart';
import '../widgets/adaptive_dialog.dart';
import '../widgets/adaptive_sheet.dart';
import '../widgets/grouped_list.dart';
import '../widgets/platform_refresh.dart';
import '../widgets/row_actions.dart';
import '../widgets/whats_the_difference_link.dart';

/// The installed plugins, with a pane on wide layouts and a modal on compact
/// layouts: a macOS dialog or a bottom sheet elsewhere.
class InstalledTab extends StatefulWidget {
  const InstalledTab({super.key, required this.controller});

  final PluginsController controller;

  @override
  State<InstalledTab> createState() => _InstalledTabState();
}

class _InstalledTabState extends State<InstalledTab>
    with AutomaticKeepAliveClientMixin {
  PluginsController get _controller => widget.controller;

  @override
  bool get wantKeepAlive => true;

  Future<void> _refresh() => refreshReporting(
    ScaffoldMessenger.of(context),
    _controller.refresh,
    kInstalledRefreshFailed,
  );

  /// Asks once, naming how many plugins the server offers to update, then runs
  /// the single unattended POST.
  Future<void> _updateAll() async {
    final l10n = context.l10n;
    final count = _controller.updateCandidateCount;
    final confirmed = await showConfirmDialog(
      context,
      title: l10n.pluginsUpdateAllTitle,
      message: count > 0
          ? l10n.pluginsUpdateAllQuestion(count)
          : l10n.pluginsUpdateAllQuestionUnknown,
      confirmLabel: l10n.pluginsUpdateAll,
      cancelIsDefault: true,
    );
    if (!confirmed || !mounted) return;
    await _controller.updateAll();
  }

  PluginsAutoUpdateView _autoUpdateView() {
    final auto = _controller.autoUpdate;
    return switch (_controller.autoUpdateLoad) {
      PluginsAutoUpdateLoad.loading => const PluginsAutoUpdateView(
        kind: PluginsAutoUpdateViewKind.loading,
      ),
      PluginsAutoUpdateLoad.unsupported => const PluginsAutoUpdateView.hidden(),
      PluginsAutoUpdateLoad.failed => const PluginsAutoUpdateView(
        kind: PluginsAutoUpdateViewKind.failed,
      ),
      PluginsAutoUpdateLoad.ready => PluginsAutoUpdateView(
        kind: PluginsAutoUpdateViewKind.ready,
        enabled: auto!.enabled,
        checkHours: auto.checkHours,
        saving: _controller.autoUpdateSaving,
        lost: _controller.autoUpdateLost,
        refused: _controller.autoUpdateRefused,
        problem: _controller.autoUpdateProblem,
      ),
    };
  }

  PluginsUpdateRunView _runView() => PluginsUpdateRunView(
    kind: switch (_controller.updateRunPhase) {
      PluginsUpdateRunPhase.idle ||
      PluginsUpdateRunPhase.unsupported => PluginsUpdateRunViewKind.idle,
      PluginsUpdateRunPhase.running => PluginsUpdateRunViewKind.running,
      PluginsUpdateRunPhase.done => PluginsUpdateRunViewKind.done,
      PluginsUpdateRunPhase.unconfirmed => PluginsUpdateRunViewKind.unconfirmed,
      PluginsUpdateRunPhase.refused => PluginsUpdateRunViewKind.refused,
    },
    summary: _controller.updateSummary,
    problem: _controller.updateProblem,
  );

  Widget _updates(int pluginCount) => PluginsUpdateSection(
    pluginCount: pluginCount,
    updateCount: _controller.updateCandidateCount,
    autoUpdate: _autoUpdateView(),
    run: _runView(),
    showUpdateAll: _controller.updateAllOffered,
    onUpdateAll: _updateAll,
    onAutoUpdateChanged: _controller.setAutoUpdate,
    onRetryAutoUpdate: _controller.loadAutoUpdate,
  );

  Future<void> _open(InstalledPlugin plugin, {required bool wide}) async {
    _controller.select(plugin.name);
    if (wide) return;
    Widget detail(BuildContext _) => SheetHost(
      listenable: _controller,
      isGone: () => _controller.selected == null,
      builder: (_) =>
          PluginDetail(plugin: _controller.selected!, controller: _controller),
    );
    if (platformChromeOf(context) == PlatformChrome.macos) {
      await showAdaptiveSheet<void>(context, builder: detail);
    } else {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: detail,
      );
    }
    if (mounted) _controller.select(null);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = isWideLayout(context, width: constraints.maxWidth);
        return ListenableBuilder(
          listenable: _controller,
          builder: (context, _) {
            final selected = _controller.selected;
            return ListWithDetail(
              wide: wide,
              list: _body(wide),
              detail: selected == null
                  ? null
                  : PluginDetail(
                      key: ValueKey(selected.name),
                      plugin: selected,
                      controller: _controller,
                    ),
              placeholder: 'Select a plugin',
            );
          },
        );
      },
    );
  }

  Widget _body(bool wide) {
    if (_controller.loading) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    switch (_controller.failure) {
      case PluginsFailure.unsupported:
        return const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'The plugin list is not available on this server',
              textAlign: TextAlign.center,
            ),
          ),
        );
      case PluginsFailure.failed:
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Could not load plugins'),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: _controller.load,
                child: const Text('Retry'),
              ),
            ],
          ),
        );
      case null:
        break;
    }
    final plugins = _controller.plugins;
    return PlatformRefresh(
      onRefresh: _refresh,
      child: plugins.isEmpty
          ? GroupedListView(
              children: [
                _updates(0),
                const Padding(
                  padding: EdgeInsets.all(48),
                  child: Center(child: Text('No plugins installed')),
                ),
              ],
            )
          : GroupedListView(
              children: [
                _updates(plugins.length),
                GroupedSection(
                  children: [
                    for (final plugin in plugins)
                      RowActions(
                        title: plugin.name,
                        actions: pluginRowActions(context, _controller, plugin),
                        child: PluginRow(
                          plugin: plugin,
                          selected:
                              wide && plugin.name == _controller.selectedName,
                          onTap: () => _open(plugin, wide: wide),
                        ),
                      ),
                  ],
                ),
                WhatsTheDifferenceFooter(
                  onTap: () => showToolsDifferenceSheet(context),
                ),
              ],
            ),
    );
  }
}
