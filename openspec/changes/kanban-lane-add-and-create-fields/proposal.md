# Proposal

## Why

The board can create a task only from the New task button, which opens a form that starts the card in Triage or Todo. Adding a card where it belongs takes three steps (create, then move), and every lane looks the same whether or not it accepts a new card. The form also sends less than the plugin accepts: a task cannot be given a skills list, a workspace kind or path, a parent dependency, or goal mode, so those have to be set elsewhere or not at all.

The Hermes web dashboard and desktop app both have a lane add and a full create form. The app does not.

## What Changes

- Every column that accepts a new card gets an add action in its header, and a one-line add row at the end of its cards. The header action opens the New task form with that lane chosen; the row creates a title-only card in that lane and stays open for the next one.
- The New task form gains a workspace kind (temporary, git worktree, existing directory) with an optional path, a comma-separated skills list, a parent task, and goal mode. The temporary workspace carries the warning that its files are deleted when the task completes; the board's own default workspace kind is preselected and its folder is offered as the path hint.
- A task created for a lane, or a task whose start is Todo, is moved to that lane after `POST /api/plugins/kanban/tasks`, because the plugin creates it in Triage or Ready. The lane the plugin chose is kept and the refusal is explained when the move is not allowed.
- Lanes the dispatcher owns (Scheduled, Running, Review) and the Archived filter get no add action, matching the desktop app.

Not in this change:

- The web form's specifier field: the plugin takes no specifier on create; it comes from `auxiliary.triage_specifier` in the server's config.
- `goal_max_turns`, `max_runtime_seconds`, `project_id`, `idempotency_key`, branch names and a multi-parent picker, though the create route accepts them.
- Per-assignee swimlanes, column collapse, and changing a task's workspace after it exists.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `kanban`: the create form's fields, and adding a card from a column.

## Impact

- Code: `lib/src/kanban/kanban_create_screen.dart`, `kanban_models.dart` (`KanbanBoardInfo` board defaults, a parent option), `kanban_repository.dart` (`createTask` returns the created id and status and sends the new fields), `kanban_board_controller.dart` (the selected board's defaults), `kanban_screen.dart` (header add, inline add), a new `lib/src/kanban/widgets/kanban_quick_add.dart`, Widgetbook use cases, and the localization files.
- Backend: no new route. `POST /api/plugins/kanban/tasks` accepts `workspace_kind`, `workspace_path`, `skills`, `parents` and `goal_mode` at the pinned revision; `PATCH /api/plugins/kanban/tasks/{id}` moves the card into the chosen lane. `GET /api/plugins/kanban/boards` carries `default_workspace_kind` and `default_workdir`.
- Security and privacy: workspace paths are server paths, held in screen state only, never logged or stored. Following the Kanban rule, no request names a profile. None.
- Observability: none new. A create or a move already fails through the shared Kanban error path, which shows the plugin's reason; no title, path or task id is logged.
