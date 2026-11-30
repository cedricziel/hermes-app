# Spec Delta

## Purpose

One searchable surface over the keyboard that runs the commands the screen offers and opens the chats, destinations and loaded content a person names, on macOS, Windows, Linux and iPad with a hardware keyboard.

## ADDED Requirements

### Requirement: Entry points and chords

The app SHALL open the palette from a chord, without a pointer: ⌘K on macOS, Ctrl+K on Windows and Linux, and ⌘K on iPadOS with a hardware keyboard. A View menu item, "Command Palette…", SHALL open it on macOS, on iPadOS and in the optional Windows and Linux menu bar, and the Keyboard shortcuts page SHALL list it. While the palette is open, the same chord SHALL close it, as SHALL Escape and a click outside it. The palette SHALL open only in the main window.

#### Scenario: Chord on the Mac

- **WHEN** the main window is key on macOS and the user presses ⌘K
- **THEN** the palette opens with the text field focused and nothing sent

#### Scenario: Chord on Windows and Linux

- **WHEN** the user presses Ctrl+K on Windows or Linux, with or without the optional menu bar shown
- **THEN** the palette opens

#### Scenario: Chord on an iPad

- **WHEN** an iPad with a hardware keyboard shows the chat and the user presses ⌘K
- **THEN** the palette opens, and the View menu offers the same item

#### Scenario: Closing

- **WHEN** the palette is open and the user presses Escape, presses ⌘K or Ctrl+K again, or clicks outside it
- **THEN** it closes and the screen behind it is unchanged

#### Scenario: An iPhone

- **WHEN** the app runs on an iPhone
- **THEN** no chord opens a palette

#### Scenario: A conversation window or the quick panel

- **WHEN** a Mac conversation window or the quick panel is key
- **THEN** no palette opens from it

### Requirement: Command results

The palette SHALL list the commands the screen in front currently offers, as the menu bar defines "offers": the commands of the innermost or latest visible scope whose handler is enabled. It SHALL NOT list a command no visible screen offers. A command that is offered but disabled SHALL appear only when the query matches its label, SHALL be drawn as disabled with no chord, and SHALL NOT run.

#### Scenario: Thread actions for the selected chat

- **WHEN** a chat is selected and the user types "rename"
- **THEN** Rename… is listed with its chord, and running it opens the same rename the Chat menu opens

#### Scenario: A command the screen does not offer

- **WHEN** the Kanban destination is on view and the user searches for a chat action
- **THEN** that action is not listed

#### Scenario: A disabled command

- **WHEN** no chat is selected and the user types "delete"
- **THEN** Delete… is shown disabled, without a chord, and choosing it runs nothing

### Requirement: Command labels and chords

Each command row SHALL show the label the menu shows at that moment, so a toggle reads the state it would change to, and the chord the menu shows on that platform. The palette SHALL run the same action the menu item runs.

#### Scenario: Label follows the chat

- **WHEN** the selected chat is pinned and the user types "pin"
- **THEN** the row reads Unpin and unpins the chat

#### Scenario: The chord matches the menu

- **WHEN** the palette lists New Chat on macOS, on Windows or on an iPad
- **THEN** the row shows the chord the menu bar or the iPad menu shows for it

### Requirement: Destination results

The palette SHALL list the sidebar destinations the server offers (Chats, Bots, Kanban, Schedules, Profiles and Server), and running one SHALL select it exactly as the sidebar row does, once. A destination the server does not offer SHALL NOT be listed. Settings, Keyboard Shortcuts, Connection Details, About and Sign Out… SHALL appear as command results only, so no action is listed twice.

#### Scenario: Jump to the board

- **WHEN** the server offers Kanban and the user runs "Kanban"
- **THEN** the shell selects the Kanban destination once

#### Scenario: A server without schedules

- **WHEN** the server does not offer Schedules and the user types "schedule"
- **THEN** the Schedules destination is not among the results

#### Scenario: No duplicate rows

- **WHEN** the user types "settings"
- **THEN** Settings… appears once, as a command, and not again as a destination

### Requirement: Chat results

Chat results SHALL come from the session search the sidebar already uses. A row SHALL show the chat's title, its profile when the search reports one and the matching text, and running it SHALL open that chat exactly as a sidebar search result does.

#### Scenario: Find a chat by its text

- **WHEN** the user types a query and a chat matches
- **THEN** the chat is listed with its title, profile and matching text, and running it opens that chat

#### Scenario: A chat that no longer exists

- **WHEN** a result's chat was deleted before the user ran the row
- **THEN** opening it reports what the sidebar reports and sends nothing else

### Requirement: Chat search lifecycle

The palette's chat search SHALL use the same profile scope as the sidebar, send nothing for a blank query, debounce typing and keep one search in flight. A server that does not serve the route SHALL show no chat results and SHALL NOT report an error. Closing the palette SHALL discard an answer that arrives afterwards.

