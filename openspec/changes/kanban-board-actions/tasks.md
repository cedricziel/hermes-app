# Tasks

## 1. Catalog

- [x] 1.1 `KanbanBoardSwitcher` use cases: the open board, no boards yet, a long name.
- [x] 1.2 `KanbanNewBoardDialog` use cases: empty, typed, and a name that leaves no slug; the opener through its route.
- [x] 1.3 `KanbanBoardMenu` use case with no boards.

## 2. Implementation

- [x] 2.1 Add `New board…` to the board menu and route it from the phone app bar and the Mac toolbar.
- [x] 2.2 Replace the new-board alert with `KanbanNewBoardDialog` (grouped form, slug preview, inline error, Enter submits).
- [x] 2.3 Create from the switcher, then open the new board; the boards page keeps its list flow.
- [x] 2.4 Show the open board's name in an outlined pill in the Mac toolbar and drop it from the subtitle.
- [x] 2.5 Keep the switcher available before the board list arrives, and retry the list when the boards page opens.

## 3. Checks

- [x] 3.1 Tests: switcher names the board and offers both entries; the menu creates and opens a board; the boards form posts the derived slug, refuses an empty slug, and shows the plugin's refusal.
- [x] 3.2 Workflows and screenshots: `kanban_extras_workflow_test` (new-board form, invalid name), `kanban_workflow_test`, `kanban_forms_workflow_test`, `kanban_mac_inspector_test`.
- [x] 3.3 `flutter analyze`, `dart format`, the l10n and architecture suites, and the style ratchet.
