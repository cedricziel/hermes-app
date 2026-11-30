# Spec Delta

## ADDED Requirements

### Requirement: Catch up missed runs

The job form SHALL offer a "Catch up missed runs" switch mapped to the job's `catch_up` field. It SHALL read a stored true or false as that value. A job without the field SHALL read as off for a one-shot or with an explicit `grace_minutes`, and otherwise as on, Hermes' shipped default; the server's global setting is not read. Flipping the switch SHALL write an explicit true or false.

#### Scenario: Stored override

- **WHEN** a job's `catch_up` is true or false
- **THEN** the switch shows that value, and switching it sends the other one

#### Scenario: No override

- **WHEN** a recurring job has no `catch_up` field and no grace window
- **THEN** the switch reads on, Hermes' shipped default

#### Scenario: One-shot without override

- **WHEN** a one-shot job has no `catch_up` field, or a recurring job sets its own `grace_minutes`
- **THEN** the switch reads off, because Hermes skips those missed runs

### Requirement: The catch-up write

Creating a task SHALL send `catch_up` only when the switch was changed from the position it opened in. Editing SHALL send it only when the value differs from the stored job, and SHALL leave every other field as the server has it.

#### Scenario: Create untouched

- **WHEN** the person creates a task and leaves the switch where it opened
- **THEN** the create request carries no `catch_up`

#### Scenario: Create with catch-up off

- **WHEN** the person creates a recurring task and turns the switch off
- **THEN** the create request carries `catch_up: false`, so Hermes does not fall back to its default

#### Scenario: Create with catch-up on

- **WHEN** the person creates a one-shot task and turns the switch on
- **THEN** the create request carries `catch_up: true`

#### Scenario: Edit untouched

- **WHEN** a job's stored value and the switch agree
- **THEN** the update carries no `catch_up`

#### Scenario: Override stays explicit

- **WHEN** a job has an explicit `catch_up` and an edit flips the switch
- **THEN** the update carries an explicit `catch_up`, never a removal of the field, because the pinned client cannot send a null in the update payload