#### Scenario: An old server

- **WHEN** the server answers that session search does not exist
- **THEN** the palette shows its other results, no error and no retry

#### Scenario: Closing while a search is out

- **WHEN** the palette closes before the search answers
- **THEN** nothing opens and no later result is shown

#### Scenario: Typing quickly

- **WHEN** the user types several characters without pausing
- **THEN** at most one search is sent for the settled query

### Requirement: Loaded content results

The palette SHALL list Kanban cards, schedules, skills and profiles from what their screens have already loaded in this session, and SHALL send no request to load them. Running a row SHALL open the item the way that screen opens it.

#### Scenario: A board card

- **WHEN** the Kanban board is loaded and the user types part of a card title
- **THEN** the card is listed with its column and running it opens that card

#### Scenario: A skill and a profile

- **WHEN** the skills list and the profiles page are loaded and the user types one of their names
- **THEN** each is listed under its own group and opens its screen

### Requirement: Content not loaded yet

A screen that has not been visited SHALL contribute no rows and SHALL send no request. A source that is on screen but has not loaded its data yet SHALL contribute no rows and one line saying it is still loading. The palette SHALL NOT load a source itself.

#### Scenario: Not visited yet

- **WHEN** the user has not opened Kanban this session and types a card title
- **THEN** no card is listed, no line is added for Kanban, and no request is sent

#### Scenario: Still loading

- **WHEN** the Kanban screen is open and its board has not loaded
- **THEN** the Content group shows one line saying it is still loading

#### Scenario: No request for content

- **WHEN** the palette opens for the first time after launch
- **THEN** no request is sent for board cards, schedules, skills or profiles

### Requirement: Filtering and grouping

The palette SHALL match a query against a row's label and detail, case- and diacritic-insensitively, by word prefix, and SHALL show exact label matches first. An empty query SHALL show commands only. The first row SHALL be selected when the list is not empty. Results SHALL be grouped as Commands, Destinations, Chats and Content, in that order, and SHALL be capped at 50 rows in total with a group that was cut saying how many it shows.

#### Scenario: Nothing matches

- **WHEN** the query matches nothing
- **THEN** the list says so and Enter runs nothing

#### Scenario: A large group

- **WHEN** more than the per-group cap matches in one group
- **THEN** the group shows its cap and a line saying how many it shows

#### Scenario: An empty query

- **WHEN** the palette opens before anything is typed
- **THEN** it lists commands only

### Requirement: Running a result

↑ and ↓ SHALL move the selection with wraparound, Enter SHALL run the selected row, and a pointer SHALL select and run a row. Running a row SHALL close the palette first, so the command acts on the screen it was opened from, and SHALL run it once.

#### Scenario: Selection with arrows

- **WHEN** the user presses ↓ twice and Enter
- **THEN** the third row runs once and the palette closes

#### Scenario: A command that asks

- **WHEN** the user runs Delete… from the palette
- **THEN** the chat's delete confirmation appears, and nothing is deleted without it

### Requirement: Keyboard and screen-reader behaviour

The text field SHALL keep focus while ↑ and ↓ move the selection, and ← and → SHALL move the caret rather than the selection. The field SHALL be a polite live region that says how many results match. The selected row SHALL be announced with its label, its group and its chord when it has one. Every row SHALL be mirrored in the accessibility tree with the same label, group and chord. The palette SHALL honour reduced motion and the largest text size without cutting a label.

#### Scenario: Typing and moving

- **WHEN** the user types a query and presses ↓
- **THEN** the caret stays in the field and the second result is announced with its group and chord

#### Scenario: Largest text

- **WHEN** the app's text size is at its largest
- **THEN** every row and the field are fully readable, and the list scrolls rather than cutting a label

### Requirement: App Lock and privacy

The palette SHALL NOT open while App Lock covers the app, SHALL close and drop its results if the lock engages while it is open, and SHALL NOT put a chat title, matching text, card title, schedule, skill, profile or query into a breadcrumb, span, log event, preference or file. It SHALL NOT be part of the surface snapshot or the app-switcher cover. The typed query SHALL be sent only to the chat search and SHALL never be logged.

#### Scenario: Lock while open

- **WHEN** App Lock engages while the palette shows chat and card results
- **THEN** the palette closes, its rows are dropped, and unlocking shows it closed

#### Scenario: No content in telemetry

- **WHEN** a result is run
- **THEN** the recorded breadcrumb holds the result's kind and a position bucket only, never its label, id, title or query

### Requirement: Server compatibility

The palette SHALL depend on no Hermes route, RPC method or minimum version beyond the session search the sidebar already uses. Every command and content result SHALL work on the oldest Hermes the app supports, apart from chat search, which follows that route's existing availability.

#### Scenario: The oldest supported server

- **WHEN** the app is connected to the oldest Hermes it supports
- **THEN** the palette opens, lists commands and destinations, and offers no chat results without an error
