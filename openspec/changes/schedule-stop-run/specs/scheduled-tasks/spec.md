# Spec Delta

## ADDED Requirements

### Requirement: Stop a live run

The system SHALL offer a Stop action in a task's detail while the task's run history reports a live run, where a run is live when its history row is `is_active` or `scheduler_owned`. It SHALL ask first with a confirmation that names the task, then send `POST /api/cron/jobs/{id}/cancel` with the task's profile. The run history SHALL be read again after every answer that leaves the task in place. The cancel SHALL NOT be sent again by the app.

#### Scenario: Live run

- **WHEN** the run history holds a run that is active or scheduler-owned
- **THEN** the detail offers Stop, and confirming it sends one cancel request with the task's profile and says the run is stopping

#### Scenario: No live run

- **WHEN** the run history holds no live run, or is still loading
- **THEN** no Stop action is offered and nothing can be sent

#### Scenario: Confirmation dismissed

- **WHEN** the person closes the confirmation without choosing
- **THEN** no request is sent and nothing changes

#### Scenario: Lost answer

- **WHEN** the cancel request gets no answer
- **THEN** one request was sent, the detail says it could not confirm the stop, and nothing is resent until the person asks again

#### Scenario: Server refused

- **WHEN** the cancel answers an error status
- **THEN** a message says the run could not be stopped and the run history is read again

#### Scenario: Nothing in flight

- **WHEN** the cancel answers `cancelled: false`
- **THEN** a message says the run already finished and the run history is read again

#### Scenario: Task gone

- **WHEN** the cancel answers 404 with `Job not found`
- **THEN** the task is dropped from the list with a message

#### Scenario: Server without the cancel route

- **WHEN** the cancel answers 404 that is not `Job not found` (a route the server does not have)
- **THEN** a message says the server cannot stop runs, the task stays, and Stop is no longer offered for it

#### Scenario: Activity suspended

- **WHEN** the page's activity is suspended while Stop is offered
- **THEN** no cancel is sent and the page reports nothing

### Requirement: Stop shows the server's live-run signal

The system SHALL read liveness only from the run history: `is_active` is a 300-second activity window and `scheduler_owned` is durable scheduler ownership. A run that is either SHALL read as running in the history. The job list and the job object carry no running flag, so the list SHALL offer no Stop action and the app SHALL NOT present a run as live from any other field. A script-only run with no live row SHALL NOT be presented as running.

#### Scenario: Run inside a long tool call

- **WHEN** a run row has `is_active: false` and `scheduler_owned: true`
- **THEN** the history row says it is running and the detail offers Stop

#### Scenario: Dead session

- **WHEN** a run row has no end time and is neither active nor scheduler-owned
- **THEN** it does not read as running and the detail offers no Stop

#### Scenario: List rows

- **WHEN** the task list is shown
- **THEN** no Stop action is offered from a row, because the list holds no liveness

### Requirement: Cancel route contract

The cancel call SHALL use `POST /api/cron/jobs/{id}/cancel?profile=<profile>` through the generated client and read the body leniently: `cancelled` is true or false when it is a boolean, and anything else is treated as a cancel request the server accepted. A run stops at its next cancel check; the task's schedule is untouched. A body without `cancelled` SHALL NOT be read as "nothing was in flight".

#### Scenario: Accepted cancel

- **WHEN** the route answers 200 with `cancelled: true`
- **THEN** the app says the run is stopping without claiming it stopped

#### Scenario: Unreadable body

- **WHEN** the route answers 200 with no usable `cancelled` field
- **THEN** the app treats the cancel as accepted and reads the history again
