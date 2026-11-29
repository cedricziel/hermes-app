import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../models/model_provider_option.dart';
import '../models/widgets/model_picker.dart';
import '../theme/app_icons.dart';
import '../widgets/grouped_form.dart';
import '../widgets/grouped_list.dart';
import '../widgets/settings_scaffold.dart';
import 'kanban_errors.dart';
import 'kanban_models.dart';
import 'kanban_repository.dart';
import '../widgets/route_dismissal.dart';

/// The quick-create form in grouped sections, with Create in the bar. Pops
/// `true` once the task exists.
///
/// A form opened from a column takes that column as [initialStatus] and hides
/// the start choice; any other form starts in Triage or Todo. The plugin
/// creates Triage, Ready, or Todo under an open parent, so the form moves the
/// task afterwards when the start differs.
class KanbanCreateScreen extends StatefulWidget {
  const KanbanCreateScreen({
    super.key,
    required this.repository,
    this.board,
    this.tenant,
    this.initialStatus,
    this.parentOptions = const [],
    this.defaultWorkspaceKind = kanbanDefaultWorkspaceKind,
    this.defaultWorkdir,
  });

  final KanbanRepository repository;
  final String? board;
  final String? tenant;

  /// The column the form was opened from; null offers the start choice.
  final String? initialStatus;

  /// Tasks the form can name as the new task's parent.
  final List<KanbanParentOption> parentOptions;

  /// The selected board's default workspace kind and folder.
  final String defaultWorkspaceKind;
  final String? defaultWorkdir;

  @override
  State<KanbanCreateScreen> createState() => _KanbanCreateScreenState();
}

