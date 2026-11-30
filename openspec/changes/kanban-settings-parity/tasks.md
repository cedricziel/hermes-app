# Tasks

One PR. Each task ends with the tests that name the behaviour it adds.

## 1. Models and repository

- [x] 1.1 `KanbanOrchestration` reads `resolved_orchestrator_profile` and `resolved_default_assignee`. `KanbanProfile` reads `name`, `description`, `description_auto` and `is_default`. `KanbanBoardInfo` reads `description`, `project_id` and `project_name`; `KanbanProject` reads `id` and `name`.
- [x] 1.2 `KanbanRepository.loadProfileRoster`, `saveProfileDescription` and `generateProfileDescription` (the last returns the plugin's reason when it declines). `loadProjects`. `createBoard` and `renameBoard` send description, folder and project. Tests at the fake server for each shape and body.

## 2. Orchestration dialog

- [x] 2.1 A resolved-to warning under a profile picker only when the resolved profile differs from the saved one.
- [x] 2.2 A "Profile descriptions" group: each profile with its description (or "No description yet") and an Auto tag; a row opens the text dialog and saves; a trailing Auto button generates with a per-row spinner. A refusal shows one error line. Widgetbook use cases before the dialog uses it.
- [x] 2.3 The dialog loads the roster, falls back to the assignee names when it cannot, and reloads it after a save or a generation.

## 3. Board settings

- [x] 3.1 `KanbanBoardSettingsDialog`: name, description, default folder and project rows from plain models, with a project menu and the plugin's folder hint. Widgetbook use cases first.
- [x] 3.2 The board row gets "Settings…"; the dialog sends only changed fields (an emptied text as `""`), refreshes the list on success and keeps the plugin's refusal shown.
- [x] 3.3 A board row names its project when it has one.

## 4. Records and checks

- [x] 4.1 Localization in English and German for every new string.
- [x] 4.2 German widget test and workflow screenshots for the new states; `openspec validate --strict`; format, analyze, the repository, dialog, board and workflow tests.
