import 'package:material_ui/material_ui.dart';
import 'package:hermes_app/src/kanban/kanban_models.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_board_settings_fields.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_orchestration_fields.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_quick_add.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_task_edit_fields.dart';
import 'package:widgetbook/widgetbook.dart';

import 'frame.dart';

WidgetbookNode kanbanFormFieldsNode() => WidgetbookFolder(
  name: 'Kanban form fields',
  children: [
    WidgetbookComponent(
      name: 'Quick add',
      useCases: [
        ...onEachPlatform(
          'Empty',
          (_) => frame(
            SizedBox(
              width: 260,
              child: KanbanQuickAdd(
                hint: 'Add a card',
                onSubmit: (_) async => true,
              ),
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'Task editing',
      useCases: [
        for (final state in ['Empty', 'Populated', 'Long description'])
          ...onEachPlatform(
            state,
            (_) => frame(_TaskFieldsPreview(state: state)),
          ),
      ],
    ),
    WidgetbookComponent(
      name: 'Board settings',
      useCases: [
        for (final state in ['Unbound', 'Bound project'])
          ...onEachPlatform(
            state,
            (_) =>
                frame(_BoardSettingsPreview(bound: state == 'Bound project')),
          ),
      ],
    ),
    WidgetbookComponent(
      name: 'Orchestration',
      useCases: [
        for (final state in [
          'Loading',
          'Failed',
          'Inherited',
          'Pinned profiles',
          'Stale profile',
          'With descriptions',
          'Generated description',
        ])
          ...onEachPlatform(
            state,
            (_) => frame(_OrchestrationPreview(state: state)),
          ),
      ],
    ),
  ],
);

class _TaskFieldsPreview extends StatefulWidget {
  const _TaskFieldsPreview({required this.state});
  final String state;

  @override
  State<_TaskFieldsPreview> createState() => _TaskFieldsPreviewState();
}

class _TaskFieldsPreviewState extends State<_TaskFieldsPreview> {
  late final title = TextEditingController(
    text: widget.state == 'Empty' ? '' : 'Review release notes',
  );
  late final body = TextEditingController(
    text: switch (widget.state) {
      'Empty' => '',
      'Long description' => List.generate(
        20,
        (i) => 'Step ${i + 1}: review the changes and verify the result.',
      ).join('\n'),
      _ => 'Check the examples and confirm the commands work.',
    },
  );

  @override
  void dispose() {
    title.dispose();
    body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      KanbanTaskEditFields(title: title, body: body);
}

class _OrchestrationPreview extends StatefulWidget {
  const _OrchestrationPreview({required this.state});
  final String state;

  @override
  State<_OrchestrationPreview> createState() => _OrchestrationPreviewState();
}

class _OrchestrationPreviewState extends State<_OrchestrationPreview> {
  bool decompose = false;
  bool promote = true;
  late String orchestrator = switch (widget.state) {
    'Pinned profiles' => 'writer',
    'Stale profile' => 'previous-lead',
    _ => '',
  };
  late String assignee = widget.state == 'Pinned profiles' ? 'reviewer' : '';

  @override
  Widget build(BuildContext context) => KanbanOrchestrationFields(
    loading: widget.state == 'Loading',
    error: widget.state == 'Failed' ? 'Could not load the settings' : null,
    autoDecompose: decompose,
    autoPromote: promote,
    orchestrator: orchestrator,
    defaultAssignee: assignee,
    activeProfile: 'default',
    savedOrchestrator: widget.state == 'Stale profile'
        ? 'previous-lead'
        : orchestrator,
    savedAssignee: assignee,
    resolvedOrchestrator: widget.state == 'Stale profile' ? 'default' : '',
    resolvedAssignee: '',
    profiles: [
      const KanbanProfile(
        name: 'writer',
        description: 'Writes release notes and changelog entries.',
      ),
      const KanbanProfile(name: 'reviewer', description: 'Reviews diffs'),
      if (widget.state == 'Generated description')
        const KanbanProfile(
          name: 'ops',
          description: 'Runs the deploy and keeps the servers in shape.',
          descriptionAuto: true,
        )
      else
        const KanbanProfile(name: 'ops'),
    ],
    onDecomposeChanged: (value) => setState(() => decompose = value),
    onPromoteChanged: (value) => setState(() => promote = value),
    onOrchestratorChanged: (value) => setState(() => orchestrator = value),
    onAssigneeChanged: (value) => setState(() => assignee = value),
    onEditDescription: (_) {},
    onGenerateDescription: (_) {},
  );
}

class _BoardSettingsPreview extends StatefulWidget {
  const _BoardSettingsPreview({required this.bound});

  final bool bound;

  @override
  State<_BoardSettingsPreview> createState() => _BoardSettingsPreviewState();
}

class _BoardSettingsPreviewState extends State<_BoardSettingsPreview> {
  late final _name = TextEditingController(
    text: widget.bound ? 'Ops' : 'Scratch',
  );
  late final _description = TextEditingController(
    text: widget.bound ? 'Deploys and keeps the servers in shape.' : '',
  );
  late final _folder = TextEditingController(
    text: widget.bound ? '/srv/app' : '',
  );
  late String _projectId = widget.bound ? 'p_hermes' : '';

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _folder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KanbanBoardSettingsFields(
    name: _name,
    description: _description,
    folder: _folder,
    folderHint: '/srv/app',
    projectId: _projectId,
    projects: const [KanbanProject(id: 'p_hermes', name: 'Hermes')],
    onProjectChanged: (id) => setState(() => _projectId = id),
  );
}
