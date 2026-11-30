# Design

## Facts from the server (Hermes v0.23)

- `POST /api/cron/jobs/{job_id}/cancel?profile=` answers 200 with `{success, cancelled, execution_id, status, pid, detail}`. `cancelled` is `true` when a run was in flight and the cancel was requested; `false` when nothing was in flight (`detail: "No run of this job is in flight — nothing to cancel."`). The run stops at its next cancel check, not immediately; the schedule is untouched.
- `GET /api/cron/jobs/{job_id}/runs?profile=&limit=` marks a session row `is_active` when it has no end and its last activity is under 300 seconds old, and `scheduler_owned` when the job's in-flight execution ledger attempt is held by a live process and this session is that attempt. A run inside a long tool call can be `is_active: false` and `scheduler_owned: true`; a session whose process died is neither. Script-only (`no_agent`) runs are rows with `ended_at` set and `is_active: false`.
- `GET /api/cron/jobs` and `GET /api/cron/jobs/{id}` carry no running flag. `catch_up` is present only when the job overrides the policy. Absent means: one-shots skip, a job with an explicit `grace_minutes` skips (the window is its own catch-up limit), and otherwise the server's `cron.catch_up_missed` decides (true as shipped). The job row carries `grace_minutes`, but not the global setting. `catch_up: null` is accepted by the update route but the pinned Dart client types `CronJobUpdate.updates` as `Map<String, Object>`, so this app cannot send null through it.
- Both routes are already in the generated client (`cancelCronJobApiCronJobsJobIdCancelPost`, `CronJobCreate.catchUp`) and in the pinned backend contract. No dependency bump.

## Platforms

iOS, Android, macOS, Windows and Linux. No native entitlement, manifest, Xcode or watch change; watchOS is untouched.

## Live run

The only per-job live signal is the run history. The detail already loads it, so the action lives there:

- `live = runs.any((run) => run.isActive || run.schedulerOwned)`.
- `runs == null` (still loading, or failed to load) counts as no live run: the row is absent; a failure is not presented as "running".
- The history is read again when the detail opens, after Run now, and after every Stop answer that leaves the task in place (a `gone` or `unsupported` answer returns first). The app never invents a live state and never polls while the detail is open beyond the existing reload.
- A script-only (`no_agent`) run that is still in flight has no live session row yet (its ledger attempt is not terminal), so the detail cannot show it as live and offers no Stop. The app does not fall back to `last_run_at` or any other field to guess one.
- The list rows keep no Stop action: they do not load each job's history.

## Stop row

One plain widget, `ScheduleStopRow`, in the detail's status section under the status row (both the phone layout and the Mac pane):

| State    | Title     | Subtitle                  | Row      | Trailing               |
| -------- | --------- | ------------------------- | -------- | ---------------------- |
| live     | Stop run  | Stops the run in progress | enabled  | none                   |
| stopping | Stopping… | Waiting for the server    | disabled | small adaptive spinner |
| failed   | Stop run  | The lost-answer line      | enabled  | none                   |

With no live run the row is absent, so a task at rest shows no dead control and the sections below it keep their place.

The failed line is the row's `error` line in the error colour, one line short: "Couldn't confirm the stop. Check the run before trying again." A refused answer uses a message, not the row, and leaves the row available. A 404 whose detail is `Job not found` drops the job and says it no longer exists, like the detail's other 404 handling. Any other 404 (FastAPI's `Not Found`, a proxy's page) means the server has no cancel route: the app says this server cannot stop runs and hides the Stop row for that task, without touching the task.

## Confirmation

`StopRunDialog`, built by the shared `confirmAlert` that `showConfirmDialog` draws and shown through `showAppDialog`, for both Apple and Material:

- Title "Stop this run?".
- Message: "“<title>” stops at its next cancel check. The task keeps its schedule."
- Cancel "Keep running" is the default on Apple platforms and the safe answer; the confirm is "Stop run", destructive, never filled. On Material both are text buttons, Cancel first.
- Closing without a choice sends nothing.

## Outcomes

| Server answer           | Row / message                             | Runs                       |
| ----------------------- | ----------------------------------------- | -------------------------- |
| 200, `cancelled: true`  | message "Stopping the run"                | read again                 |
| 200, `cancelled: false` | message "That run already finished"       | read again                 |
| error status            | message "Could not stop “<title>”"        | read again                 |
| 404 `Job not found`     | job dropped, "This task no longer exists" | —                          |
| other 404               | message "This server can't stop runs", Stop row hidden | —         |
| no answer               | row error "Couldn't confirm the stop…"    | read again, nothing resent |

The cancel POST is never retried automatically. Only a new tap on Stop, after a new confirmation, sends it again. A new answer, or a reload that shows no live run, clears the row error.

## Catch up missed runs

A `GroupedSwitchRow` in the form's Delivery section, after the profile picker and before "Start paused", on create and edit:

- `catchUp`: null = the job stores no override, true/false = explicit.
- The switch shows `catchUp ?? !(spec is OnceSpec || graceMinutes != null)`: an override wins, a one-shot and a job with its own grace window read off, and otherwise it reads on, Hermes' shipped default. The server's global `cron.catch_up_missed` may be off while the switch reads on; the app cannot read it, so that is a recorded limitation beside the null one, not a claim about the server.
- Flipping writes an explicit true or false. Create sends `catch_up` only when the switch was changed from the position it opened in; edit sends it only when the draft value differs from the stored job's value. An untouched switch sends nothing.
- The app cannot put a job back to "absent" through the pinned client (a null cannot travel in `CronJobUpdate.updates`). That is a limitation of the client, not a hidden behaviour: the switch's two positions are real overrides once touched. `design.md` in the change says so, and the editor spec records it.
- Subtitle: "Runs once after the server was off".

## Invariants

- Every cron request carries the job's `profile`; a task in another profile is never touched by an unnamed request.
- The cancel request and the `catch_up` update change only the job; no profile's active profile moves.
- Nothing about tasks, run ids or server text reaches breadcrumbs, spans, log events or the surface snapshot.
- Activity suspension: the stop goes through `SchedulesController.stopRun`, so it is covered by `_mutating` and rejects with `SchedulesActivitySuspended`; the confirmation captures the activity epoch and re-checks it after the dialog, as delete does.
