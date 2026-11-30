# Kanban settings parity

## Design (not run)

The Claude Design canvas was not run for this change: the Artifact tool that builds it is not available in this session. The decisions below are recorded instead, built from the existing Kanban dialogs and the shared settings kit. A canvas can be added later without changing the behaviour.

## Who and why

Someone who runs the board's dispatcher: they pick the orchestrator and default assignee, and they need to see which profile the server really uses and what each profile is for. Owned by the Fleet rules' UI rule: reuse the kit, add states to the catalog, no new component.

## Shared kit

- `GroupedDialog` with Cancel and Save (existing orchestration dialog).
- `GroupedSection`, `GroupedRow`, `GroupedSwitchRow`, `GroupedMenuRow`, `GroupedFooter`.
- `askKanbanText` for editing a description; `GroupedRow.trailing` for the Auto button and its spinner.
- `RunKanbanAction` for error and lost-answer handling.
- `showKanbanDialog` for presentation on every platform.

## Orchestration dialog

Order: the two switches, the two profile pickers, then "Profile descriptions".

- A picker whose saved profile the server resolves elsewhere gets `GroupedMenuRow.warning`: "Resolves to <profile>". It clears when the saved name is chosen again.
- The descriptions group has a header and a footer that says what descriptions do. Each profile is a `GroupedRow`: name with an "Auto" tag beside it when the server wrote the text, description as subtitle (two lines), and a trailing Generate button (44 / 48 / 28 pt by platform). Tapping the row opens the existing text dialog.
- States: inherited profiles, a stale profile, no description, generated description, generating or saving (spinner on that row; both actions disabled there), save failed, generation refused (error line under the group), refresh after a save failed (a reload row that sends nothing).
- On a phone the dialog is a grouped sheet at the existing width; every row is already one column, so nothing stacks specially.

## Board settings

A `GroupedDialog` opened from a board row's menu ("Settings…"):

- Name (one-line text), Description (one line; two at large text), Default folder (one line, monospace-free, with the board's current folder as hint), Project (menu: "No project" plus the live projects).
- The footer says the project's repository becomes the board's default folder unless one is typed.
- States: loading the projects, projects failed (the menu says so and only offers "No project"), every field empty, a refused folder (plugin reason under the group), saving.
- The board row keeps its current look; its caption names the project when one is bound.

## Accessibility

- Each row is one semantics node; the Auto button is a separate button with its own label ("Auto-generate <profile>'s description").
- Status is text, not colour: "Resolves to…", "No description yet", "Auto".
- Text sizes: subtitles wrap to two lines; titles keep one. Check at 2.0 and 3.1.
- Targets: the trailing button keeps the platform minimum.

## Copy added

- "Profile descriptions", "Descriptions guide the decomposer's routing. Tap one to edit it.", "No description yet", "Auto", "Generate", "Resolves to {profile}", "Reload descriptions".
- "Board settings", "Name", "Description", "Default folder", "Project", "No project", "The project's repository becomes the board's default folder unless you type one."

## Platforms

All six app platforms. No native change.

## Not verified

- The canvas and its rendered artboards.
- Real devices.
