# Tasks

Status: code, tests, OpenSpec change and design record in one PR. Design canvas not reachable from this session: the brief is `docs/design-briefs/skills-lock-and-updates.md`, and running the Claude Design pass is the owner's step. No OpenAPI change: the three operations are already in the generated client at the pinned revision (`lockSkillApiSkillsLockPut`, `listSkillHubUpdatesApiSkillsHubUpdatesGet`, `updateSkillsHubApiSkillsHubUpdatePost`). Every behaviour task starts with a failing test.

## 1. Data

- [x] 1.1 `HermesSkill.locked` from the row's `locked` flag (missing or non-bool reads unlocked) and `HermesSkillsRepository.setLocked` through `lockSkillApiSkillsLockPut`, mapping a 4xx `detail` to the existing `SkillsRejected`. Tests in `test/hermes_skills_repository_test.dart`.
- [x] 1.2 `SkillHubUpdate` and `HermesSkillsHubRepository.updates` through `listSkillHubUpdatesApiSkillsHubUpdatesGet`, skipping rows without a name, a bare 404 as `SkillsUnsupported`. Tests in `test/hermes_skills_hub_repository_test.dart`.

## 2. Controllers

- [x] 2.1 `SkillsController.setLocked`: optimistic, serialized one write at a time, rollback on failure, a reload during the write keeps the tapped value, a profile switch drops the pending state, `skills.write` logs `op: lock`. Tests in `test/skills_controller_test.dart`.
- [x] 2.2 `SkillsHubController.checkForUpdates`: checking, found, none, failed and unsupported states, one at a time, stale profile answer dropped, a successful update job clears the list, reset on a profile switch, `skills.job` logs `op: check_updates`. Tests in `test/skills_hub_controller_test.dart`.

## 3. Change signal

- [x] 3.1 `InvalidationResource.skills` and the `skills.changed` decoder in `change_signal.dart`; `SkillsScreen` registers the catalog read with `ChangeInvalidationBinding` and applies it through the pending-write merge. `changeSource` passed from the chat navigation and the Mac profiles page. Test in `test/change_invalidation_skills_test.dart`.
- [x] 3.2 `test/gateway/gateway_contract_test.dart`: `skills.changed` moves from `Use.gap` to `Use.transport` with the catalog invalidation description.

## 4. Presentation

- [x] 4.1 `SkillDetailActions` gains the lock switch with the agent-edits wording, disabled while a write is in flight; `SkillDetailScreen` sends it and shows the failure message. `InstalledSkillsList` subtitle says "Locked".
- [x] 4.2 `SkillUpdatesSection` states: not checked, checking, updates (name and source rows plus Update all), up to date with Check again, failed with Retry, and the older-server state with Update all only. `SkillsScreen` wires check and update and the `updating`/`checking`/`failed` flags.
- [x] 4.3 Strings in `app_en.arb` and `app_de.arb` under the skills area, `flutter gen-l10n`.

## 5. Catalog, workflow and docs

- [x] 5.1 Widgetbook use cases: `SkillDetailActions` locked and locking, `InstalledSkillsList` locked, update available, checking and updating.
- [x] 5.2 Workflow test `test/workflows/skills_lock_updates_workflow_test.dart` for the locked detail, updates available, updating and up-to-date states, and a look at `build/workflow_screenshots/`.
- [x] 5.3 OpenSpec change, `docs/design-briefs/skills-lock-and-updates.md`, and the Skills paragraph in `docs/architecture/settings-screens.md`.
- [x] 5.4 `dart format`, `flutter analyze`, `dart run tool/style_score.dart --no-list`, the touched tests and the changed-string tests; report the roadmap row (orchestrator edits it). Done: format and analyze clean, style ratchet unchanged, `test/architecture` green (after moving `SkillHubUpdate` to the plain model file `lib/src/skills/hub_update.dart` for the widget-layer guard), all touched suites and the new workflow green, `npx @fission-ai/openspec@2.1.1 validate skills-lock-and-updates --strict` valid.
