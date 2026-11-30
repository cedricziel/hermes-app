# Design

## Context

- The board is built from `KanbanCard` in a phone list or in wide columns (`kanban_screen.dart`). A card's tap opens the task; a long press selected the card on a narrow screen; a finger dragged a wide card after holding, and the phone list dragged by the handle at the card's top right.
- `KanbanTask` carries the id, title, status, assignee, priority, model override and effort the menu needs, so the card menu is a plain-model widget with callbacks.
- `AdaptivePopupMenuButton` already draws the platform's menu: a Cupertino pull-down on iOS, a compact 22-point-row menu on macOS, the Material menu elsewhere, and it opens at the pointer through `AdaptiveMenuController.open(at:)` on macOS.

## Platforms

iOS, Android, macOS, Windows and Linux. No native entitlement, manifest or Xcode change. On iPad and Android tablets the menu follows the touch path; with a trackpad or mouse, a secondary click opens it at the pointer on the desktop platforms and at the card in the iOS pull-down, which has no pointer menu.

## Decisions

- **One menu, three shells.** `KanbanCardMenu` wraps the card and hands `AdaptivePopupMenuButton` the items; the platform picks the presentation. A hidden one-point anchor at the card's top left lets the iOS pull-down and the Material menu open at the card, while a secondary click opens at the pointer on macOS, Windows, Linux and Android with a mouse.
- **The gesture follows the pointer, not the platform.** A secondary click opens the menu at the pointer on macOS, Windows, Linux and Android with a mouse, and at the card in the iOS pull-down. A long press opens it at the card everywhere. On a wide board, a finger now drags by the handle (the same handle the phone list has), so a long press is free for the menu; a mouse or trackpad still drags at once. The handle is shown on iOS and Android at every width and on the phone list on every platform.
- **Selection moves into the menu.** A long press no longer selects, so the menu's "Select" is the card's way into selection mode; "Select tasks" stays in the board menu. In selection mode the menu stays available and omits Select.
- **The menu is the panel's actions, not the panel.** Open, Move to…, Assign to…, Priority… and Model… reuse the panel's pickers; Complete and Block ask for the optional result or reason as the panel does; Archive and Delete ask for the same confirmations. The menu does not edit the title or body, or manage comments, parents, attachments or runs.
- **A long menu is grouped.** Open and Select stand alone; the change rows follow; Complete and Block stand together; Archive and Delete close the group with Delete in the error colour; Copy ID is last.
- **Copy ID is explicit.** It writes only the task id and shows "Task ID copied"; no menu action puts a title or body on the clipboard.

## Observed and tested states

- Menu on a todo card, on a done card (no Complete), on a blocked card (no Block), and in selection mode (no Select).
- Menu opened with a secondary click (at the pointer on the desktop platforms, at the card in the iOS pull-down), with a long press (at the card), on iOS (pull-down), macOS and Material.
- Complete with and without a result typed, Block with and without a reason, Archive and Delete cancelled and confirmed, Copy ID.
- The drag handle on a wide iOS or Android board, and the mouse drag that still starts at once.

## Invariants

- Kanban requests name no profile; the menu's calls use the screen's board.
- A task id on the clipboard is the user's explicit action; nothing else is copied.
- No request is resent automatically. A refused or lost action shows the plugin's reason or "Something went wrong. Try again.", and the board refreshes only after an action that went through.
- No title, body, id or profile name reaches telemetry, logs or breadcrumbs.
