# Design

## Context

Read from the Hermes source at `d923a5eb`, the revision `openapi/HERMES_REF` pins.

- `CreateTaskBody` (`plugins/kanban/dashboard/plugin_api.py`) takes `title`, `body`, `assignee`, `tenant`, `priority`, `workspace_kind`, `workspace_path`, `parents`, `triage`, `idempotency_key`, `max_runtime_seconds`, `skills`, `goal_mode`, `goal_max_turns`, `model_override`, `provider_override`, `reasoning_effort` and `project_id`. There is no `specifier`; the web form's specifier is config.
- `hermes_cli/kanban_db.py` creates the task in `triage` when `triage` is true, otherwise `ready`, or `todo` when a parent is not done. A lane other than those needs a `PATCH`.
- Workspace kinds are `scratch`, `worktree` and `dir` (`hermes_cli/kanban_db.py`). `scratch` is removed when the task completes; `worktree` and `dir` are kept. Omitting `workspace_kind` means `scratch`, except that a project-scoped board inherits its project; an explicit `scratch` opts out of that.
- `GET /api/plugins/kanban/boards` adds `default_workspace_kind` (from the board's `default_workdir`: `worktree` in a git repo, else `dir`, else `scratch`) and `default_workdir` to each board.

## Platforms

All six app platforms; no native entitlement, manifest or Xcode change.

## Decisions

- **Lane add exists where a person may put a card.** The add action is offered for Triage, Todo, Ready, Blocked and Done, and withheld for Scheduled, Running and Review (the desktop app's locked columns) and for the Archived filter. A card created into Blocked or Done is created first, then moved; the plugin's refusal is shown if it refuses.
- **Two add affordances with one meaning.** The header "+" opens the full form with the lane fixed (the "Start as" row is hidden, the title reads "New task in <lane>"). The row under the cards creates a title-only card in that lane and keeps focus for the next one. Neither replaces the floating New task button, which still starts in Triage or Todo as before.
- **Create, then move.** The form and the quick row send `triage` only for Triage, and patch the created card into the chosen lane when the plugin created it elsewhere. The create answer's `task.status` decides whether a patch is needed, so a card the plugin already put in Todo (an open parent) is not patched. When the patch is refused the card stays where the plugin put it and the reason is shown.
- **Board defaults, explicit choice.** The form preselects the board's `default_workspace_kind` and always sends the kind, so a temporary workspace is asked for explicitly and a project-scoped board is not silently inherited. The path row appears for worktree and directory, with the board's `default_workdir` as its hint; empty means the board's folder.
- **The temporary workspace says what it costs.** A red footer under the workspace group reads "This workspace and any files left in it are deleted when the task completes." while the kind is temporary.
- **Parent is one task.** One optional parent from the board's tasks, sent as a one-element `parents` list; the footer says the task stays blocked until the parent is done.
- **Goal mode is a switch.** Sent as `goal_mode`; `goal_max_turns` stays the server's default.

## Observed and tested states

- Create form: default (temporary, no path), worktree with a path, dir with an empty path, a parent chosen, goal mode on, skills typed, a lane-fixed form, plugin refusal, create succeeded but the move refused.
- Quick add row: empty, focused, typing, submitting (spinner), refused (text kept).

## Invariants

- Kanban requests name no profile; the new fields ride on the existing create request.
- Workspace paths are server paths, held in screen state only, never logged, stored or put in telemetry.
- A create is sent once; a lost answer is retried by the user, never resent automatically. The app remembers the created task id within one open form so a retry after an unconfirmed move does not create a second card.
