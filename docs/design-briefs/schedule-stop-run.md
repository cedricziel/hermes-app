# Design brief: Stop a running schedule

Design (pending): the Claude Design canvas for this change has not been opened.
This session has no Artifact tool, so the canvas is the owner's step; the
decisions below are the brief, and the Widgetbook use cases are the visual
record until a pass is run. Chat: `schedule-stop-run`.

## Who and why

Someone who started a scheduled task by mistake, or whose task is running with
the wrong prompt, watches the task's run history and needs it to stop now
without losing the schedule or the completed part of the run. Today they wait
and clean up afterwards, or reach for a terminal on the server.

## Where it lives

The task detail, in the status section under the job's status line, on every
platform. Not the list: the list does not read each task's run history, and
the server gives no per-job running flag in the list. Not the Mac toolbar or
the "…" menu: the row is the same place on every platform, and the task detail
already holds the actions that concern one task.

## The row

| State             | Title     | Subtitle                                                      | Interaction                           |
| ----------------- | --------- | ------------------------------------------------------------- | ------------------------------------- |
| no live run       | —         | —                                                             | no row is drawn at all                |
| live run          | Stop run  | Stops the run in progress                                     | opens the confirmation                |
| request in flight | Stopping… | Waiting for the server                                        | disabled with a small spinner         |
| lost answer       | Stop run  | Couldn't confirm the stop. Check the run before trying again. | available for a deliberate second try |

The row is a `GroupedRow` with `AppIcons.stop`, so it follows the same leading
icon and spacing as Run now and Pause above it. A task at rest shows no Stop
row, so nothing dead sits in its status section. The lost-answer line is the
row's error line, in the error colour, and clears on the next answer. Status is
never colour alone: the line says the words.

## Confirmation

`AppAlertDialog` through `showAppDialog`, for all platforms:

- Title: "Stop this run?"
- Body: "“<task name>” stops at its next cancel check. The task keeps its
  schedule."
- Cancel: "Keep running" — the default on Apple platforms (bold); the safe
  answer.
- Confirm: "Stop run" — destructive colour, never filled, second on Material.

Dismissing by tap outside, back or Escape sends nothing. The dialog is not a
sheet: it asks one short question and the task stays visible behind it.

## Messages

| Outcome           | Message                                  |
| ----------------- | ---------------------------------------- |
| accepted          | Stopping the run                         |
| nothing in flight | That run already finished                |
| error status      | Could not stop “<task>”                  |
| 404 `Job not found` | This task no longer exists             |
| other 404         | This server can't stop runs (Stop hidden) |
| no answer         | the row's lost-answer line (no snackbar) |

No message claims the run has stopped: Hermes stops it at the next cancel
check.

## Catch up missed runs

A `GroupedSwitchRow` in the form's Delivery section, after the profile picker
and before Start paused, on create and edit:

- Title "Catch up missed runs"
- Subtitle "Runs once after the server was off"
- Shown on: catch up once for everything missed while the server was off.
  Shown off: skip to the next scheduled time.

Which position it opens in: the stored `catch_up`, or, when the job has none,
Hermes' shipped default — on for a recurring task with no grace window, off for a one-shot or a job with its own grace window. The server's global setting can turn it off; the app cannot read it. The
brief asked for a two-state switch; the field is tri-state on the server
(true/false/absent), and the pinned client cannot send a null back in an
update, so the switch prints the effective value and writes an explicit
override once touched. The limitation is recorded in the change's design.md.

## Accessibility

- Row: a button with its title and subtitle while a run is live; it is absent
  rather than disabled at rest, so a screen reader never meets a dead control.
- 44 pt touch targets, 48 dp on Android, 28 pt on a Mac; the existing
  `GroupedRow` and `GroupedSwitchRow` metrics carry this.
- Largest text: the row wraps its subtitle, the dialog scrolls its body and
  keeps its actions visible, buttons stack on Material when they no longer
  fit.
- Dark and light, English and German.
- Under App Lock the run history and the task name are already covered by the
  screen's existing rules; the new row adds no stored content.

## Platforms

iOS and Android: the phone detail with the row in its status section.
macOS: the same row in the Mac pane under the status row. Windows and Linux:
the wide Material layout. The form switch is identical on every platform.

## New components needed

`ScheduleStopRow` and `StopRunDialog` (in
`lib/src/schedules/widgets/schedule_stop.dart`), built from `GroupedRow` /
`AppAlertDialog` / `AppDialogAction`. No new token, colour or spacing value.

## Open questions for the pass

- Whether the lost-answer line belongs on the row or in a snackbar; the row
  keeps it visible next to the action that failed.
- Whether a Mac pane should also carry Stop in its "…" menu beside Pause; this
  brief keeps the single row for now.
