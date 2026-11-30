## MODIFIED Requirements

### Requirement: Cards move between columns by dragging

Cards SHALL move between statuses by dragging. On a wide board a pointer drags a card at once, and a finger drags it by the handle at its top right. A narrow screen lists cards with the same handle, which shows every droppable status over the list. Statuses that are not user-settable (`running`, `archived`) SHALL NOT accept a drop. The card SHALL show in its new status as soon as it is dropped; the board is refetched afterwards, so a refused move puts the card back and shows the reason.

#### Scenario: Drag to Blocked

- **WHEN** the user drags a Todo card onto the Blocked column
- **THEN** the task is patched with status `blocked`

#### Scenario: Drag on a phone

- **WHEN** the user drags a card by its handle onto "Blocked" in the statuses shown while dragging
- **THEN** the task is patched with status `blocked` and the statuses disappear

#### Scenario: Card shows in its new column at once

- **WHEN** the user drops a card on a column and the plugin has not answered yet
- **THEN** the card is already in that column and the column counts have changed

### Requirement: Several tasks can be changed at once

Selection mode SHALL start from the board menu ("Select tasks") or a card's menu ("Select"). Tapping a card toggles it; the app bar shows the count, and a bar offers Move, Assign, Priority, Effort and Archive (after confirmation) through `bulk`. Effort offers Profile default or Minimal to Ultra, sent as `reasoning_effort` (Profile default as `clear_reasoning_effort: true`). Refused tasks stay selected with the reason; otherwise selection ends. Tasks that leave the board are dropped.

#### Scenario: Partial failure

- **WHEN** a bulk archive of two tasks is refused for one of them
- **THEN** a message says 1 of 2 could not be changed, and only the refused task stays selected

#### Scenario: Raise the effort of several tasks

- **WHEN** the user selects two tasks, taps Effort and picks High
- **THEN** one bulk request carries both ids and `reasoning_effort: "high"`

## ADDED Requirements

### Requirement: A card has a context menu

A card SHALL offer a context menu: a secondary click opens it (at the pointer on the desktop platforms; at the card in the iOS pull-down), a long press at the card. It SHALL offer Open, Select, Move to…, Assign to…, Priority…, Model…, Complete, Block, Archive, Delete and Copy ID. Select SHALL be absent in selection mode.

#### Scenario: Secondary click on a Mac

- **WHEN** the user right-clicks a card on the macOS board
- **THEN** the card's menu opens at the pointer with Open and Select at its top

#### Scenario: Long press on a phone

- **WHEN** the user long-presses a card on a phone
- **THEN** the card's menu opens and no task is selected until Select is chosen

#### Scenario: Select starts selection

- **WHEN** the user chooses Select on a card
- **THEN** selection mode starts with that task selected

### Requirement: A card's menu omits what cannot apply and confirms what removes

Complete SHALL be absent for a done task, Block for a blocked one, and Move to… SHALL leave out the current status. Complete and Block ask for the optional result or reason first; Archive and Delete ask for confirmation; Copy ID writes the task id to the clipboard and says so.

#### Scenario: Block asks why

- **WHEN** the user chooses Block and types "Waiting on design"
- **THEN** the task is patched to `blocked` with that block reason

#### Scenario: Complete asks for a result

- **WHEN** the user chooses Complete and confirms without typing a result
- **THEN** the task is patched to `done` with no result

#### Scenario: Delete asks first

- **WHEN** the user chooses Delete and cancels the confirmation
- **THEN** no request is sent and the card stays

#### Scenario: Copy the id

- **WHEN** the user chooses Copy ID
- **THEN** the task's id is on the clipboard and a message says "Task ID copied"

#### Scenario: A done card has no Complete

- **WHEN** the user opens the menu of a task in Done
- **THEN** it offers no Complete, and opening a blocked task's menu shows no Block
