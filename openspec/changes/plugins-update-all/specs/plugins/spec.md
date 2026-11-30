## ADDED Requirements

### Requirement: Update all installed plugins

The Installed tab SHALL offer "Update all" while the plugins hub lists at least one plugin. Asking once SHALL name how many installed plugins the server reports it can update and SHALL say that updates which would break the setup are held back. Confirming SHALL send one `POST /api/dashboard/agent-plugins/update-all` with no `profile`; cancelling SHALL send nothing. While the run is out the action SHALL show progress and SHALL accept no second run.

#### Scenario: The confirmation names the count

- **WHEN** the user taps Update all and two installed plugins can update
- **THEN** one confirmation says that two plugins can update and that updates which would break the setup are held back

#### Scenario: Cancelled

- **WHEN** the user cancels the confirmation
- **THEN** nothing is sent and the list is unchanged

#### Scenario: One run at a time

- **WHEN** the run is out and the user taps Update all again
- **THEN** no second POST is sent and the action keeps showing its progress

#### Scenario: The run finishes

- **WHEN** the server answers the POST
- **THEN** the installed list is loaded again once and the summary of that run is shown

#### Scenario: No plugins

- **WHEN** the hub lists no plugins
- **THEN** Update all is disabled and its line says Hermes checks every installed plugin for updates

#### Scenario: Old server

- **WHEN** the POST answers 404 or 405
- **THEN** the Update all action is not offered again on this visit and no error is raised

### Requirement: Update-all results

The system SHALL read the answer's `results`, `skipped` and `current` leniently: a row without a non-empty `name` SHALL be left out, an unknown `status` SHALL read as finished, and a missing list SHALL read as empty. The summary SHALL count and name what was updated, what needs review, what was skipped and what failed, and SHALL show one row per plugin the server named.

#### Scenario: Per-plugin rows

- **WHEN** the answer has `results` with `updated`, `current`, `needs_review` and `failed` rows
- **THEN** each row shows its plugin name, its status in words and the server's detail

#### Scenario: Held back

- **WHEN** a result's status is `needs_review`
- **THEN** it is counted as needing review and the summary says it was not applied

#### Scenario: Skipped

- **WHEN** the answer lists a skipped plugin
- **THEN** the summary counts it as skipped and shows its reason

#### Scenario: No per-plugin rows

- **WHEN** the answer carries no `results` list or an empty one
- **THEN** the refreshed list is shown and the summary says the run finished

#### Scenario: Unknown status

- **WHEN** a result's status is not `updated`, `current`, `failed` or `needs_review`
- **THEN** its row reads as finished and the run is still counted as answered

### Requirement: A lost update-all answer

A POST with no answer, a dropped connection, a 5xx, or a body that is not an object SHALL NOT be sent again. The action SHALL say the run may still be going on the server, the installed list SHALL be loaded again once, and the confirmation SHALL be offered again.

#### Scenario: No answer

- **WHEN** the update-all POST gets no answer in time
- **THEN** exactly one POST was sent, the list is refreshed and the action says to pull the list down to check

#### Scenario: A refusal carries the reason

- **WHEN** the server refuses with a 4xx and a `detail` string
- **THEN** that reason is shown and no list refresh is sent

### Requirement: The auto-update switch is read before it is shown

The Installed tab SHALL read `GET /api/dashboard/plugins/auto-update` when it opens. It SHALL show the switch only after a read that carries a boolean `auto_apply`, using that value, and SHALL name `check_hours` beside it when the answer carries it. A read that fails or carries no boolean SHALL show a retry line, never a guessed value. A 404 or 405 SHALL hide the switch.

#### Scenario: Off is read, not assumed

- **WHEN** the read answers `{"auto_apply": false, "check_hours": 24}`
- **THEN** the switch is shown off and says Hermes checks every 24 hours

#### Scenario: Unreadable answer

- **WHEN** the read answers `200` with a body that has no boolean `auto_apply`
- **THEN** no switch is shown and the row offers Try again

#### Scenario: Old server

- **WHEN** the read answers 404
- **THEN** no auto-update switch is shown

### Requirement: The auto-update switch is written once

Changing the switch SHALL send one `PUT /api/dashboard/plugins/auto-update` with `{"enabled": <new value>}` and no `profile`, and SHALL adopt `auto_apply` from the answer. A refusal or a lost answer SHALL return the switch to the value it last showed. A lost answer SHALL be confirmed by one read and never by sending the PUT again. A second change while the write is out SHALL send nothing.

#### Scenario: Turned on

- **WHEN** the user turns the switch on and the server answers `auto_apply: true`
- **THEN** one PUT was sent with `{"enabled": true}` and the switch stays on

#### Scenario: Refused

- **WHEN** the PUT answers 400 with `detail` "This Hermes install's configuration is managed by a package manager"
- **THEN** the switch returns to off and that reason is shown

#### Scenario: Lost answer

- **WHEN** the PUT gets no answer
- **THEN** the switch returns to its last shown value, one read reports the server's value, and the PUT is not sent again

#### Scenario: One write at a time

- **WHEN** the switch is saving and the user changes it again
- **THEN** no second PUT is sent

### Requirement: Update controls stay with the launch profile

The update-all POST and both auto-update calls SHALL be sent without a `profile` parameter, because Hermes applies plugins and writes `plugins.auto_apply` for the profile the dashboard was started with, as it already does for install, enable, disable, update and remove.

#### Scenario: Profile scope

- **WHEN** the Plugins screen shows the profile "work" and the user runs Update all or changes auto-update
- **THEN** neither request carries `profile`
