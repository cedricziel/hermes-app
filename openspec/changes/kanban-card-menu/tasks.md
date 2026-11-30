# Tasks

One pull request, in two layers: the plain-model menu in the catalog first, then
the screen wiring. Every behaviour task starts with a failing test.

## 1. The menu and its data

- [x] 1.1 `KanbanBoardController.moveTask` carries an optional block reason and result in the same `PATCH`, and still previews the move before the server answers. Test: Complete and Block send `block_reason` and `result`.
- [x] 1.2 A shared model picker (`lib/src/kanban/widgets/`) used by the task panel and the card menu: the model options, the picker, and the free-text fallback. The panel's behaviour is unchanged; a test drives both callers.
- [x] 1.3 `KanbanCardMenu` plain-model widget: Open, Select, Move to…, Assign to…, Priority…, Model…, Complete, Block, Archive, Delete, Copy ID; the three absent items; a long press opens it at the card and a secondary click at the pointer. Widget tests on iOS, macOS and Material.
- [x] 1.4 Widgetbook use cases (todo, done, blocked, selecting) before the screen uses the widget; `test/widgetbook_test.dart` for the folder.
- [x] 1.5 English and German strings for Open, Select, Copy ID and the copied notice.

## 2. The board

- [x] 2.1 The card is wrapped in the menu; Open and Select do what the card's tap and the board menu do; Copy ID writes the id and shows the notice. Tests through the screen.
- [x] 2.2 Move to…, Assign to…, Priority… and Model… open the panel's pickers and send one `PATCH`; Complete and Block ask for the optional result or reason; Archive and Delete ask for their confirmations, close the Mac inspector when it shows the task, and refresh. Tests for the request bodies and a cancelled confirmation.
- [x] 2.3 A long press opens the menu instead of selecting; selection starts from the menu's Select (board menu unchanged). The tests that long-pressed to select move to the menu.
- [x] 2.4 On a wide board a finger drags by the handle on iOS and Android, while a pointer still drags at once; the handle is absent from desktop columns. Tests for the handle drag, the unchanged pointer drag and the long press opening the menu.
- [x] 2.5 The `arch.gesture-detector-without-focus` allowlist gains the card menu class with its "over a focusable control" reason.

## 3. Records and checks

- [x] 3.1 `docs/design-briefs/kanban-card-menu.md` records the decisions (the design pass could not run: the Claude Design tool is not available in this session).
- [x] 3.2 The Kanban spec delta describes the menu, the selection entry and the touch handle.
- [x] 3.3 `dart format`, `flutter analyze`, `dart run tool/style_score.dart --area kanban`, the touched Kanban tests, the l10n layout and fallback tests, the widgetbook folder and the workflow tests that walk the board. Looked at the workflow screenshots and rendered the open menu for iOS, macOS and Material.
- [ ] 3.4 The full `flutter test` suite runs in CI; no real device has shown the menu yet.
