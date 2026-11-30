## MODIFIED Requirements

### Requirement: Triage helpers, reclaim, dispatcher and orchestration

For a task in Triage the system SHALL offer Decompose and Specify (`POST .../decompose` and `.../specify`). These run a language model on the server and report a refusal in the response body rather than as an HTTP error, so the system SHALL show the reason of a declined helper and SHALL only refresh the board when the helper succeeded, saying how many tasks a decomposition produced. For a running task the system SHALL offer Reclaim (`POST .../reclaim`) after a confirmation. The board menu SHALL offer "Run dispatcher now" (`POST /api/plugins/kanban/dispatch`) and "Orchestration…", a dialog for the server's auto-decompose and child-promotion switches and its orchestrator profile and default assignee (`GET` and `PUT /api/plugins/kanban/orchestration`). Saving orchestration SHALL send only the settings that changed.

#### Scenario: Helper declines

- **WHEN** Specify is answered with `ok: false` and a reason
- **THEN** the reason is shown and the task is left as it was

#### Scenario: Toggle one setting

- **WHEN** the user turns off auto-decompose and saves
- **THEN** the request carries only `auto_decompose: false`

#### Scenario: A configured profile resolves elsewhere

- **WHEN** the saved orchestrator profile no longer exists and the server resolves it to the active profile
- **THEN** the picker keeps the saved name and says which profile it resolves to

#### Scenario: Edit a profile description

- **WHEN** the user opens a profile's description in the orchestration dialog, changes it and confirms
- **THEN** `PATCH /api/plugins/kanban/profiles/{name}` carries the new text and the row shows it

#### Scenario: Generate a profile description

- **WHEN** the user presses Auto on a profile without a description
- **THEN** `POST /api/plugins/kanban/profiles/{name}/describe-auto` asks to overwrite, and the generated text appears in the row

#### Scenario: The describer refuses

- **WHEN** the describe route answers `ok: false` with a reason
- **THEN** that reason is shown under the profile list and the row keeps its description

## ADDED Requirements

### Requirement: A board's settings can be changed

The board list SHALL offer a "Settings…" action for each board that opens a dialog for its name, description, default folder and project. Saving SHALL send only the fields that changed with `PATCH /api/plugins/kanban/boards/{slug}`, an emptied description or folder as an empty string, and an unbound project as an empty `project_id`. A refusal SHALL keep the dialog open with the plugin's reason.

#### Scenario: Change one field

- **WHEN** the user changes only the description and saves
- **THEN** the request carries `description` and no other field

#### Scenario: Clear the folder

- **WHEN** the user empties the default folder and saves
- **THEN** the request carries `default_workdir: ""`

#### Scenario: The folder does not exist

- **WHEN** the plugin refuses the folder because it is not an existing directory
- **THEN** the dialog stays open and shows the plugin's reason

### Requirement: A board can be scoped to a project

The project choices SHALL come from `GET /api/plugins/kanban/projects` and offer "No project" as well. A board's project SHALL be named in its row in the list.

#### Scenario: Scope a board to a project

- **WHEN** the user picks a project and saves
- **THEN** the request carries that `project_id` and the board's row names the project
