# Proposal

## Why

Hermes v0.23 added `POST /api/cron/jobs/{job_id}/cancel`, which stops a job's live run without touching its schedule, and a per-job `catch_up` field that decides what happens to runs missed while the server was off. The app's Schedules screens can start, pause, resume and delete a task but cannot stop a run that is already going, and its job form cannot see or set the missed-run policy. Someone who started a task by mistake, or whose schedule fired with the wrong prompt, has to wait for it to finish or go to a terminal.

## What Changes

- **Stop run** in a task's detail. When the task's run history reports a live run, a "Stop run" row appears; tapping it asks first, then sends `POST /api/cron/jobs/{id}/cancel?profile=<profile>`. The row is absent when the history holds no live run, and shows progress while the request is in flight. The run history is read again after every answer that leaves the task in place.
- The answer is reported for what it is: the server accepted the cancel (`cancelled: true`), said nothing was in flight (`cancelled: false`), refused with a status, or could not be reached. A lost answer ends in a "Couldn't confirm the stop" line on the row and is never sent again by the app; the person may tap Stop again deliberately.
- **Catch up missed runs** in the job form, mapped to the job's `catch_up` field through `JobDraft`, and sent only when it differs from the stored job (or, on create, from the position the switch opened in). Hermes stores `catch_up` as true, false or absent; absent means the server's policy (one-shots and a task with its own grace window skip, and otherwise the server's global setting decides, true as shipped). The form shows the effective value and writes an explicit true or false when the person flips it; it cannot restore "absent", because the pinned client types the update payload's values as non-null.

The live-run signal is only in the run history: `is_active` (a 300-second activity window) or `scheduler_owned` (durable ownership of a run that is inside a long tool call). The job list rows and the job object carry no running flag, so the list gets no Stop action and the app invents no running state. A run whose history row is neither active nor scheduler-owned is not presented as live, even if its session never closed.

## Non-goals

- Stopping a run from the list, from a Run now request before the run exists, or from a notification.
- Undo: a stopped run is not restarted by the app.
- Reading or changing the server's global `cron.catch_up_missed` default, `grace_minutes`, `timezone`, `wrap_response` or any other cron knob.
- Any gateway, WebSocket, background or watch change.
- Killing a run whose process the server no longer owns; the app only repeats what the server reports.

## Security and privacy impact

No new credential, storage or permission. The cancel request carries only the job id and the task's profile, exactly as pause and trigger do. Run titles, prompts and the server's cancel detail are shown on screen only; no task name, prompt, run id or server text reaches a breadcrumb, log event, span or the surface snapshot.

## Observability

None. Every outcome is already visible on the row and in a message, the request crosses only the existing authenticated Dio pipeline, and the feature adds no background work or timing that a span would explain. The schedules area records no events today, and adding one for a rare cancel would carry no content beyond the outcome the screen shows.
