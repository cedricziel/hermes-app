# Proposal

## Why

The Kanban orchestration dialog sends and shows the four knobs the plugin accepts, but the plugin answers with more than the app reads. A configured orchestrator or assignee profile that no longer exists resolves to another profile on the server, and the dialog still shows the stale name. The profiles' descriptions, which decide how the decomposer routes a task, cannot be read next to those pickers, edited or generated, although the plugin has routes for both.

Board settings stop at the name. The plugin's board routes carry a description, a default folder and a project binding, and its dashboard offers a Settings dialog for them; the app sends only name and slug, so a board cannot be scoped to a project or given a folder from the app.

## What Changes

- The orchestration dialog shows when the server resolves a configured profile to a different one, and offers the plugin's profile roster with each profile's description: tap to edit it (`PATCH /api/plugins/kanban/profiles/{name}`) or generate it (`POST /api/plugins/kanban/profiles/{name}/describe-auto`).
- A board gets a Settings dialog (row action "Settings…") for its name, description, default folder and project binding, saved with `PATCH /api/plugins/kanban/boards/{slug}`. The project choices come from `GET /api/plugins/kanban/projects`.
- `KanbanBoardInfo` reads the description, project id and project name the board list already returns.

Not in this change:

- `GET /api/plugins/kanban/config` (`default_tenant`, `lane_by_profile`, `include_archived_by_default`, `render_markdown`). The plugin only reads those from the server's config file; the app keeps its own filter state, so there is nothing to save.
- Icon, colour and `switch` on board create.
- Moving the orchestration entry from the board's overflow menu.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `kanban`: orchestration resolution and profile descriptions; board settings.

## Impact

- Code: `lib/src/kanban/kanban_models.dart`, `kanban_repository.dart`, `widgets/kanban_orchestration_fields.dart`, `widgets/kanban_orchestration_dialog.dart`, `kanban_boards_screen.dart`, `widgets/kanban_list_rows.dart`, a new `widgets/kanban_board_settings_dialog.dart`, Widgetbook use cases, the localization files.
- Backend: no new route. The pinned revision has all five routes; the generated client already exposes them.
- Security and privacy: profile descriptions are server text held in screen state only; no request names a profile, and no description, path or project id reaches a breadcrumb or span.
- Observability: none new. A failed save already goes through the shared Kanban error path.
