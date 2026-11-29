# Tasks

Status: Design brief written (`docs/design-briefs/schedule-stop-run.md`); the Claude Design canvas is the owner's step because this session has no Artifact tool. One PR. No OpenAPI change: `cancelCronJobApiCronJobsJobIdCancelPost` and `CronJobCreate.catchUp` are already in the pinned client. Every behaviour task starts with a failing test.

## 1. Data and controller

- [x] 1.1 Read the live-run signal and the missed-run field from the server's shapes: `CronRun.isActive` plus `CronRun.schedulerOwned` (`isLive`), and a nullable `CronJob.catchUp` that is absent when the job overrides nothing. Tests: `test/schedule_models_test.dart`.
- [x] 1.2 `JobDraft.catchUp` (nullable), `fromJob`, `toCreate` (send only when true) and `diff` (send only when changed), with the effective-value rule for the switch. Tests: `test/job_draft_test.dart`.
- [x] 1.3 `HermesCronRepository.cancelRun`, parsing `cancelled` leniently and carrying the profile. Tests: `test/hermes_cron_repository_test.dart` against `FakeHermesServer`, including the route helper.
- [x] 1.4 `SchedulesController.stopRun` with the five outcomes (requested, nothingRunning, refused, unconfirmed, gone), `_mutating` activity coverage, and no automatic retry. Tests: `test/schedules_controller_test.dart`.

## 2. UI

- [x] 2.1 `ScheduleStopRow` (plain widget: live, stopping, failed; no row at rest) and `StopRunDialog` (shared alert, Cancel default, never filled), both in `lib/src/schedules/widgets/schedule_stop.dart`. Tests: `test/schedule_stop_test.dart`.
- [x] 2.2 Wire the row into `ScheduleDetail` and `ScheduleDetailView`: confirmation, stop, runs reload after every answer, lost-answer line, refused and already-finished messages, 404 drop. Tests: `test/schedules_screen_test.dart`.
- [x] 2.3 "Catch up missed runs" switch in the job form, with the effective value for a job without an override. Tests: `test/schedule_editor_test.dart`.
- [x] 2.4 `schedulesStop*` / `schedulesCatchUp*` strings in `app_en.arb` and `app_de.arb`, `flutter gen-l10n`.
- [x] 2.5 Workflow test: open a task with a live run, stop it, confirm, see the request and the reload; a lost answer and a refused stop; the catch-up switch on create and edit. Look at `build/workflow_screenshots/`.

## 3. Catalog

- [x] 3.1 Use cases for `ScheduleStopRow` in every state and for `StopRunDialog`, phone and desktop, light and dark, plus the detail with a live run. `test/widgetbook_test.dart` filtered to the new components.

## 4. Finish

- [x] 4.1 Update `docs/architecture/app-shell.md` (the schedules paragraph: the live-run signal, the stop route and the catch_up field).
- [x] 4.2 `dart format --output=none --set-exit-if-changed .`, `flutter analyze`, `dart run tool/style_score.dart --no-list` (no regression), every touched test and every test naming a changed string, `npx --yes @fission-ai/openspec@2.1.1 validate schedule-stop-run --strict`.
- [ ] 4.3 Open the PR with `## Behaviour changes`, `## Proof`, `## Not verified on a device`, `## Review`; hand the roadmap row to the orchestrator.
