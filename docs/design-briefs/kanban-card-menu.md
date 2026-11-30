# Kanban card menu

## Who and why

Someone tidying a board: moving a card back to Todo, marking one done, blocking
one that waits on another person, or giving one an assignee. Today that means
opening the task panel and closing it again for each card. Every desktop and
mobile platform already has a convention for acting on an item without opening
it, and the app uses it on list rows (`RowActions`) and chat attachments (the
Mac context menu).

## The shared kit

- `AdaptivePopupMenuButton` / `AdaptiveMenuItem`: the Cupertino pull-down on
  iOS, the compact 22-point-row menu on macOS, the Material menu elsewhere,
  with `RingMenuEntry` keyboard rings and the destructive colour.
- `KanbanTaskChoiceDialog`, `askKanbanText`, `confirmKanban`,
  `showKanbanDialog`: the task panel's pickers, note fields and confirmations.
- `pickKanbanTaskModel`: the model picker the task panel uses, now shared.
- Existing strings; four new ones (`Open`, `Select`, `Copy ID`, `Task ID
copied`) in English and German.

## Decisions

- **One menu, three shells.** The card is wrapped by `KanbanCardMenu`, which
  hands `AdaptivePopupMenuButton` the items. A hidden one-point anchor at the
  card's top left gives the iOS pull-down and the Material menu a place to open
  from; a secondary click opens at the pointer on macOS, Windows, Linux and
  Android with a mouse, and at the card in the iOS pull-down.
- **A long press opens the menu; it no longer selects.** Selection moves to the
  menu's `Select`, and the board menu keeps `Select tasks`. On a wide board a
  finger now drags by the handle at the card's top right, as the phone list
  already does; the handle shows on every board but the Mac's, so the long
  press is free. A mouse or trackpad still drags a card at once.
- **The card's tap is unchanged.** It still opens the task (the inspector on
  macOS), so the menu is the second path, not a replacement.
- **The menu is the panel's quick actions, not the panel.** Open, Move to…,
  Assign to…, Priority…, Model…, Complete, Block, Archive, Delete, Copy ID.
  Title, body, comments, parents, attachments and runs stay in the panel.
- **Complete and Block keep the panel's questions.** Complete asks for the
  optional result and Block for the optional reason before the `PATCH`.
- **Delete is the only red item.** Archive asks for its confirmation but is not
  destructive in colour, as in the panel's footer.
- **A long menu is grouped.** Open and Select; the change rows; Complete and
  Block; Archive and Delete; Copy ID. Items that cannot apply (Complete on a
  done task, Block on a blocked one, Select while selecting) are absent rather
  than disabled, because a menu that cannot do them is shorter to read.
- **Copy ID only copies the id**, never the title or body, and says
  "Task ID copied". The task header carries the same Copy ID button, so the
  action has a keyboard path through Open.

## Accessibility

The card's own InkWell keeps its focus ring and Enter/Space path to the task.
The menu is a pointer-only extra path over that focusable card, so every action
in it is also reachable by opening the task, where the panel's own Copy ID
button and every row take the keyboard, and Select is in the board menu; the
`arch.gesture-detector-without-focus` allowlist records that reason. Menu items
take the platform's own focus ring through `AdaptivePopupMenuButton`.

## Platforms

iOS, Android, macOS, Windows and Linux. No native entitlement, manifest or
Xcode change. iPad and Android tablets follow the touch path; with a trackpad or
mouse the menu opens at the pointer on the desktop platforms and at the card in
the iOS pull-down.

## Design pass

Not run: the Claude Design tool is not available in this session. This brief
records the decisions instead. The menu adds no new visual component: it is the
app's existing adaptive menu with the task panel's existing labels.
