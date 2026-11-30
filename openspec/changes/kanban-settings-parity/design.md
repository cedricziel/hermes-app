# Design

## Context

Read from the Hermes source at `a428f53`, the revision `openrpc/HERMES_REF` pins.

- `GET /api/plugins/kanban/orchestration` answers `orchestrator_profile`, `default_assignee` (the configured values, empty when inherited), `auto_decompose`, `auto_promote_children`, `resolved_orchestrator_profile`, `resolved_default_assignee` and `active_profile`. A configured profile that does not exist resolves to the active profile.
- `GET /api/plugins/kanban/profiles` answers `{"profiles": [{name, description, description_auto, is_default, skill_count}]}`. `PATCH .../profiles/{name}` writes a description with `description_auto: false`; `POST .../profiles/{name}/describe-auto` generates one with `{"overwrite": bool}` and answers `{ok, reason, description}` without an HTTP error when it refuses.
- `PATCH /api/plugins/kanban/boards/{slug}` takes `name`, `description`, `icon`, `color`, `default_workdir`, `project_id`. An empty string clears a value; a `default_workdir` must be an existing absolute directory; a project mirrors its primary path into the folder unless the caller sends one.
- `GET /api/plugins/kanban/projects` answers `{"projects": [{id, slug, name, primary_path, icon, color}]}` for live projects.
- The web dashboard's orchestration panel shows the resolved profiles and offers per-profile description editing with an auto button. Its board Settings dialog carries name, description and default project directory plus a project badge.

## Decisions

- **Resolution is shown when it differs.** The picker keeps the configured value, and a warning line under it reads "Resolves to <profile>" only when the server resolves it to another name. An empty value keeps the existing "Active profile (<name>)" label. Showing the resolved name always would duplicate that label.
- **Descriptions live with the pickers that use them.** The orchestration dialog lists the roster after the profile pickers, with each description as a row's subtitle. A row opens the existing text dialog to edit; a trailing "Generate" button asks the server for one, with a spinner on that row while it works and both of its actions disabled. A failed save or generation shows one error line under the group. A save that went through but whose list refresh failed shows a reload row that reads the list again and sends no write.
- **Saves stay per action.** Descriptions are written when edited or generated, not on Save; Save keeps sending only the changed orchestration knobs. That keeps one request per user action and avoids resending a description the plugin refused.
- **Board settings are one dialog with four rows.** Name, description, default folder and project. The folder hint is the board's current folder; empty clears it. The project menu offers "No project" plus the live projects; the server mirrors the project's path into the folder. Only changed fields are sent, so an unrelated save cannot clear a value.
- **The board list says the project.** A board's row caption names its project when it has one, so the binding is visible without opening Settings.

## Observed and tested states

- Orchestration: inherited profiles, a stale profile that resolves elsewhere, a profile without a description, an auto-generated description, a description being generated, a failed description save, a failed generation.
- Board settings: every field empty, every field set, a folder the plugin refuses (not absolute or missing), a project chosen, saving one field only.

## Invariants

- Kanban requests name no profile.
- Descriptions, paths and project ids are server text; they stay in screen state and are never logged, stored or put in telemetry.
- A save is sent once; a lost answer is not resent automatically.