class _KanbanCreateScreenState extends State<KanbanCreateScreen> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  final _modelName = TextEditingController();
  final _skills = TextEditingController();
  final _workspacePath = TextEditingController();
  late String _workspaceKind;
  String? _parent;
  List<String> _assignees = const [];
  ModelOptions? _modelOptions;
  ModelChoice? _model;
  String? _assignee;
  int _priority = 0;
  bool _triage = true;
  bool _goalMode = false;
  bool _saving = false;
  bool _estimating = false;
  KanbanEstimate? _estimate;

  /// The task a previous press created, kept so a retry after a failed move
  /// does not create a second card.
  String? _createdId;
  String? _createdStatus;

  @override
  void initState() {
    super.initState();
    final kind = widget.defaultWorkspaceKind;
    _workspaceKind = kanbanWorkspaceKinds.contains(kind)
        ? kind
        : kanbanDefaultWorkspaceKind;
    widget.repository
        .loadAssignees(board: widget.board)
        .then((names) {
          if (mounted) setState(() => _assignees = names);
        })
        .catchError((Object _) {}, test: (e) => e is Exception);
    widget.repository.loadModelOptions().then((options) {
      if (mounted) setState(() => _modelOptions = options);
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _modelName.dispose();
    _skills.dispose();
    _workspacePath.dispose();
    super.dispose();
  }

  /// The lane the task ends up in: the one the form was opened from, else the
  /// start the user picked.
  String get _startStatus =>
      widget.initialStatus ?? (_triage ? 'triage' : 'todo');

  /// The skills field, split and trimmed; empty entries are dropped.
  List<String> get _skillsList => [
    for (final name in _skills.text.split(','))
      if (name.trim().isNotEmpty) name.trim(),
  ];

  Future<void> _estimateDraft() async {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    setState(() => _estimating = true);
    KanbanEstimate? estimate;
    await runKanbanAction(context, () async {
      estimate = await widget.repository.estimateText(
        title,
        body: _body.text.trim().isEmpty ? null : _body.text.trim(),
      );
    });
    if (mounted) {
      setState(() {
        _estimating = false;
        if (estimate != null) _estimate = estimate;
      });
    }
  }

  Future<void> _create() async {
    if (_saving) return;
    final title = _title.text.trim();
    final existing = _createdId;
    if (existing == null && title.isEmpty) return;
    setState(() => _saving = true);
    final target = _startStatus;
    final modelName = _modelName.text.trim();
    final workspacePath = _workspacePath.text.trim();
    var createdStatus = _createdStatus;
    String? warning;
    String? moveError;
    final ok = await runKanbanAction(context, () async {
      var id = existing;
      if (id == null) {
        final result = await widget.repository.createTask(
          title: title,
          body: _body.text.trim().isEmpty ? null : _body.text.trim(),
          assignee: _assignee,
          tenant: widget.tenant,
          priority: _priority,
          triage: target == 'triage',
          parents: _parent == null ? const [] : [_parent!],
          model: _model,
          modelName: modelName.isEmpty ? null : modelName,
          board: widget.board,
          // Always sent, so a temporary workspace is an explicit choice and a
          // project-scoped board is not silently inherited.
          workspaceKind: _workspaceKind,
          workspacePath: _workspaceKind == 'scratch' || workspacePath.isEmpty
              ? null
              : workspacePath,
          skills: _skillsList,
          goalMode: _goalMode,
        );
        id = result.taskId;
        createdStatus = result.status;
        warning = result.warning;
        _createdId = id;
        _createdStatus = createdStatus;
      }
      if (id != null && createdStatus != null && createdStatus != target) {
        try {
          await widget.repository.updateTask(
            id,
            status: target,
            board: widget.board,
          );
        } on KanbanException catch (e) {
          // The card exists in the lane the plugin chose; say why it stayed.
          moveError = e.message;
        }
      }
    });
    if (!mounted) return;
    if (!ok) {
      setState(() => _saving = false);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    if (warning != null) {
      messenger.showSnackBar(SnackBar(content: Text(warning!)));
    }
    if (moveError != null) {
      messenger.showSnackBar(SnackBar(content: Text(moveError!)));
    }
    dismissRoute(context, true);
  }

  /// The model as a value row that opens the picker, or a free-text model
  /// name when the plugin lists no models; nothing while the list loads.
  Widget? _modelRow(BuildContext context) {
    final options = _modelOptions;
    if (options == null) return null;
    final l10n = context.l10n;
    if (options.providers.isEmpty) {
      return GroupedTextFieldRow(
        label: l10n.kanbanTaskModel,
        controller: _modelName,
        autocorrect: false,
      );
    }
    final model = _model;
    final effort = model?.effort;
    return GroupedValueRow(
      key: const Key('kanban-create-model'),
      title: l10n.kanbanTaskModel,
      value: model == null
          ? l10n.kanbanBulkEffortDefault
          : [
              model.modelId,
              if (effort != null) effortLabel(l10n, effort),
            ].join(' · '),
      onTap: () => showModelPicker(
        context,
        options: options,
        selected: model,
        onChanged: (choice) => setState(() => _model = choice),
        onUseDefault: () => setState(() => _model = null),
      ),
    );
  }

  String _workspaceLabel(AppLocalizations l10n, String kind) => switch (kind) {
    'worktree' => l10n.kanbanWorkspaceWorktree,
    'dir' => l10n.kanbanWorkspaceDir,
    _ => l10n.kanbanWorkspaceScratch,
  };

  String _workspacePathHint(AppLocalizations l10n) {
    final dir = widget.defaultWorkdir;
    return dir == null
        ? l10n.kanbanWorkspacePathHint
        : l10n.kanbanWorkspacePathHintDir(dir);
  }

  Widget _workspaceSection(BuildContext context) {
    final l10n = context.l10n;
    final custom = _workspaceKind != 'scratch';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GroupedSection(
          children: [
            GroupedMenuRow<String>(
              key: const Key('kanban-create-workspace'),
              title: l10n.kanbanCreateWorkspace,
              options: kanbanWorkspaceKinds,
              labelOf: (kind) => _workspaceLabel(l10n, kind),
              selected: _workspaceKind,
              onSelected: (kind) => setState(() => _workspaceKind = kind),
            ),
            if (custom)
              GroupedTextFieldRow(
                key: const Key('kanban-create-workspace-path'),
                label: l10n.kanbanWorkspacePath,
                hint: widget.defaultWorkdir ?? l10n.kanbanWorkspacePathHint,
                controller: _workspacePath,
                autocorrect: false,
              ),
          ],
        ),
        if (custom)
          GroupedFooter(_workspacePathHint(l10n))
        else
          GroupedFooter(l10n.kanbanWorkspaceScratchWarning, error: true),
      ],
    );
  }

  Widget _parentSection(BuildContext context) {
    final l10n = context.l10n;
    final parent = _parent;
    return GroupedSection(
      header: l10n.kanbanCreateDependencies,
      footer: l10n.kanbanCreateParentFooter,
      children: [
        GroupedMenuRow<String>(
          key: const Key('kanban-create-parent'),
          title: l10n.kanbanCreateParent,
          options: ['', for (final option in widget.parentOptions) option.id],
          labelOf: (id) => id.isEmpty
              ? l10n.kanbanCreateNoParent
              : widget.parentOptions
                        .where((option) => option.id == id)
                        .firstOrNull
                        ?.title ??
                    id,
          selected: parent ?? '',
          onSelected: (id) => setState(() => _parent = id.isEmpty ? null : id),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final model = _modelRow(context);
    final estimate = _estimate;
    final canEstimate = !_estimating && _title.text.trim().isNotEmpty;
    final status = widget.initialStatus;
    return SettingsScaffold(
      title: status == null
          ? l10n.kanbanNewTaskAction
          : l10n.kanbanCreateIn(kanbanStatusLabel(l10n, status)),
      subtitle: widget.board,
      cancel: true,
      formAction: SettingsFormAction(
        label: l10n.kanbanBoardsCreate,
        busy: _saving,
        onPressed: _create,
      ),
      body: GroupedListView(
        children: [
          GroupedSection(
            children: [
              GroupedTextFieldRow(
                label: l10n.kanbanEditTaskTitleLabel,
                controller: _title,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() => _estimate = null),
              ),
              GroupedTextFieldRow(
                label: l10n.kanbanEditTaskDescriptionLabel,
                controller: _body,
                minLines: 3,
                maxLines: 8,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() => _estimate = null),
              ),
            ],
          ),
          GroupedSection(
            children: [
              // Greyed out like a disabled button until there is a title.
              Opacity(
                opacity: canEstimate || _estimating ? 1 : 0.45,
                child: GroupedRow(
                  key: const Key('kanban-create-estimate'),
                  leading: const AppIcon(AppIcons.speed),
                  title: l10n.kanbanCreateEstimate,
                  // When there is no estimate it says why.
                  subtitle: estimate == null
                      ? null
                      : kanbanEstimateSummary(l10n, estimate),
                  subtitleMaxLines: null,
                  trailing: _estimating
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator.adaptive(
                            strokeWidth: 2,
                          ),
                        )
                      : null,
                  chevron: false,
                  enabled: canEstimate,
                  onTap: _estimateDraft,
                ),
              ),
            ],
          ),
          GroupedSection(
            header: l10n.kanbanCreateAssignment,
            footer: model is GroupedTextFieldRow
                ? l10n.kanbanCreateModelFooter
                : null,
            children: [
              GroupedMenuRow<String>(
                title: l10n.kanbanTaskAssignee,
                options: ['', ..._assignees],
                labelOf: (a) => a.isEmpty ? l10n.kanbanCreateAssigneeAuto : a,
                selected: _assignee ?? '',
                onSelected: (a) =>
                    setState(() => _assignee = a.isEmpty ? null : a),
              ),
              ?model,
            ],
          ),
          GroupedSection(
            header: l10n.kanbanBulkPriorityTitle,
            children: [
              GroupedSegmentedRow<int>(
                value: _priority,
                segments: {
                  0: l10n.kanbanBulkPriorityNormal,
                  for (final p in [1, 2, 3]) p: l10n.kanbanTaskPriorityLevel(p),
                },
                onChanged: (p) => setState(() => _priority = p),
              ),
            ],
          ),
          if (status == null)
            GroupedSection(
              header: l10n.kanbanCreateStartAs,
              children: [
                GroupedSegmentedRow<bool>(
                  value: _triage,
                  segments: {
                    true: kanbanStatusLabel(l10n, 'triage'),
                    false: kanbanStatusLabel(l10n, 'todo'),
                  },
                  onChanged: (triage) => setState(() => _triage = triage),
                ),
              ],
            ),
          _workspaceSection(context),
          GroupedSection(
            children: [
              GroupedTextFieldRow(
                key: const Key('kanban-create-skills'),
                label: l10n.kanbanCreateSkills,
                hint: l10n.kanbanCreateSkillsPlaceholder,
                controller: _skills,
                autocorrect: false,
              ),
            ],
          ),
          if (widget.parentOptions.isNotEmpty) _parentSection(context),
          GroupedSection(
            children: [
              GroupedSwitchRow(
                key: const Key('kanban-create-goal-mode'),
                title: l10n.kanbanCreateGoalMode,
                subtitle: l10n.kanbanCreateGoalModeHint,
                value: _goalMode,
                onChanged: (value) => setState(() => _goalMode = value),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
