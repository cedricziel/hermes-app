# Spec Delta

## Purpose

Lets a person lock a skill against agent edits, see which hub-installed skills have an upstream update before running the update job, and keeps the installed list current when the gateway reports that a skill root moved.

## ADDED Requirements

### Requirement: Locking a skill against agent edits

The system SHALL offer a lock switch on the skill detail page for every skill. The switch SHALL say that the agent can no longer edit the skill while it is on and that the user's own edits still work. Turning it on or off SHALL need no confirmation.

#### Scenario: Locking

- **WHEN** the user turns the lock switch on
- **THEN** the switch moves at once, `PUT /api/skills/lock` is sent with the skill's name, `locked: true` and the selected profile, and the detail page keeps the switch on when the server accepts it

#### Scenario: Unlocking

- **WHEN** the user turns the lock switch off
- **THEN** the switch moves at once, the write sends `locked: false`, and the detail page keeps it off when the server accepts it

#### Scenario: The write fails

- **WHEN** the server refuses the lock write or cannot be reached
- **THEN** the switch returns to the value it had before the tap, and the message says the lock on that skill could not be changed or repeats the server's own reason when it gave one

#### Scenario: An older server has no lock route

- **WHEN** the lock write answers a bare 404 or 405
- **THEN** the switch returns to its previous value, the message is not shown, and the lock switch is hidden because the server cannot lock skills

#### Scenario: One write at a time

- **WHEN** the user changes the lock on one skill while a lock write is in flight
- **THEN** the second write is sent only after the first has finished, and the switches stay disabled while a write is in flight

#### Scenario: A reload lands during the write

- **WHEN** the list is reloaded while a lock write is in flight
- **THEN** the list keeps the tapped value on screen, and a failed write still returns the switch to its previous value

#### Scenario: A later tap after another client changed it

- **WHEN** a lock write was accepted, a reload showed another client changed it, and the next lock write fails
- **THEN** the switch returns to the value the reload showed, not the value of the earlier accepted write

#### Scenario: A failed write on one skill with another in flight

- **WHEN** two different skills have lock writes and the earlier one fails
- **THEN** that skill returns to its previous value even though a newer write for another skill is in flight

#### Scenario: A locked skill in the list

- **WHEN** an installed skill row carries `locked: true`
- **THEN** its list row says it is locked, beside its source and usage

#### Scenario: An older server

- **WHEN** an installed skill row has no `locked` field
- **THEN** the skill is shown as unlocked

### Requirement: Updates available for hub skills

The system SHALL read the hub update list for the selected profile when the user asks it to, and SHALL show which hub-installed skills have an upstream update before the update job runs. The check SHALL be one request, sent only on the user's action, and one at a time.

#### Scenario: Checking

- **WHEN** the user taps Check for updates
- **THEN** the section shows a progress state, sends `GET /api/skills/hub/updates` with the selected profile, and replaces the progress with the answer

#### Scenario: Updates found

- **WHEN** the check answers with one or more skills
- **THEN** the section lists each skill's name and, when the server gave one, its source, and offers one Update all action

#### Scenario: Up to date

- **WHEN** the check answers with no skills
- **THEN** the section says the hub skills are up to date and offers to check again

#### Scenario: The check fails

- **WHEN** the check fails or cannot be reached
- **THEN** the section says the check failed, keeps any earlier list, and offers Retry

#### Scenario: Updating

- **WHEN** the user taps Update all
- **THEN** the existing hub update job starts for the selected profile and follows the ordinary job progress, and the installed list reloads when it ends

#### Scenario: After a successful update

- **WHEN** the update job ends with exit code 0
- **THEN** the section no longer lists the skills that were behind

#### Scenario: A failed update

- **WHEN** the update job fails or its outcome is unknown
- **THEN** the update list stays as it was so the person can run it again

#### Scenario: Older server

- **WHEN** the hub update list route answers a bare 404
- **THEN** the check row is hidden and the Update all action remains available, as before this change

#### Scenario: No hub skills

- **WHEN** the profile has no hub skills or the server has no hub
- **THEN** the updates section is not shown

#### Scenario: Switching profile

- **WHEN** the user switches the profile after a check, or while a check is in flight
- **THEN** the update rows and the checking state are dropped, and a check started for the old profile does not land on the new one

### Requirement: A skill root moved elsewhere

The system SHALL read the gateway's `skills.changed` frame as an invalidation of the installed skills catalog for the current connection and profile, and SHALL refetch the catalog quietly.

#### Scenario: Another client changes a skill

- **WHEN** `skills.changed` arrives while the Skills page is open on the current connection and profile
- **THEN** the page reads the installed skills again without a progress screen, keeping the search, filter and any write in flight, and a write that was already accepted no longer overrides the fresh catalog

#### Scenario: A hint during the first load

- **WHEN** `skills.changed` arrives while the page's first catalog read is still waiting
- **THEN** the page reads again and the answer shows the list, ending the loading state

#### Scenario: A stale connection

- **WHEN** `skills.changed` arrives for a replaced connection, another profile, or a page that has been left
- **THEN** no read is sent and no list changes

#### Scenario: The refetch fails

- **WHEN** the refetch fails on a page that already shows the list
- **THEN** the last list stays on screen

#### Scenario: The refetch fails during the first load

- **WHEN** the refetch fails while the page's first catalog read is still waiting
- **THEN** the page shows its load-failed message with Retry instead of the spinner

### Requirement: Lock and update backend contract

The system SHALL use the generated client's `lockSkillApiSkillsLockPut` (`PUT /api/skills/lock`, body `name`, `locked`, `profile`), `listSkillHubUpdatesApiSkillsHubUpdatesGet` (`GET /api/skills/hub/updates`, reply envelope `updates`) and `updateSkillsHubApiSkillsHubUpdatePost` (`POST /api/skills/hub/update`), with the selected profile on every call, and SHALL parse replies leniently.

#### Scenario: Rows that do not fit

- **WHEN** an update row has no non-empty name
- **THEN** it is left out

#### Scenario: A missing source

- **WHEN** an update row has no source
- **THEN** its row is shown with the name only
