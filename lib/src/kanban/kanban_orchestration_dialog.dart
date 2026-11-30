import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../widgets/grouped_dialog.dart';
import '../telemetry/report_bug.dart';
import 'kanban_errors.dart';
import 'kanban_models.dart';
import 'kanban_repository.dart';
import 'widgets/kanban_orchestration_fields.dart';
import '../widgets/route_dismissal.dart';

Future<void> showKanbanOrchestrationDialog(
  BuildContext context, {
  required KanbanRepository repository,
  String? board,
}) => showKanbanDialog<void>(
  context,
  builder: (_) =>
      KanbanOrchestrationDialog(repository: repository, board: board),
);

/// Edits how the plugin fans out and picks up tasks (`kanban.*` in the
/// server's config).
class KanbanOrchestrationDialog extends StatefulWidget {
  const KanbanOrchestrationDialog({
    super.key,
    required this.repository,
    this.board,
  });

  final KanbanRepository repository;
  final String? board;

  @override
  State<KanbanOrchestrationDialog> createState() =>
      _KanbanOrchestrationDialogState();
}

class _KanbanOrchestrationDialogState extends State<KanbanOrchestrationDialog> {
  KanbanOrchestration? _settings;
  List<KanbanProfile> _profiles = const [];
  bool _failed = false;
  bool _hasRoster = false;
  bool _saving = false;
  bool _reloadFailed = false;
  final Set<String> _pendingProfiles = {};
  int _rosterReads = 0;
  String? _descriptionError;
  late bool _autoDecompose;
  late bool _autoPromote;
  late String _orchestrator;
  late String _defaultAssignee;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final settings = await widget.repository.loadOrchestration();
      final roster = await _loadRoster();
      final profiles = roster ?? await _loadAssignees();
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _profiles = profiles;
        _hasRoster = roster != null;
        _autoDecompose = settings.autoDecompose;
        _autoPromote = settings.autoPromoteChildren;
        _orchestrator = settings.orchestratorProfile;
        _defaultAssignee = settings.defaultAssignee;
      });
    } on Object catch (e, stack) {
      reportBug(e, stack, 'the Kanban orchestration dialog');
      if (mounted) setState(() => _failed = true);
    }
  }

  /// The roster carries each profile's description; when it cannot be read,
  /// the assignee names still fill the pickers.
  Future<List<KanbanProfile>?> _loadRoster() async {
    try {
      return await widget.repository.loadProfileRoster();
    } on Object {
      return null;
    }
  }

  Future<List<KanbanProfile>> _loadAssignees() async {
    final names = await widget.repository
        .loadAssignees(board: widget.board)
        .catchError((Object _) => <String>[], test: (e) => e is Exception);
    return [for (final name in names) KanbanProfile(name: name)];
  }

  /// Reloads the roster after a write. Returns false when the list could not
  /// be read; the caller tells the user and offers a reload that sends
  /// nothing.
  Future<bool> _reloadProfiles() async {
    final read = ++_rosterReads;
    final roster = await _loadRoster();
    if (!mounted) return false;
    // A newer read owns the list; an older answer must not overwrite it with
    // a description the next save already replaced.
    if (read != _rosterReads) return true;
    if (roster == null) {
      setState(() => _reloadFailed = true);
      return false;
    }
    setState(() {
      _profiles = roster;
      _hasRoster = true;
      _reloadFailed = false;
    });
    return true;
  }

  Future<void> _editDescription(KanbanProfile profile) async {
    if (_pendingProfiles.contains(profile.name)) return;
    final l10n = context.l10n;
    final text = await askKanbanText(
      context,
      title: l10n.kanbanOrchestrationEditDescriptionTitle(profile.name),
      hint: l10n.kanbanOrchestrationDescriptionHint,
      initial: profile.description,
      confirm: l10n.kanbanSaveAction,
      multiline: true,
      // The answer is compared with the stored text before trimming, so an
      // edit that only removes whitespace is still sent.
      trim: false,
    );
    if (text == null || !mounted || text == profile.description) {
      return;
    }
    setState(() {
      _pendingProfiles.add(profile.name);
      _descriptionError = null;
    });
    try {
      await widget.repository.saveProfileDescription(profile.name, text.trim());
      await _reloadProfiles();
    } on Object {
      if (mounted) {
        setState(
          () => _descriptionError =
              context.l10n.kanbanOrchestrationDescriptionSaveFailed,
        );
      }
    } finally {
      if (mounted) setState(() => _pendingProfiles.remove(profile.name));
    }
  }

  Future<void> _generateDescription(KanbanProfile profile) async {
    if (_pendingProfiles.contains(profile.name)) return;
    setState(() {
      _pendingProfiles.add(profile.name);
      _descriptionError = null;
    });
    try {
      final reason = await widget.repository.generateProfileDescription(
        profile.name,
      );
      if (!mounted) return;
      if (reason != null) {
        setState(
          () => _descriptionError = reason.isEmpty
              ? context.l10n.kanbanOrchestrationAutoFailed
              : context.l10n.kanbanOrchestrationAutoRefused(reason),
        );
      } else {
        await _reloadProfiles();
      }
    } on Object {
      if (mounted) {
        setState(
          () => _descriptionError = context.l10n.kanbanOrchestrationAutoFailed,
        );
      }
    } finally {
      if (mounted) setState(() => _pendingProfiles.remove(profile.name));
    }
  }

  Future<void> _reloadDescriptions() async {
    setState(() => _descriptionError = null);
    final ok = await _reloadProfiles();
    if (!ok && mounted) {
      setState(
        () => _descriptionError =
            context.l10n.kanbanOrchestrationReloadDescriptionsFailed,
      );
    }
  }

  Future<void> _save() async {
    if (_saving || _settings == null) return;
    final settings = _settings!;
    setState(() => _saving = true);
    final ok = await runKanbanAction(
      context,
      // Only what changed, so a stale profile name in the server's config
      // is not sent back (and refused) when an unrelated switch is toggled.
      () => widget.repository.saveOrchestration(
        orchestratorProfile: _orchestrator == settings.orchestratorProfile
            ? null
            : _orchestrator,
        defaultAssignee: _defaultAssignee == settings.defaultAssignee
            ? null
            : _defaultAssignee,
        autoDecompose: _autoDecompose == settings.autoDecompose
            ? null
            : _autoDecompose,
        autoPromoteChildren: _autoPromote == settings.autoPromoteChildren
            ? null
            : _autoPromote,
      ),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) dismissRoute(context);
  }

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    final l10n = context.l10n;
    return GroupedDialog(
      title: l10n.kanbanOrchestrationTitle,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.widgetsCancel),
        ),
        FilledButton(
          onPressed: settings == null || _saving ? null : _save,
          child: Text(l10n.kanbanSaveAction),
        ),
      ],
      children: [
        KanbanOrchestrationFields(
          loading: settings == null && !_failed,
          error: _failed ? l10n.kanbanOrchestrationLoadFailed : null,
          autoDecompose: settings == null ? false : _autoDecompose,
          autoPromote: settings == null ? false : _autoPromote,
          orchestrator: settings == null ? '' : _orchestrator,
          defaultAssignee: settings == null ? '' : _defaultAssignee,
          activeProfile: settings?.activeProfile ?? '',
          savedOrchestrator: settings?.orchestratorProfile ?? '',
          savedAssignee: settings?.defaultAssignee ?? '',
          resolvedOrchestrator: settings?.resolvedOrchestratorProfile ?? '',
          resolvedAssignee: settings?.resolvedDefaultAssignee ?? '',
          profiles: _profiles,
          busyProfiles: _pendingProfiles,
          descriptionError: _descriptionError,
          reloadFailed: _reloadFailed,
          onDecomposeChanged: (value) => setState(() => _autoDecompose = value),
          onPromoteChanged: (value) => setState(() => _autoPromote = value),
          onOrchestratorChanged: (value) =>
              setState(() => _orchestrator = value),
          onAssigneeChanged: (value) =>
              setState(() => _defaultAssignee = value),
          onEditDescription: _hasRoster ? _editDescription : null,
          onGenerateDescription: _hasRoster ? _generateDescription : null,
          onReloadDescriptions: _hasRoster ? _reloadDescriptions : null,
        ),
      ],
    );
  }
}
