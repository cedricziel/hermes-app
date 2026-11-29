# Design brief: Kanban lane add and create fields

OpenSpec change: `openspec/changes/kanban-lane-add-and-create-fields`. No canvas: the Claude Design tool is not available in the session that wrote this change. The decisions below follow the existing Kanban screen and the Hermes desktop board (`apps/desktop/src/plugins/kanban/board.tsx` at `d923a5eb`), which the screenshots in the request come from.

## Who and why

People who put cards into a specific lane and would rather not create in Triage and move it, and people who create a task that needs a workspace, skills or a parent before it can run.

## Kit to reuse

`SettingsScaffold`, `GroupedListView`, `GroupedSection`, `GroupedMenuRow`, `GroupedTextFieldRow`, `GroupedSegmentedRow`, `GroupedSwitchRow`, `GroupedFooter`, `NamedIconButton`, `AppIcons`, `runKanbanAction`. New: `KanbanQuickAdd`.

## Decisions

- **Header add is an icon button** beside the column's name and count: `+`, label "Add a task to <column>". It opens the existing form with the column fixed; the form's title reads "New task in <column>" and the "Start as" row is hidden.
- **The add row is a bordered one-line text field** after the cards, with a `+` prefix and the placeholder "Add a card". Enter submits; it clears on success and keeps focus for the next card. It is not hidden behind hover, so a finger can reach it; a desktop pointer gets the same row.
- **Locked lanes have neither affordance** (Scheduled, Running, Review, Archived): the dispatcher or the workflow owns them, matching the desktop's locked columns.
- **Order of the form**: title and description, estimate, assignment (assignee, model), priority, start, workspace, skills, parent, goal mode. The start row keeps its place so the form reads the same when it is opened from a lane and hidden.
- **Workspace labels avoid the server's words**: "Temporary", "Git worktree", "Existing directory", each with the kind spelled in the row's meta only where it helps. The temporary warning is red (`GroupedFooter(error: true)`).
- **The temporary kind is preselected from the board**, and the board's folder is the path field's hint, so the common case is one untouched section.
- **Parent is a menu, not a picker sheet**: one task, titled by its title; an empty entry reads "— no parent —".
- **Goal mode is a switch row** with a one-line explanation, not a bare checkbox.

## Copy

Workspace, Temporary, Git worktree, Existing directory, "This workspace and any files left in it are deleted when the task completes.", Workspace path, "Leave empty to use the board's folder.", Skills, "Skills (optional, comma-separated)", Parent task, "— no parent —", "The task stays blocked until its parent is done.", Goal mode, "The worker keeps going until the task's goal is met.", "Add a card", "New task in {status}", "Add a task to {status}".

## Not checked

No canvas, no rendered artboards, no real device. The Widgetbook use cases for `KanbanQuickAdd` and the create form's lane states are the visual check.
