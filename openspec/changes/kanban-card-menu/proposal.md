# Proposal

## Why

A board card opens the task, and that is all it does. Every other action a task offers — move, assign, priority, model, complete, block, archive, delete — is two or three steps away behind the task panel, so tidying a board of a dozen cards means opening and closing a dozen panels. The platform conventions for acting on an item without opening it already exist elsewhere in the app: a right-click on macOS and the desktop platforms, a long press on touch.

## What Changes

- A card gains the platform's context menu. A secondary click opens it at the pointer where the platform has a pointer menu (and at the card in the iOS pull-down); a long press opens it at the card.
- The menu offers Open, Select, Move to…, Assign to…, Priority…, Model…, Complete, Block, Archive, Delete and Copy ID. Complete and Block ask for the optional result or reason first; Archive and Delete ask for confirmation; Copy ID writes the task's id to the clipboard and says so.
- Complete is absent for a task that is done, Block for one that is blocked, Select while several tasks are being selected, and Move to… leaves out the status the task is already in.
- Selection mode is now entered from the card's menu ("Select") instead of a long press on a narrow screen; the board menu's "Select tasks" stays.
- On a wide board a finger drags a card by the handle at its top right, as a narrow screen already does, so a long press on touch opens the menu rather than starting a drag. A mouse or trackpad still drags a card at once.

Not in this change:

- A keyboard shortcut or a menu-bar command for the card menu.
- Submenus for Move to…, or a separate menu for several selected cards.
- Editing the title or description from the card menu; the task panel keeps those.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `kanban`: a card's context menu, and the drag and selection gestures it takes over on touch.

## Impact

- Code: `lib/src/kanban/widgets/kanban_card_menu.dart` (new), `kanban_card.dart` (the long-press callback moves to the menu), `kanban_card_drag.dart` (touch columns drag by the handle), `kanban_screen.dart` (the menu's actions and selection entry), `kanban_board_controller.dart` (a move carries a block reason or result), a shared model picker for the panel and the menu, `lib/src/widgets/adaptive_popup_menu_button.dart` (a secondary click opens at the pointer on Material too), Widgetbook use cases, and the localization files.
- Backend: no new route. `PATCH /api/plugins/kanban/tasks/{id}` carries the status with `block_reason` or `result`; `DELETE` and the bulk archive are the existing calls.
- Security and privacy: the task id goes to the system clipboard only when the user asks for it. No title, body or id is logged or put in telemetry.
- Observability: none new. A refused action already ends in the shared Kanban error notice; the menu adds no span, log event or breadcrumb.
