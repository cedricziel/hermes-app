# Spec Delta

## Purpose

Shows how long a finished reply took, from the moment it started to the moment
it settled, as a small muted duration in the reply's action row.

## ADDED Requirements

### Requirement: A finished reply shows how long it took

The action row of a reply SHALL show how long it took when the app holds both
the moment the reply started and the moment it finished, and the finish is not
before the start. The duration SHALL be muted and shown after the reply's local
time. A reply with no finish time, such as one read from history, SHALL show no
duration. A pair whose finish is before its start SHALL be treated as no pair.

#### Scenario: A live reply shows its duration

- **WHEN** a reply started and finished while the app was open, with both times
  known and the finish at or after the start
- **THEN** its action row shows the duration after its local time

#### Scenario: A failed or stopped reply shows its duration

- **WHEN** a reply failed, was stopped or was lost, and the app holds both its
  start and finish times
- **THEN** its action row shows its duration

#### Scenario: A reply from history shows no duration

- **WHEN** a reply was read from history and carries no finish time
- **THEN** its action row shows no duration

#### Scenario: A missing or reversed pair shows no duration

- **WHEN** either time is missing, or the finish is before the start
- **THEN** no duration is shown

### Requirement: The duration uses a localized compact form

The duration SHALL use one localized form: under a second; whole seconds under
a minute; whole minutes with the remaining seconds when they are not zero;
whole hours with the remaining minutes when they are not zero. Seconds, minutes
and hours SHALL use ICU plurals, so the words agree with the number, in every
released locale.

#### Scenario: Under a second

- **WHEN** a reply took less than one second
- **THEN** its duration reads as the localized "under a second" form

#### Scenario: Whole seconds

- **WHEN** a reply took 1 second or 59 seconds
- **THEN** its duration reads as that number of seconds, singular for one

#### Scenario: Minutes and seconds

- **WHEN** a reply took 60 seconds or 61 seconds
- **THEN** its duration reads as one minute, and as one minute one second for
  the second case

#### Scenario: Hours and minutes

- **WHEN** a reply took one hour, or one hour and one minute
- **THEN** its duration reads as one hour, and as one hour one minute for the
  second case

#### Scenario: German agrees with the number

- **WHEN** the interface is German and a reply took one second and then two
  seconds
- **THEN** the words are the German singular and plural forms

### Requirement: The duration fits the action row

The duration SHALL sit in the reply's action row as one more child of its wrap
layout, in the muted secondary text style, so that at 320 pt and twice the text
size the row wraps and nothing overflows.

#### Scenario: A narrow, large-text action row holds

- **WHEN** a reply's action row with its time, duration and actions is laid out
  at 320 pt and twice the text size
- **THEN** the row wraps and nothing overflows

### Requirement: Reply timing stays on the device

The app SHALL NOT send a reply's start time, finish time, duration or text to a
breadcrumb, span, log event or app event, and showing a duration SHALL make no
network request. App Lock SHALL keep covering the transcript as it does without
this change.

#### Scenario: Showing a duration records nothing

- **WHEN** the transcript draws a reply's duration
- **THEN** no breadcrumb, span, log event or app event holds the time, the
  duration or the text, and no request leaves the device
