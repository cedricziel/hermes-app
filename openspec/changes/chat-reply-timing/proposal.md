# Proposal

## Why

A reply that finished while the app was open now carries both the moment it
started and the moment it finished, but the transcript only shows the finish
time. A reader cannot tell whether an answer took two seconds or four minutes,
which matters when judging a slow model, a long tool run or a stalled turn.

## What Changes

- **A reply's duration in its action row.** A finished reply whose start and
  finish times the app both holds shows how long it took, muted, directly after
  its local time: "took under a second", "took 3 seconds", "took 1 minute
  5 seconds", "took 2 hours". A failed, stopped or lost reply that has both
  times shows its duration too.
- **No new data.** The pair is `ChatMessage.createdAt` and
  `ChatMessage.finishedAt`; the latter is stamped by `_finish` when a live turn
  settles. A reply read from history has no finish time, and a pair whose finish
  is before its start (a clock that moved backwards) shows no duration. The
  server, the gateway contract and the generated client are unchanged.
- **Localized in English and German**, with ICU plurals for seconds, minutes and
  hours, so the words agree with the numbers.
- **Compact and out of the way.** The duration is one more child of the action
  row's existing `Wrap`, in the muted `labelSmall` role, so it wraps instead of
  overflowing at 320 pt and twice the text size.

Non-goals:

- A duration for a reply read from history, a tool call, a subagent or a whole
  chat; only a live reply's own start and finish times are used.
- A progress clock while the reply runs, or any countdown.
- Storing the start or finish time on the server, or changing any API, RPC or
  generated client.
- Telemetry about durations. Nothing about a reply's timing leaves the device.

## Capabilities

### New Capabilities

- `chat-reply-timing`: the duration shown in a finished reply's action row, the
  cases that show none (history, a missing or reversed pair), its localized
  forms, and its layout in a narrow, large-text action row.

### Modified Capabilities

None. `chat` and the in-flight `chat-transcript-chronology` keep their
requirements; this adds a transcript affordance no current requirement covers.

## Impact

- Code: `lib/src/chat/widgets/reply_duration.dart` (new pure helpers),
  `lib/src/chat/widgets/message_actions.dart` (the row), and
  `lib/src/chat/widgets/chat_builders.dart` (computing the pair for the row),
  plus the `chat/widgets` ARB blocks and the Widgetbook use cases.
- Platforms: all five app platforms. No native, entitlement, manifest or Xcode
  change.
- Security and privacy: a duration stays in the widget tree. No time, duration,
  message text or chat title reaches a breadcrumb, span, log event, app event,
  the surface snapshot, a notification or the watch. App Lock keeps covering the
  transcript as it does today.
- Observability: None. The duration explains itself to the reader and adds no
  diagnostic value over the transcript; any signal would only risk carrying a
  time. No span, log event or breadcrumb is added.
- No dependency, backend or contract change.
