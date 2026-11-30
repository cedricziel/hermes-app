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

## Review fixes (changes-requested on #1442, head 8e90414b)

- [x] R.1 A later failure after an accepted write and an external change rolls back to the value on screen: the lock baseline rebases on every tap made while nothing is in flight for that skill; success updates it. Test: `skills_controller_test.dart` "a later failure rolls back to the value on screen, not a stale one".
- [x] R.2 An invalidation read advances the controller generation so a value written before the read no longer shields its row; a write in flight still does. `applyInvalidated` also rejects a stale profile or generation. Tests: the lock and enabled "catalog no longer holds" cases in `change_invalidation_skills_test.dart`, plus the controller generation/profile cases.
- [x] R.3 The scope guards are exercised: a profile switch spans a gated invalidation read; the stale generation and profile are unit-tested on `applyInvalidated`.
- [x] R.4 Lock writes carry per-skill newest-tap bookkeeping, so one skill's failure rolls back even while another skill's write is in flight. Test: "a failed write on one skill still rolls that skill back".
- [x] R.5 A refused lock shows Hermes' `detail`; a lost write falls back to the generic message.
- [x] R.6 `SkillDetailActions` labels are localized (`skillsEnabledTitle`, `skillsEnabledSubtitle`, `skillsEdit`, `skillsAskAgentToDelete`, `skillsUninstall`).
- [x] R.7 A bare 404/405 on the lock route hides the switch and rolls the tap back; a detailed 404 stays a refusal. Repository, controller and screen tests.

## Re-review fixes (c10e9db8)

- [x] RR.1 A `skills.changed` during the page's first load no longer strands the loading state: the snapshot no longer requires `status == ready`, so the invalidation answer sets `ready`. Test: `change_invalidation_skills_test.dart` "a hint during the first load still shows the list" (gated first GET, hint, release, list shown and no spinner); mutation-checked by restoring the ready clause (test fails).
- [x] RR.2 The stale-answer guards in `checkForUpdates` are pinned: a gated 404 and a gated 502 landing after `reset()` leave `updatesSupported` and `updatesFailed` unchanged. The 404 test fails with the guard removed.
- [x] RR.3 The stray blank line in `docs/architecture/settings-screens.md` between the Model providers paragraph and its bullets is gone; the diff against 90c113e2 adds only the Skills paragraph.
- [x] RR.4 Re-picking the profile already selected is a no-op: `_selectProfile` returns before `selectProfile` or `clearStale`, so a finished check keeps its rows and checked state. Test: "re-picking the same profile keeps the check".
