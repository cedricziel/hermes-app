import 'package:material_ui/material_ui.dart';
import 'package:hermes_app/src/kanban/kanban_boards_screen.dart';
import 'package:hermes_app/src/kanban/kanban_errors.dart';
import 'package:hermes_app/src/kanban/kanban_models.dart';
import 'package:hermes_app/src/kanban/kanban_repository.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_board_export_dialog.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_board_import_dialog.dart';
import 'package:hermes_app/src/kanban/kanban_board_settings_dialog.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_new_board_dialog.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_orchestration_dialog.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_task_panel.dart';
import 'package:widgetbook/widgetbook.dart';

import 'fixtures.dart';
import 'frame.dart';
import 'host.dart';
import 'kanban_screen_use_cases.dart';

/// The text dialog as `askKanbanText` opens it, so the macOS barrier rule
/// that ships applies; the other states are in the `askKanbanText` component.
Widget _text({String? initial}) => openOnShow(
  (context) => askKanbanText(
    context,
    title: 'Rename board',
    initial: initial,
    confirm: 'Rename',
  ),
);

/// The taken-slug source of the catalog's "Name already taken" case; the
/// form reads it at validation time.
Set<String> _takenOpsTeam() => const {'ops-team'};

const _describedTask = KanbanTask(
  id: 't_1a2b3c',
  title: 'Write the release notes',
  status: 'todo',
  body: 'Cover the new board filters and the keyboard shortcuts.',
);

/// The four Kanban dialogs with their own actions, opened by the functions the
/// screens call, so the route (barrier, Esc, motion) is the one that ships.
WidgetbookNode kanbanDialogsNode() => WidgetbookFolder(
  name: 'Kanban dialogs',
  children: [
    WidgetbookComponent(
      name: 'Board export',
      useCases: onEachPlatform(
        'Open',
        (_) => openOnShow(
          (context) => showKanbanExportDialog(context, name: 'Ops'),
        ),
      ),
    ),
    WidgetbookComponent(
      name: 'Board import',
      useCases: onEachPlatform(
        'Open',
        (_) => openOnShow(showKanbanImportDialog),
      ),
    ),
    WidgetbookComponent(
      name: 'New board',
      useCases: onEachPlatform(
        'Open',
        (_) => openOnShow(showKanbanNewBoardDialog),
      ),
    ),
    WidgetbookComponent(
      name: 'KanbanNewBoardDialog',
      useCases: [
        ...onEachPlatform('Empty', (_) => frame(const KanbanNewBoardDialog())),
        ...onEachPlatform(
          'Typed',
          (_) => frame(const KanbanNewBoardDialog(initialName: 'Ops team')),
        ),
        ...onEachPlatform(
          'No slug possible',
          (_) => frame(const KanbanNewBoardDialog(initialName: '日本語')),
        ),
        ...onEachPlatform(
          'Name already taken',
          (_) => frame(
            const KanbanNewBoardDialog(
              initialName: 'Ops team',
              takenSlugs: _takenOpsTeam,
            ),
          ),
        ),
      ],
    ),
    // The two widgets the openers above build, in each state their options
    // can be in, without a route around them.
    WidgetbookComponent(
      name: 'KanbanBoardExportDialog',
      useCases: [
        ...onEachPlatform(
          'Default options',
          (_) => frame(const KanbanBoardExportDialog(name: 'Ops')),
        ),
        ...onEachPlatform(
          'Worker logs on',
          (_) => frame(
            const KanbanBoardExportDialog(name: 'Ops', initialLogs: true),
          ),
        ),
        ...onEachPlatform(
          'Attachments off',
          (_) => frame(
            const KanbanBoardExportDialog(
              name: 'Ops',
              initialAttachments: false,
            ),
          ),
        ),
        ...onEachPlatform(
          'Path typed, both on',
          (_) => frame(
            const KanbanBoardExportDialog(
              name: 'Ops',
              initialOutput: '/srv/exports/ops.tar.gz',
              initialLogs: true,
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'KanbanBoardImportDialog',
      useCases: [
        ...onEachPlatform(
          'Empty, Import off',
          (_) => frame(const KanbanBoardImportDialog()),
        ),
        ...onEachPlatform(
          'Archive typed',
          (_) => frame(
            const KanbanBoardImportDialog(
              initialArchive: '/srv/exports/ops.tar.gz',
            ),
          ),
        ),
        ...onEachPlatform(
          'Archive and slug, open after off',
          (_) => frame(
            const KanbanBoardImportDialog(
              initialArchive: '/srv/exports/ops.tar.gz',
              initialSlug: 'ops-restored',
              initialOpen: false,
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'Edit task',
      useCases: onEachPlatform(
        'Open',
        (_) => openOnShow(
          (context) => showKanbanTaskEditDialog(context, busyTask),
        ),
      ),
    ),
    WidgetbookComponent(
      name: 'KanbanTextDialog',
      useCases: [
        ...onEachPlatform('Empty', (_) => _text()),
        ...onEachPlatform('Prefilled', (_) => _text(initial: 'Ops')),
      ],
    ),
    WidgetbookComponent(
      name: 'KanbanTaskEditDialog',
      useCases: onEachPlatform(
        'With a description',
        (_) => openOnShow(
          (context) => showKanbanTaskEditDialog(context, _describedTask),
        ),
      ),
    ),
    WidgetbookComponent(
      name: 'Orchestration',
      useCases: onEachPlatform(
        'Open',
        (_) => openOnShow(
          (context) => showKanbanOrchestrationDialog(
            context,
            repository: KanbanRepository(
              // Named profiles: the "Active profile (...)" label does not fit
              // beside its title in a 310 pt Mac dialog (a shared row's limit,
              // not this change's).
              (kanbanServer()..on('GET', '/api/plugins/kanban/orchestration', {
                    'orchestrator_profile': 'lead',
                    'default_assignee': 'coder',
                    'auto_decompose': false,
                    'auto_promote_children': true,
                    'active_profile': 'default',
                    'resolved_orchestrator_profile': 'default',
                    'resolved_default_assignee': 'coder',
                  }))
                  .client(),
            ),
          ),
        ),
      ),
    ),
    WidgetbookComponent(
      name: 'Board settings',
      useCases: [
        for (final state in ['Bound project', 'Unbound'])
          ...onEachPlatform(state, (_) {
            final board = state == 'Bound project'
                ? const KanbanBoardInfo(
                    slug: 'ops',
                    name: 'Ops',
                    description: 'Deploys and keeps the servers in shape.',
                    defaultWorkdir: '/srv/app',
                    projectId: 'p_hermes',
                    projectName: 'Hermes',
                  )
                : const KanbanBoardInfo(slug: 'scratch', name: 'Scratch');
            return openOnShow(
              (context) => showKanbanBoardSettingsDialog(
                context,
                repository: KanbanRepository(kanbanServer().client()),
                board: board,
              ),
            );
          }),
      ],
    ),
  ],
);
