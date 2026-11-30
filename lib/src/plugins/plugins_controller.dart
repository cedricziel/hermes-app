import 'package:flutter/foundation.dart';
import 'package:flutter_otel/flutter_otel.dart'
    show AppEventLogger, noopAppEventLogger;

import '../core/safe_notifier.dart';
import 'hermes_plugin_manager_repository.dart';
import 'installed_plugin.dart';
import 'plugin_updates.dart';
import '../telemetry/report_bug.dart';

enum PluginsFailure { failed, unsupported }

/// Where the auto-update read stands.
enum PluginsAutoUpdateLoad {
  /// No answer yet; no switch is shown.
  loading,
  ready,
  failed,

  /// The server has no auto-update route; the switch is hidden.
  unsupported,
}

/// Where the update-all run stands.
enum PluginsUpdateRunPhase {
  idle,
  running,
  done,
  unconfirmed,
  refused,

  /// The server has no update-all route; the action is hidden for this visit.
  unsupported,
}

/// What the Plugins screen shows and does: the installed plugins, which one is
/// open, which have a change running, the auto-update switch and the
/// update-all run.
class PluginsController extends ChangeNotifier with SafeNotifier {
  PluginsController(this._repository, {this._events = noopAppEventLogger});

  final HermesPluginManagerRepository _repository;
  final AppEventLogger _events;

  List<InstalledPlugin> _plugins = const [];
  bool _loading = true;
  PluginsFailure? _failure;
  String? _selectedName;
  final _busy = <String>{};

  PluginsAutoUpdateLoad _autoUpdateLoad = PluginsAutoUpdateLoad.loading;
  PluginAutoUpdateState? _autoUpdate;
  bool _autoUpdateSaving = false;
  bool _autoUpdateLost = false;
  bool _autoUpdateRefused = false;
  String? _autoUpdateProblem;

  PluginsUpdateRunPhase _updateRunPhase = PluginsUpdateRunPhase.idle;
  PluginUpdateAllSummary? _updateSummary;
  String? _updateProblem;

  List<InstalledPlugin> get plugins => _plugins;

  /// True until the first load has answered.
  bool get loading => _loading;

  /// Why the first load produced no list; null once a list is showing.
  PluginsFailure? get failure => _failure;

  String? get selectedName => _selectedName;

  InstalledPlugin? get selected {
    for (final plugin in _plugins) {
      if (plugin.name == _selectedName) return plugin;
    }
    return null;
  }

  bool isBusy(String name) => _busy.contains(name);

  /// The installed plugins the hub says the server can update: a Git checkout
  /// it can pull. The unattended run also moves catalog re-pins; this is only
  /// the number the confirmation can name before the run.
  int get updateCandidateCount =>
      _plugins.where((plugin) => plugin.canUpdate).length;

  PluginsAutoUpdateLoad get autoUpdateLoad => _autoUpdateLoad;

  /// The last state the server answered; null until a read gave a boolean.
  PluginAutoUpdateState? get autoUpdate => _autoUpdate;

  bool get autoUpdateSaving => _autoUpdateSaving;

  /// The PUT's answer was lost; the switch was confirmed by reading.
  bool get autoUpdateLost => _autoUpdateLost;

  /// The PUT was refused; [autoUpdateProblem] may still be null.
  bool get autoUpdateRefused => _autoUpdateRefused;

  /// Hermes' own reason for a refused switch write, when it gave one.
  String? get autoUpdateProblem => _autoUpdateProblem;

  PluginsUpdateRunPhase get updateRunPhase => _updateRunPhase;

  /// The last run's answer, when it named what it did.
  PluginUpdateAllSummary? get updateSummary => _updateSummary;

  /// Hermes' own reason for a refused run, when it gave one.
  String? get updateProblem => _updateProblem;

  /// False once the server answered 404 or 405 to the run.
  bool get updateAllOffered =>
      _updateRunPhase != PluginsUpdateRunPhase.unsupported;

  void select(String? name) {
    if (name == _selectedName) return;
    _selectedName = name;
    notifyListeners();
  }

  /// The first load, and its retry.
  Future<void> load() async {
    _loading = true;
    _failure = null;
    notifyListeners();
    try {
      _apply(await _repository.load());
    } on PluginsUnsupported {
      _failure = PluginsFailure.unsupported;
    } on Object catch (e, stack) {
      reportBug(e, stack, 'the plugin list');
      _failure = PluginsFailure.failed;
    }
    _loading = false;
    notifyListeners();
  }

  /// Loads again without hiding what is shown. False when it failed, in which
  /// case the list is as it was.
  Future<bool> refresh() async {
    try {
      _apply(await _repository.load());
      _failure = null;
      notifyListeners();
      return true;
    } on Object catch (e, stack) {
      reportBug(e, stack, 'the plugin list');
      return false;
    }
  }

