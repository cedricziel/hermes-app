## MODIFIED Requirements

### Requirement: Tasks are created from a form

The system SHALL offer a "New task" form with a title, description, assignee, model, priority, a start of Triage or Todo, a workspace kind and path, a skills list, one parent and goal mode. Creating SHALL call `POST /api/plugins/kanban/tasks` with the selected board, the active tenant, and only the fields that are set. A task without a title SHALL NOT be sent. A refused create SHALL keep the form open with the plugin's reason.

#### Scenario: Create a triage task

- **WHEN** the user enters a title, chooses P2 and creates the task
- **THEN** the request carries the title, priority 2, `triage: true` and `workspace_kind: scratch`, the form closes and the board refreshes

#### Scenario: Missing title

- **WHEN** the user creates a task with an empty title
- **THEN** no request is sent and the form stays open

#### Scenario: Plugin refuses the create

- **WHEN** the plugin answers the create with a refusal
- **THEN** the form stays open and shows the plugin's reason

## ADDED Requirements

### Requirement: The new task form offers the board's ready-made choices

The assignee SHALL offer "Auto (triage picks)" and the profiles and assignees the board knows, and the model SHALL default to "Profile default". The workspace kind SHALL preselect the board's default kind (Temporary when unknown), and the board's folder SHALL be the path hint. The parent SHALL be one of the board's tasks or none. Temporary SHALL warn that the workspace and its leftover files are deleted on completion, and the parent SHALL say the task stays blocked until it is done.

#### Scenario: Create with a workspace, skills, a parent and goal mode

- **WHEN** the user chooses Git worktree, types `/srv/app`, types `docs, release`, picks a parent and turns on goal mode, then creates the task
- **THEN** the request carries `workspace_kind: worktree`, that path, `skills: [docs, release]`, the parent's id and `goal_mode: true`

#### Scenario: Temporary workspace

- **WHEN** the workspace kind is Temporary
- **THEN** the form warns that the workspace and its files are deleted when the task completes, and no path field is offered

### Requirement: A created card lands in its chosen lane

The plugin creates Triage, Ready, or Todo under an open parent, so after the create answers the system SHALL patch the new task to the chosen start when the answer's status differs. A task already in that lane SHALL NOT be patched. A refused move SHALL leave the card where the plugin put it and show the reason. A retry after a move that could not be confirmed SHALL send only the move again, not create a second card.

#### Scenario: Start in Todo

- **WHEN** the user picks Todo and creates a task whose parents are all done
- **THEN** the task is created Ready and then patched to `todo`

#### Scenario: Already in the lane

- **WHEN** the plugin created the task in Todo because a parent is open and the user asked for Todo
- **THEN** no patch is sent

#### Scenario: The move is refused

- **WHEN** the plugin created the task in Todo because a parent is open and the user asked for Ready
- **THEN** the card stays in Todo, the form closes and the plugin's reason is shown

#### Scenario: The move is not confirmed

- **WHEN** the move fails without an answer and the user presses Create again
- **THEN** only the move is sent again and no second card is created

### Requirement: Columns offer adding a card

On a wide board each column that takes a new card (Triage, Todo, Ready, Blocked and Done) SHALL show a header add action and a one-line add row after its cards; Scheduled, Running, Review and the Archived filter SHALL show neither. A narrow screen SHALL show the row after the shown status's cards when that status takes one. The header action SHALL open the form with that column fixed, its title naming the column and its start row hidden.

#### Scenario: Add from a column header

- **WHEN** the user taps the add action in the Ready column's header
- **THEN** the form opens titled "New task in Ready" without a start row

#### Scenario: Locked column

- **WHEN** the board shows the Running column
- **THEN** it has no header add action and no add row

#### Scenario: Narrow screen

- **WHEN** a phone shows the Todo status, which takes new cards
- **THEN** the list ends with an add row, and the Running status has none

### Requirement: The add row creates a title-only card

The add row SHALL take a title and, on Enter, create the card with the tenant filter in force and the board's default workspace kind, then move it into the column. It SHALL keep its text when the create or the move is refused and clear it when the card exists, and SHALL show a progress indicator while its request runs.

#### Scenario: Add from the add row

- **WHEN** the user types "Update the docs" in the Todo column's add row and presses Enter
- **THEN** the card is created in Todo, the row clears, and the board refreshes

#### Scenario: Refused add

- **WHEN** the plugin refuses a quick add
- **THEN** the typed title stays in the row and the plugin's reason is shown
