import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/kanban/kanban_models.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_task_choice_dialog.dart';
import 'package:hermes_app/src/kanban/widgets/task_panel/kanban_task_actions.dart';
import 'package:hermes_app/src/kanban/widgets/task_panel/kanban_task_attachments.dart';
import 'package:hermes_app/src/kanban/widgets/task_panel/kanban_task_channels.dart';
import 'package:hermes_app/src/kanban/widgets/task_panel/kanban_task_comments.dart';
import 'package:hermes_app/src/kanban/widgets/task_panel/kanban_task_fields.dart';
import 'package:hermes_app/src/kanban/widgets/task_panel/kanban_task_header.dart';
import 'package:hermes_app/src/kanban/widgets/task_panel/kanban_task_runs.dart';
import 'package:hermes_app/src/kanban/widgets/task_panel/kanban_task_sheet.dart';
import 'package:widgetbook/widgetbook.dart';

import 'catalog_drag_out_source.dart';
import 'fixtures.dart';
import 'frame.dart';
import 'platform_theme.dart';

WidgetbookUseCase _use(String name, Widget widget) =>
    WidgetbookUseCase(name: name, builder: (_) => frame(widget, maxWidth: 560));

const _triageTask = KanbanTask(
  id: 't_7a8b9c',
  title: 'Plan the offline mode',
  status: 'triage',
);

const _doneTask = KanbanTask(
  id: 't_0d1e2f',
  title: 'Bump dependencies',
  status: 'done',
  result: 'All packages on their latest minor version.',
);

final _earlier = DateTime.now().subtract(const Duration(hours: 3));

final _fullDetail = KanbanTaskDetail(
  task: const KanbanTask(
    id: 't_4d5e6f',
    title: 'Migrate the settings screen to the new layout',
    status: 'running',
    body: 'Move every section into the new two-pane layout.',
    latestSummary: 'Two of five sections moved.',
  ),
  parents: const ['t_1a2b3c'],
  childResults: const [
    KanbanChildResult(
      id: 't_9f8e7d',
      title: 'Move the account section',
      status: 'done',
      summary: 'Done, with tests.',
    ),
  ],
  diagnostics: const [
    KanbanDiagnostic(
      title: 'Worker has not reported in a while',
      severity: 'warning',
      detail: 'No heartbeat for 12 minutes.',
    ),
    KanbanDiagnostic(title: 'Failed twice', severity: 'error'),
  ],
);

KanbanTaskActions _actions(
  KanbanTask task, {
  KanbanEstimate? estimate,
  bool estimating = false,
}) => KanbanTaskActions(
  task: task,
  estimate: estimate,
  estimating: estimating,
  onDecompose: () {},
  onSpecify: () {},
  onReclaim: () {},
  onComplete: () {},
  onBlock: () {},
  onEstimate: () {},
);

KanbanTaskRuns _runs(List<KanbanRun> runs, List<KanbanEvent> events) =>
    KanbanTaskRuns(
      runs: runs,
      events: events,
      taskRunning: true,
      onTerminate: (_) {},
      onShowLog: () {},
    );

Widget _sheetContent({ScrollController? controller, double topPadding = 0}) =>
    ListView(
      controller: controller,
      padding: EdgeInsets.fromLTRB(16, topPadding, 16, 16),
      children: [
        KanbanTaskHeader(
          task: busyTask,
          onEdit: () {},
          onAssign: () {},
          onPrioritise: () {},
          onMove: (_) {},
          onCopyId: () {},
        ),
        _actions(busyTask),
        for (var i = 0; i < 8; i++) const ListTile(title: Text('More detail')),
      ],
    );