  /// Reads the auto-update setting. No switch is shown until one answers.
  Future<void> loadAutoUpdate() async {
    _autoUpdateLoad = PluginsAutoUpdateLoad.loading;
    _autoUpdateProblem = null;
    _autoUpdateLost = false;
    _autoUpdateRefused = false;
    notifyListeners();
    try {
      final state = await _repository.loadAutoUpdate();
      _autoUpdate = state;
      _autoUpdateLoad = state == null
          ? PluginsAutoUpdateLoad.failed
          : PluginsAutoUpdateLoad.ready;
    } on PluginsUnsupported {
      _autoUpdate = null;
      _autoUpdateLoad = PluginsAutoUpdateLoad.unsupported;
    } on Object catch (e, stack) {
      reportBug(e, stack, 'the plugin auto-update setting');
      _autoUpdateLoad = PluginsAutoUpdateLoad.failed;
    }
    notifyListeners();
  }

  /// Moves the switch once. A refusal or a lost answer puts it back to the
  /// value it last showed; a lost answer is settled by one read, never by
  /// sending the PUT again. Returns null while a write is already out.
  Future<PluginAutoUpdateWrite?> setAutoUpdate(bool enabled) async {
    final before = _autoUpdate;
    if (before == null || _autoUpdateSaving) return null;
    _autoUpdate = before.copyWith(enabled: enabled);
    _autoUpdateSaving = true;
    _autoUpdateLost = false;
    _autoUpdateRefused = false;
    _autoUpdateProblem = null;
    notifyListeners();
    final result = await _repository.setAutoUpdate(enabled);
    switch (result) {
      case PluginAutoUpdateWritten(:final state):
        _autoUpdate = state;
        _autoUpdateLoad = PluginsAutoUpdateLoad.ready;
        _events('plugins.auto_update.${state.enabled ? 'on' : 'off'}');
      case PluginAutoUpdateRefused(:final message):
        _autoUpdate = before;
        _autoUpdateRefused = true;
        _autoUpdateProblem = message;
        _events('plugins.auto_update.error');
      case PluginAutoUpdateUnconfirmed():
        _autoUpdate = before;
        _autoUpdateLost = true;
        _events('plugins.auto_update.lost');
        await _confirmAutoUpdate();
    }
    _autoUpdateSaving = false;
    notifyListeners();
    return result;
  }

  /// One read after a lost write. It adopts what the server says; a read that
  /// fails leaves the rolled-back value showing.
  Future<void> _confirmAutoUpdate() async {
    try {
      final state = await _repository.loadAutoUpdate();
      if (state == null) return;
      _autoUpdate = state;
      _autoUpdateLoad = PluginsAutoUpdateLoad.ready;
    } on PluginsUnsupported {
      _autoUpdateLoad = PluginsAutoUpdateLoad.unsupported;
    } on Object catch (e, stack) {
      reportBug(e, stack, 'the plugin auto-update setting');
    }
  }

  /// Runs the unattended sweep once. Returns null while a run is already out,
  /// so the POST is never sent twice. A lost answer refreshes the list; it
  /// never sends the POST again.
  Future<PluginUpdateAllAnswer?> updateAll() async {
    if (_updateRunPhase == PluginsUpdateRunPhase.running) return null;
    _updateRunPhase = PluginsUpdateRunPhase.running;
    _updateSummary = null;
    _updateProblem = null;
    notifyListeners();
    final answer = await _repository.updateAll();
    switch (answer) {
      case PluginUpdateAllDone(:final summary):
        _updateSummary = summary;
        _updateRunPhase = PluginsUpdateRunPhase.done;
        _events('plugins.update_all.ok', {
          'updated': summary.updated,
          'needs_review': summary.needsReview,
          'skipped': summary.skippedCount,
          'failed': summary.failed,
        });
        await refresh();
      case PluginUpdateAllUnconfirmed():
        _updateRunPhase = PluginsUpdateRunPhase.unconfirmed;
        _events('plugins.update_all.lost');
        await refresh();
      case PluginUpdateAllRefused(:final message):
        _updateRunPhase = PluginsUpdateRunPhase.refused;
        _updateProblem = message;
        _events('plugins.update_all.error');
      case PluginUpdateAllUnsupported():
        _updateRunPhase = PluginsUpdateRunPhase.unsupported;
        _events('plugins.update_all.unsupported');
    }
    notifyListeners();
    return answer;
  }

  void _apply(List<InstalledPlugin> plugins) {
    _plugins = plugins;
    if (selected == null) _selectedName = null;
  }

  Future<PluginActionResult> setEnabled(String name, bool enabled) => _change(
    name,
    enabled ? 'enable' : 'disable',
    () => _repository.setEnabled(name, enabled),
  );

  Future<PluginActionResult> update(String name) =>
      _change(name, 'update', () => _repository.update(name));

  Future<PluginActionResult> remove(String name) =>
      _change(name, 'remove', () => _repository.remove(name));

  Future<PluginActionResult> setHidden(String name, bool hidden) =>
      _change(name, 'hide', () => _repository.setHidden(name, hidden));

  Future<PluginActionResult> _change(
    String name,
    String action,
    Future<PluginActionResult> Function() call,
  ) async {
    _busy.add(name);
    notifyListeners();
    final PluginActionResult result;
    try {
      result = await call();
    } finally {
      _busy.remove(name);
      notifyListeners();
    }
    final outcome = !result.ok
        ? 'error'
        : (action == 'update' && result.unchanged ? 'unchanged' : 'ok');
    _events('plugins.$action.$outcome');
    if (result.ok) {
      await refresh();
    }
    notifyListeners();
    return result;
  }
}
