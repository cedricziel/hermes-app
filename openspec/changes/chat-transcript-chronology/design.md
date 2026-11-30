# Design

## Where it lives

- `lib/src/chat/widgets/relative_time.dart`: add `daySeparatorLabel` (Today / Yesterday / the
  localized date) and `clockTimeLabel`, both on the existing `intl` date formatting and
  `chatCheckpointsPageTime*` helpers, so no second date format appears.
- `lib/src/chat/widgets/day_separator.dart`: `ChatDaySeparator` (a heading with a rule on each side)
  and the pure helpers `localDayOf` and `startsNewLocalDay`.
- `lib/src/chat/widgets/message_time.dart`: `ChatMessageTime`, the muted local time with the exact
  time in its semantics and a hover tooltip on desktop.
- `lib/src/chat/widgets/quote_selection.dart`: `QuotableSelection` (the selection area around an
  assistant message) and the pure `insertQuoteIn` / `quoteBlockFor` functions that cap and place the
  quoted block.
- `lib/src/chat/widgets/chat_builders.dart`: draws a separator above a message whose local day
  differs from the one before it (read live from the flyer `ChatController`), gives a user bubble its
  time, and carries a `onQuote` callback into the assistant text.
- `lib/src/chat/widgets/message_actions.dart`: an optional time in the action row, and the Quote
  action stays out of this row (it belongs to the selection).
- `lib/src/chat/widgets/chat_thread_view.dart`: turns a quoted selection into an insertion in its
  own `composerController`, and focuses the composer. Surfaces that pass no controller (the catalog)
  cannot quote.
- `lib/src/macos/menu_selection_area.dart`: pass an optional `contextMenuBuilder` through to the
  `SelectionArea`, so the chat can add Quote to the menu the macOS Edit menu already tracks.

## Day boundary

A message's day is `createdAt.toLocal()`'s year, month and day, never elapsed hours: a 23- or 25-hour
DST day is still one day, and two instants in different UTC offsets that are the same local day stay
together. The separator only appears when a previous message exists and its local day differs, so the
first day of the chat has none, and a loaded older page can only add a separator at a real boundary.
The label is computed when the row builds; "Today" turning over at midnight is a rebuild away.

## Layout and large text

`ChatDaySeparator` is a `Row` with two `Expanded` rules and a `Flexible` label, so a long localized
date at 2× text wraps instead of overflowing. `MessageActions` is already a `Wrap`; the time joins it
as one more child, so 320 pt and 2× text wraps rather than overflows. The user's time sits under the
bubble in a shrink-wrapped `Column`, right-aligned. Both use the `labelSmall` role and
`hermesColors.subtleText`, never a literal size or colour.

## Quote

Selection text is read from `SelectionArea.onSelectionChanged` (`SelectedContent.plainText`). On a
touch platform the same text is offered through the `contextMenuBuilder` item; on a desktop the
`QuotableSelection` shows a floating named icon button at the message's top-right while a selection
is non-empty. `insertQuoteIn` takes the composer's current `TextEditingValue`, keeps everything
before and after the cursor, prefixes each selected line with `> `, ensures a blank line before and
after the block, caps the selection at 4,000 characters, and returns a collapsed selection after the
inserted block. It never calls send and never asks `ChatController` anything.

## Platforms

All five app platforms; no watchOS change. No native entitlement, manifest or Xcode project change.
`SelectionArea`'s menu is Material/Cupertino per platform; the desktop floating action is shown only
when `isTouchPlatform` is false.

## Invariants and observability

The change touches no token, secure storage, auth, REST client or telemetry. Message text, times,
dates and titles never leave the widget tree; the new widgets record no span, log event, app event or
breadcrumb. App Lock keeps its existing covers. Nothing about the backend contract changes: the
timestamps are the ones `ChatMessage.createdAt` already carries from `/api/sessions` and the gateway,
and a reply has no finish timestamp in either today.
