## ADDED Requirements

### Requirement: Live tool progress

The system SHALL show a running tool call's own `tool.progress` report on that call's card, keyed by the reply's runtime session and `tool_id`: the percentage when the frame carries `percent`, and the `message` when it carries one. A later frame for the same call SHALL update the same card in place.

#### Scenario: Percentage and message arrive

- **WHEN** a call is running and `tool.progress` arrives with its `tool_id`, `percent: 42` and a `message`
- **THEN** that call's card shows a determinate bar at 42% and the message

#### Scenario: A later frame updates the card

- **WHEN** another frame arrives for the same call with `percent: 60`
- **THEN** the same card shows 60%, without the call's card being replaced or the transcript rebuilt

#### Scenario: Another call's card is untouched

- **WHEN** a frame names a call other than the one it follows
- **THEN** only the named call's card shows it

#### Scenario: The same id in another runtime session

- **WHEN** a `tool.progress` frame carries a `tool_id` this reply runs but a session that is not the reply's
- **THEN** the reply's call keeps its own report and the frame is not shown for it

### Requirement: No percentage the server did not state

A frame without `percent` SHALL NOT produce a percentage or a bar, whatever its `progress` and `total` say. A frame with a `message` SHALL still show that line. A `percent` outside 0 to 100 SHALL be clamped.

#### Scenario: Progress and total without a percentage

- **WHEN** `tool.progress` arrives with `progress: 3`, `total: 12` and no `percent`
- **THEN** the card shows no percentage and no bar
- **AND WHEN** the frame also carries a `message`
- **THEN** the card shows that message

#### Scenario: Message only

- **WHEN** a frame carries a `message` and no `percent`
- **THEN** the card shows the message alone

#### Scenario: An overshooting percentage

- **WHEN** a frame carries `percent: 140`
- **THEN** the card shows 100%, not 140%

### Requirement: Progress ends with its call

The progress line SHALL leave a card when its call settles, and a `tool.progress` frame for a call that is no longer running SHALL show nothing. The app SHALL drop every report when it stops following the chat.

#### Scenario: The call settles

- **WHEN** the call completes, fails, is stopped, or its turn is lost
- **THEN** the progress line leaves the card with the running state

#### Scenario: A late frame

- **WHEN** a `tool.progress` arrives for a call that has already settled, or for a call this reply does not run
- **THEN** nothing is shown for it

#### Scenario: Following stops

- **WHEN** the app signs out, changes server or profile, or covers the chat under App Lock
- **THEN** every held report is dropped

### Requirement: A frame the app cannot use

The app SHALL drop a `tool.progress` frame with no `tool_id`, a non-numeric `progress`, or fields of the wrong type, without failing the reply or the stream. A missing or mistyped `name`, `total`, `percent` or `message` SHALL only leave that field out.

#### Scenario: A malformed frame

- **WHEN** a `tool.progress` frame is missing its `tool_id` or carries a non-numeric `progress`
- **THEN** the frame is dropped and the reply, the stream and the chat are unaffected

#### Scenario: A tolerated missing field

- **WHEN** only `name`, `total`, `percent` or `message` is missing or of the wrong type
- **THEN** that field is left out and the frame is still used for what it holds

### Requirement: Progress is chat-only

The `message` of a progress frame, and any id it carries, SHALL be shown in the chat only. It SHALL NOT reach a breadcrumb, span, log event, notification, Live Activity, widget, Spotlight entry, the surface snapshot or the watch.

#### Scenario: A message arrives

- **WHEN** a progress frame carries a `message`
- **THEN** its text is drawn in the chat only
- **AND THEN** no telemetry, notification or surface holds it
