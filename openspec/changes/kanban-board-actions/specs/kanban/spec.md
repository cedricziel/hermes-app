## ADDED Requirements

### Requirement: A board is named in a form

The board switcher's "New board…" entry and the boards page's New board action SHALL open one grouped form with a name field, the slug the plugin will use under it, Cancel and Create. Create SHALL be disabled until the name leaves a slug, and the form SHALL say under the field why a name leaves none. Enter SHALL create when the name is valid. A created board SHALL open when the form came from the switcher; from the boards page the list SHALL reload instead. The plugin's refusal SHALL be shown.

#### Scenario: Name a board from the switcher

- **WHEN** the user chooses "New board…", types "Q3 Launch" and creates it
- **THEN** the plugin receives `slug: q3-launch` and `name: Q3 Launch`, and that board opens

#### Scenario: Name leaves no slug

- **WHEN** the typed name has no letter or digit
- **THEN** Create is disabled, the reason is shown under the field, and nothing is sent

### Requirement: The Mac board switcher names the open board

The Mac toolbar's board switcher SHALL show the open board's name beside the board glyph inside a hairline outline, and SHALL have the tooltip and accessible name "Switch board". Its menu SHALL list every board with its task count and a check on the open one, then "New board…" and "Manage boards…". The switcher SHALL be offered even before the board list has arrived.

#### Scenario: Open board named in the toolbar

- **WHEN** the "Default" board is open on macOS
- **THEN** the switcher reads "Default", its menu marks it as open, and the entries "New board…" and "Manage boards…" follow the boards

## MODIFIED Requirements

### Requirement: The Mac board has a unified toolbar

On macOS the Kanban page SHALL show the 52-point Mac toolbar instead of the app bar: the title "Kanban" with a subtitle of the profile filter ("all profiles" when none) and the number of tasks shown, New Task (tooltip "New Task ⌘N"), a "Filter by profile" menu, the board switcher, a separator, the inspector toggle (tooltip "Hide Inspector ⌥⌘I" or "Show Inspector ⌥⌘I", filled while the inspector is shown) and a "More" menu. The floating New task button SHALL NOT be shown. While the page is in front, Command-N SHALL open the new task form. Selection mode keeps its own bar.

#### Scenario: Toolbar on a Mac

- **WHEN** the board "Default" with two tasks is shown on macOS with no profile filter
- **THEN** the toolbar reads "Kanban" and "all profiles · 2 tasks", names "Default" in its switcher, and shows no floating New task button

#### Scenario: New task from the keyboard

- **WHEN** the user presses Command-N on the Mac board
- **THEN** the new task form opens