List<WidgetbookComponent> kanbanTaskComponents() => [
  WidgetbookComponent(
    name: 'KanbanTaskSheet',
    useCases: [
      WidgetbookUseCase(
        name: 'Detent sheet (iPhone)',
        builder: (_) => Align(
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            height: 700,
            child: KanbanDetentSheet(
              builder: (controller) => _sheetContent(
                controller: controller,
                topPadding: kKanbanGrabberBand,
              ),
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Form sheet (iPad and Mac)',
        builder: (_) => Center(
          child: Card(
            clipBehavior: Clip.antiAlias,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(12)),
            ),
            child: KanbanFormSheetFrame(child: _sheetContent()),
          ),
        ),
      ),
    ],
  ),
  WidgetbookComponent(
    name: 'KanbanTaskChoiceDialog',
    useCases: [
      ...onEachPlatform(
        'Assignee',
        (_) => KanbanTaskChoiceDialog<String>(
          title: 'Assign to',
          options: const [
            '',
            'coder',
            'writer-with-a-long-name-and-many-projects',
          ],
          selected: 'coder',
          labelOf: (name) => name.isEmpty ? 'Nobody' : name,
          onPicked: (_) {},
        ),
      ),
      ...onEachPlatform(
        'Priority',
        (_) => KanbanTaskChoiceDialog<int>(
          title: 'Priority',
          options: const [0, 1, 2, 3],
          selected: 2,
          labelOf: (priority) => priority == 0 ? 'Normal' : 'P$priority',
          onPicked: (_) {},
        ),
      ),
      ...onEachPlatform(
        'None checked, one task',
        (context) => KanbanTaskChoiceDialog<int>(
          title: 'Priority',
          options: const [0, 1, 2, 3],
          selected: null,
          labelOf: (priority) => priority == 0 ? 'Normal' : 'P$priority',
          footer: context.l10n.kanbanBulkPickerFooter(1),
          actions: [
            TextButton(
              onPressed: () {},
              child: Text(context.l10n.widgetsCancel),
            ),
          ],
          onPicked: (_) {},
        ),
      ),
      ...onEachPlatform(
        'None checked, three tasks',
        (context) => KanbanTaskChoiceDialog<String>(
          title: 'Move to',
          options: const ['triage', 'todo', 'ready', 'blocked', 'done'],
          selected: null,
          labelOf: (s) => kanbanStatusLabel(context.l10n, s),
          footer: context.l10n.kanbanBulkPickerFooter(3),
          actions: [
            TextButton(
              onPressed: () {},
              child: Text(context.l10n.widgetsCancel),
            ),
          ],
          onPicked: (_) {},
        ),
      ),
      WidgetbookUseCase(
        name: 'None checked, largest text (iPhone)',
        builder: (context) => Theme(
          data: platformTheme(context, TargetPlatform.iOS),
          child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(3)),
            child: Builder(
              builder: (context) => KanbanTaskChoiceDialog<String>(
                title: 'Move to',
                options: const ['triage', 'todo', 'ready', 'blocked', 'done'],
                selected: null,
                labelOf: (s) => kanbanStatusLabel(context.l10n, s),
                footer: context.l10n.kanbanBulkPickerFooter(3),
                actions: [
                  TextButton(
                    onPressed: () {},
                    child: Text(context.l10n.widgetsCancel),
                  ),
                ],
                onPicked: (_) {},
              ),
            ),
          ),
        ),
      ),
    ],
  ),
  WidgetbookComponent(
    name: 'KanbanTaskHeader',
    useCases: _platformCases([
      for (final (name, task) in [('Plain', plainTask), ('Busy', busyTask)])
        _use(
          name,
          KanbanTaskHeader(
            task: task,
            onEdit: () {},
            onAssign: () {},
            onPrioritise: () {},
            onMove: (_) {},
            onCopyId: () {},
          ),
        ),
    ]),
  ),
  WidgetbookComponent(
    name: 'KanbanTaskActions',
    useCases: _platformCases([
      _use('Triage', _actions(_triageTask)),
      _use('Running', _actions(busyTask)),
      _use('Done', _actions(_doneTask)),
      _use('Estimating', _actions(plainTask, estimating: true)),
      _use(
        'Estimated',
        _actions(
          plainTask,
          estimate: const KanbanEstimate(
            ok: true,
            tokens: 12000,
            complexity: 'M',
            rationale: 'Touches three screens and their tests.',
          ),
        ),
      ),
      _use(
        'No estimate',
        _actions(
          plainTask,
          estimate: const KanbanEstimate(
            ok: false,
            reason: 'No model is set up for estimates.',
          ),
        ),
      ),
    ]),
  ),
  WidgetbookComponent(
    name: 'KanbanTaskFooter',
    useCases: _platformCases([
      _use('Default', KanbanTaskFooter(onArchive: () {}, onDelete: () {})),
    ]),
  ),
  WidgetbookComponent(
    name: 'KanbanTaskFields',
    useCases: _platformCases([
      _use(
        'Bare',
        KanbanTaskFields(
          detail: const KanbanTaskDetail(task: plainTask),
          onAddParent: () {},
          onRemoveParent: (_) {},
          onEditModel: () {},
        ),
      ),
      _use(
        'Full',
        KanbanTaskFields(
          detail: _fullDetail,
          onAddParent: () {},
          onRemoveParent: (_) {},
          onEditModel: () {},
        ),
      ),
      _use(
        'Model and effort override, long id',
        KanbanTaskFields(
          detail: const KanbanTaskDetail(
            task: KanbanTask(
              id: 't_4c5d6e',
              title: 'Summarise the incident report',
              status: 'todo',
              modelOverride:
                  'meta-llama/llama-4-maverick-17b-128e-instruct-long-context',
              providerOverride: 'openrouter',
              reasoningEffort: 'xhigh',
            ),
          ),
          onAddParent: () {},
          onRemoveParent: (_) {},
          onEditModel: () {},
        ),
      ),
      _use(
        'Effort only',
        KanbanTaskFields(
          detail: const KanbanTaskDetail(
            task: KanbanTask(
              id: 't_4c5d6f',
              title: 'Triage the inbox',
              status: 'todo',
              reasoningEffort: 'low',
            ),
          ),
          onAddParent: () {},
          onRemoveParent: (_) {},
          onEditModel: () {},
        ),
      ),
    ]),
  ),
  WidgetbookComponent(
    name: 'KanbanTaskComments',
    useCases: _platformCases([
      _use(
        'None',
        KanbanTaskComments(comments: const [], onSend: (_) async => true),
      ),
      _use(
        'Some',
        KanbanTaskComments(
          comments: [
            KanbanComment(
              author: 'researcher',
              body: 'The account section is done.',
              createdAt: _earlier,
            ),
            const KanbanComment(author: 'you', body: 'Looks good so far.'),
          ],
          onSend: (_) =>
              Future.delayed(const Duration(milliseconds: 400), () => true),
        ),
      ),
    ]),
  ),
  WidgetbookComponent(
    name: 'KanbanTaskChannels',
    useCases: _platformCases([
      for (final (name, switching) in [
        ('Channels', const <String>{}),
        ('Switching', const {'telegram'}),
      ])
        _use(
          name,
          KanbanTaskChannels(
            channels: const [
              KanbanHomeChannel(platform: 'telegram', name: 'Team chat'),
              KanbanHomeChannel(
                platform: 'slack',
                name: '#builds',
                subscribed: true,
              ),
            ],
            switching: switching,
            onToggle: (_, _) {},
          ),
        ),
    ]),
  ),
  WidgetbookComponent(
    name: 'KanbanTaskAttachments',
    useCases: _platformCases([
      for (final (name, attachments, transferring) in [
        ('None', const <KanbanAttachment>[], false),
        (
          'Some',
          const [
            KanbanAttachment(id: 1, filename: 'layout.png', size: 245760),
            KanbanAttachment(id: 2, filename: 'notes.txt', size: 812),
          ],
          false,
        ),
        (
          'Transferring',
          const [KanbanAttachment(id: 1, filename: 'layout.png', size: 245760)],
          true,
        ),
      ])
        _use(
          name,
          KanbanTaskAttachments(
            attachments: attachments,
            transferring: transferring,
            onAttach: () {},
            onDownload: (_) {},
            onRemove: (_) {},
          ),
        ),
      _use(
        'Draggable on macOS (hover shows the file name)',
        withCatalogDragOut(
          KanbanTaskAttachments(
            attachments: const [
              KanbanAttachment(id: 1, filename: 'layout.png', size: 245760),
              KanbanAttachment(id: 2, filename: 'notes.txt', size: 812),
            ],
            onAttach: () {},
            onDownload: (_) {},
            onRemove: (_) {},
            onRead: (_) async => Uint8List(8),
          ),
        ),
      ),
      _use(
        'Draggable while transferring',
        withCatalogDragOut(
          KanbanTaskAttachments(
            attachments: const [
              KanbanAttachment(id: 1, filename: 'layout.png', size: 245760),
            ],
            transferring: true,
            onAttach: () {},
            onDownload: (_) {},
            onRemove: (_) {},
            onRead: (_) async => Uint8List(8),
          ),
        ),
      ),
    ]),
  ),
  WidgetbookComponent(
    name: 'KanbanTaskRuns',
    useCases: _platformCases([
      _use('Nothing yet', _runs(const [], const [])),
      _use(
        'Runs and history',
        _runs(
          [
            KanbanRun(
              id: 3,
              status: 'done',
              profile: 'researcher',
              outcome: 'completed',
              summary: 'Moved the account section.',
              startedAt: _earlier,
              endedAt: _earlier,
            ),
            KanbanRun(
              id: 4,
              status: 'running',
              profile: 'researcher',
              startedAt: _earlier,
            ),
          ],
          [
            KanbanEvent(kind: 'status_changed', createdAt: _earlier),
            const KanbanEvent(kind: 'claimed'),
          ],
        ),
      ),
    ]),
  ),
];

List<WidgetbookUseCase> _platformCases(List<WidgetbookUseCase> cases) => [
  for (final example in cases) ...onEachPlatform(example.name, example.builder),
];
