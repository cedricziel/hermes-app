## ADDED Requirements

### Requirement: A board is named in a form

The board switcher's "New board…" and the boards page's New board SHALL open one grouped form with a name field, the slug under it, Cancel and Create. Create SHALL stay disabled, with the reason under the field, while the name leaves no slug, a slug longer than 64 characters, or one a known board uses. Enter SHALL create a valid name; from the switcher the newest submitted board SHALL open, and from the boards page the list SHALL reload. The plugin's refusal SHALL be shown.

#### Scenario: Name a board from the switcher

- **WHEN** the user chooses "New board…", types "Q3 Launch" and creates it
- **THEN** the plugin receives `slug: q3-launch` and `name: Q3 Launch`, and that board opens

#### Scenario: Name leaves no slug

- **WHEN** the typed name has no letter or digit
- **THEN** Create is disabled, the reason is shown under the field, and nothing is sent

#### Scenario: Name already taken

- **WHEN** the name derives the slug of a board the app knows, such as "Default"
- **THEN** Create is disabled and the form says the board exists, so the existing board is not renamed or reused

#### Scenario: Name too long

- **WHEN** the name derives a slug longer than 64 characters
- **THEN** Create is disabled and the form explains the limit

### Requirement: A board is created only from a known list

The New board form SHALL open only after a successful board-list read and any list refresh already in flight has answered, reading the list first when it has never loaded; when that read fails or its answer carries no usable board list, no form opens and the app says the board names could not be checked.

#### Scenario: The board list never loaded

- **WHEN** the board-list read fails and the user chooses New board
- **THEN** no form opens, the app says the names could not be checked, and nothing is sent

#### Scenario: The list answer has no board list

- **WHEN** the board-list request answers without a `boards` array
- **THEN** it counts as unreadable like a failure, and no form opens

#### Scenario: A refresh is in flight

- **WHEN** the manager starts a list refresh and the user chooses New board before it answers
- **THEN** the form opens only after that answer, and validates against it

### Requirement: A board name is reserved until the list shows it

A submitted slug SHALL stay reserved until the loaded list shows it, so the same name is not posted twice, and SHALL be freed only when the plugin refuses the request with a 4xx. A lost or 5xx answer SHALL be reported as unconfirmed, with the name kept. A 2xx SHALL count as created only when its body names the submitted slug; any other 2xx SHALL be reported as unconfirmed too. Of two submissions before either answers, only the newer SHALL open its board. A create SHALL reload the board list.

#### Scenario: The same name twice

- **WHEN** the user submits "Alpha" and then "Alpha!" before the list shows the board
- **THEN** the second form refuses the name and only one create is sent

#### Scenario: The 2xx names another board

- **WHEN** a 2xx answer does not acknowledge the submitted slug
- **THEN** the app reports the create as unconfirmed and keeps the name reserved

#### Scenario: The create answer is lost

- **WHEN** the create's answer is lost or a 5xx comes back
- **THEN** the app says it could not confirm the board was created, and the name stays reserved

#### Scenario: Two boards submitted before an answer

- **WHEN** the user submits one new board and then another before the first answer arrives
- **THEN** only the newer board opens, and both appear in the list

### Requirement: The Mac board switcher names the open board

The Mac toolbar's board switcher SHALL show the open board's name beside the board glyph inside a hairline outline, and SHALL have the tooltip and accessible name "Switch board". Its menu SHALL list every board with its task count and a check on the open one, then "New board…" and "Manage boards…". The switcher SHALL be offered even before the board list has arrived.

#### Scenario: Open board named in the toolbar

- **WHEN** the "Default" board is open on macOS
- **THEN** the switcher reads "Default", its menu marks it as open, and the entries "New board…" and "Manage boards…" follow the boards

## MODIFIED Requirements

### Requirement: Board data is read from the plugin's REST routes

The system SHALL load the board with `GET /api/plugins/kanban/board` (`board`, `tenant`, `include_archived`) and the board list with `GET /api/plugins/kanban/boards`. Bodies SHALL be parsed leniently: missing or malformed fields fall back to defaults and non-object task or column entries are skipped. A board carries its columns, tenants, assignees and `latest_event_id`; a task carries an id, a title, a status and optional details.

#### Scenario: Initial load

- **WHEN** the Kanban page opens
- **THEN** the app requests the board list first, selects the remembered board (or, when there is none or it no longer exists, the board flagged as current), and then requests that board

#### Scenario: Board list request fails

- **WHEN** the board list cannot be loaded but the board itself can
- **THEN** the board is shown with a board switcher that offers "New board…" and "Manage boards…", and opening the manager reads the list again

#### Scenario: Sparse task row

- **WHEN** the server sends a task without optional fields
- **THEN** the task is shown with its id and title and without the optional details

### Requirement: The Mac board has a unified toolbar

On macOS the Kanban page SHALL show the 52-point Mac toolbar instead of the app bar: the title "Kanban" with a subtitle of the profile filter ("all profiles" when none) and the number of tasks shown, New Task (tooltip "New Task ⌘N"), a "Filter by profile" menu, the board switcher, a separator, the inspector toggle (tooltip "Hide Inspector ⌥⌘I" or "Show Inspector ⌥⌘I", filled while the inspector is shown) and a "More" menu. The floating New task button SHALL NOT be shown. While the page is in front, Command-N SHALL open the new task form. Selection mode keeps its own bar.

#### Scenario: Toolbar on a Mac

- **WHEN** the board "Default" with two tasks is shown on macOS with no profile filter
- **THEN** the toolbar reads "Kanban" and "all profiles · 2 tasks", names "Default" in its switcher, and shows no floating New task button

#### Scenario: New task from the keyboard

- **WHEN** the user presses Command-N on the Mac board
- **THEN** the new task form opens
