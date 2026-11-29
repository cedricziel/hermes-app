# Tasks

One PR. Each task ends with the tests that name the behaviour it adds.

## 1. Models and repository

- [x] 1.1 `KanbanBoardInfo` carries `default_workspace_kind` and `default_workdir`; a board without them reads as `scratch` and no folder. `KanbanParentOption` holds an id and a title.
- [x] 1.2 `KanbanRepository.createTask` sends `workspace_kind`, `workspace_path`, `skills` and `goal_mode`, and returns a result with the created task's id, status and the dispatcher warning. Tests at the fake server: the full body, an empty skills list omitted, the result fields, the plugin's refusal.

## 2. Create form

- [x] 2.1 The form takes an `initialStatus`, the board's default workspace kind and folder, and the parent options. With an `initialStatus` the start row is hidden and the title names the lane.
- [x] 2.2 Workspace group: kind menu (temporary / git worktree / existing directory), the temporary warning, and a path row for the other kinds with the board folder as hint.
- [x] 2.3 Skills (comma-separated, trimmed, empty entries dropped), parent (one, optional, "— no parent —") and goal mode sections.
- [x] 2.4 Create then move: send `triage` only for Triage, patch to the chosen start or lane when the created status differs, keep the created id for a retry after a refused move, show the warning and the refusal. Tests for Triage, Todo, a lane, a parent-created Todo not being patched, and a refused move.

## 3. Lane add

- [x] 3.1 `KanbanQuickAdd` plain-model widget: hint, submit on Enter, spinner while the action runs, text kept when it fails, cleared when it succeeds. Widgetbook use cases before the screen uses it.
- [x] 3.2 Wide columns: an add button in the header of Triage, Todo, Ready, Blocked and Done opens the form for that lane; no button for Scheduled, Running, Review or Archived. The block's cards end in a quick add row; the phone's list does too, for the shown lane.
- [x] 3.3 The quick row creates a title-only card with the filter's tenant and the board's workspace default, then moves it into the lane. Tests for the request pair, a refusal keeping the text, and the board refreshing.

## 4. Records and checks

- [x] 4.1 English and German strings for the new labels, warnings and footers.
- [x] 4.2 `docs/architecture/app-shell.md` and the Kanban spec delta describe the new behaviour.
- [x] 4.3 `dart format`, `flutter analyze`, `dart run tool/style_score.dart --area kanban`, the touched Kanban tests and the workflow tests that walk the forms. Design pass: not run, the Claude Design tool is not available in this session; the brief records the decisions instead (`docs/design-briefs/kanban-lane-add-and-create-fields.md`).
