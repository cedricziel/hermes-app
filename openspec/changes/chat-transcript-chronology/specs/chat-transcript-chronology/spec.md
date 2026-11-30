# Spec Delta

## Purpose

Places every turn in time: a separator before the first message of each local day, a local time on
each bubble and reply, the exact time for a pointer and a screen reader, and a Quote action that
copies selected reply text into the composer as a quoted block.

## ADDED Requirements

### Requirement: A separator before each local day

The transcript SHALL draw one separator before the first message of each local calendar day, labeled
Today for the device's current day, Yesterday for the day before it, and with a localized date for
any other day. No separator SHALL be drawn above the first message of the chat. The day of a message
SHALL be its local calendar day, so a chat that spans midnight shows the new day's separator, and no
separator depends on elapsed hours.

#### Scenario: A chat that crosses midnight

- **WHEN** a chat holds a message at 23:50 and another at 00:10 the next local day
- **THEN** one separator sits above the second message, labeled Today, and none sits above the first

#### Scenario: Several messages in one day

- **WHEN** three messages on one day follow three from the day before
- **THEN** exactly one separator sits above the first of the later day's messages

#### Scenario: The day before reads Yesterday

- **WHEN** the first message of a day was the local day before the current one
- **THEN** its separator reads Yesterday

#### Scenario: A date names an older day

- **WHEN** the first message of a day is older than yesterday
- **THEN** its separator shows the date in the app's locale

#### Scenario: The separator is a heading

- **WHEN** a screen reader reaches a separator
- **THEN** it reads the separator's label as a heading of the transcript, once

#### Scenario: No separator above the first day

- **WHEN** the transcript starts with messages from the same day
- **THEN** no separator sits above the first message

### Requirement: Each message shows its local time

Every user bubble and every finished assistant reply SHALL show its local time, muted. A finished
reply SHALL show in its action row the time it finished while the app was open; a reply read from
history SHALL show the stored row's time instead. A message without a timestamp SHALL show no time.

#### Scenario: A user bubble and a finished reply show a time

- **WHEN** a user message and a finished reply with timestamps are shown
- **THEN** each shows its local time, and the reply's sits in its action row

#### Scenario: A live reply keeps the time it finished

- **WHEN** a reply finishes while the app is open
- **THEN** its action row shows when it finished, not when its prompt was sent

#### Scenario: No timestamp, no time

- **WHEN** a message has no timestamp
- **THEN** no time is shown for it

#### Scenario: The exact time is available

- **WHEN** a pointer rests on a message's time on a desktop platform
- **THEN** a tooltip shows the exact date and time, and a screen reader reads that exact time once

#### Scenario: A narrow, large-text action row holds

- **WHEN** a finished reply's action row with its time is laid out at 320 pt and twice the text size
- **THEN** the row wraps and nothing overflows

#### Scenario: A long day label wraps

- **WHEN** a separator's date is laid out at 280 pt and twice the text size
- **THEN** the label wraps inside the row and nothing overflows

### Requirement: No invented reply duration

A reply SHALL show a duration only when the app holds a start and a finish time for that reply.
When the model or the gateway events hold no finish time, the transcript SHALL show no duration
rather than deriving one from the reply's creation time.

#### Scenario: No finish time, no duration

- **WHEN** a reply's model and events carry no finish time
- **THEN** its action row shows no duration

### Requirement: Quote is offered on a selection

Selecting text inside an assistant message SHALL offer Quote: a floating action on a desktop
platform and an item in the selection toolbar on a touch platform. A surface with no composer SHALL
offer no Quote.

#### Scenario: Quote is offered where a composer exists

- **WHEN** the user selects reply text in the main chat, a conversation window or the quick panel
- **THEN** Quote is offered and inserts into that surface's composer

#### Scenario: A read-only surface offers no Quote

- **WHEN** the transcript is shown where there is no composer, such as the component catalog
- **THEN** selecting text offers no Quote

### Requirement: Quote inserts a quoted block and sends nothing

Choosing Quote SHALL insert the selected text into the chat's composer at the cursor as a `> `
quoted Markdown block followed by a blank line. Quote SHALL never send a prompt and SHALL never
replace the existing draft. It SHALL cap the quoted selection at 4,000 characters on a grapheme
boundary, without cutting a surrogate pair, combining sequence or joined emoji, preserve the selected
text apart from normalizing CRLF line endings, and add no template interpolation.

#### Scenario: Quoting preserves the draft and the text

- **WHEN** the composer holds a draft and the user quotes a selection
- **THEN** the quoted lines are inserted at the cursor, the draft remains, and nothing is sent

#### Scenario: A long selection is capped

- **WHEN** the selected text is longer than 4,000 characters
- **THEN** the quoted block holds at most the first 4,000 characters and ends on a whole character

#### Scenario: A quoted line ending is one line

- **WHEN** the selection holds Windows line endings
- **THEN** the quoted block reads as one `> ` line per line with LF endings

### Requirement: Times and quoted text stay on the device

The app SHALL NOT send a message's text, a quoted selection, a time or a date, or a chat title, to a
breadcrumb, span, log event or app event. Quote SHALL make no network request. App Lock SHALL keep
covering the transcript exactly as it does without this change.

#### Scenario: Quoting is local

- **WHEN** the user quotes a selection
- **THEN** no request leaves the device and nothing is recorded in telemetry

#### Scenario: Telemetry carries no time or text

- **WHEN** the transcript draws a separator or a message time
- **THEN** no breadcrumb, span, log event or app event holds the text, time, date or title
