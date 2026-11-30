# Design

## Where it lives

- `lib/src/chat/widgets/reply_duration.dart`: two pure functions.
  `replyTook(startedAt, finishedAt)` answers a non-negative `Duration` or null,
  so a missing time and a clock that moved backwards are decided once, in a
  unit-tested place. `formatReplyDuration(l10n, took)` turns a duration into the
  localized fragment.
- `lib/src/chat/widgets/message_actions.dart`: an optional `Duration? duration`
  that joins the row's existing `Wrap`, after `ChatMessageTime`, in
  `textTheme.labelSmall` and `hermesColors.subtleText` (the same muted role the
  time uses). The empty-row guard also accepts a duration so the row can never
  draw for one alone.
- `lib/src/chat/widgets/chat_builders.dart`: reads `kMetaFinishedAt` from the
  flyer message once, uses it for the shown time (`finishedAt ?? createdAt`, as
  before) and computes `replyTook(message.createdAt, finishedAt)` for the row.

## The pair

`ChatMessage.createdAt` is the moment the reply started: the placeholder a send
creates (`chat_controller_sending.dart`), not the prompt's time. `finishedAt` is
stamped by `_finish` (`chat_reply.dart`) at the completion, failure, loss or
stop of a live turn, and the mapper carries it as `kMetaFinishedAt`. A reply read
from history has `createdAt` only, so it has no pair and shows no duration; the
stored row's time is still shown as today. The server, the gateway events and
the generated client are untouched: no new backend data is needed.

`replyTook` compares instants, so a local `finishedAt` and a UTC `createdAt`
of the same pair give the same answer; `DateTime.difference` works across the
two. A negative difference is not clamped to zero, because "the clock moved
backwards" and "it was instant" are different facts and only the second is
true; both show no meaningful span, and zero renders as "under a second".

## Forms

The smaller unit is left out when it is zero, matching the app's existing
compact duration style (`formatAllowanceResetDuration`: whole minutes, whole
hours, days with hours): under a second, N seconds, N minutes (M seconds only
when M is not zero), N hours (M minutes only when M is not zero). Seconds,
minutes and hours are full localized words with ICU plurals, not abbreviations,
so German gets its own agreement ("1 Sekunde" / "2 Sekunden"). The messages are
lower-case fragments because they follow the reply's time in the same muted
line; they are not joined with a separator, so no punctuation is translated and
a screen reader reads the time and then the fragment as two nodes.

## Layout and large text

`MessageActions` is already a `Wrap`. The duration is one child with the same
8 pt trailing padding as the time, so at 320 pt and 2× text it moves to a second
line instead of overflowing. It uses the theme's `labelSmall` role and
`hermesColors.subtleText`, never a literal size or colour, so it follows the
text scale and both themes.

## Platforms

All five app platforms; no watchOS change. The widget is the same everywhere and
uses no platform-specific chrome. No native entitlement, manifest or Xcode
project change.

## Invariants and observability

The change touches no token, secure storage, auth, REST client or telemetry. It
records no span, log event, app event or breadcrumb: the duration explains
itself to the reader, and a signal would carry a time for no diagnostic gain.
Message text, times and durations stay in the widget tree; App Lock keeps its
existing covers. Nothing about the backend contract changes.
