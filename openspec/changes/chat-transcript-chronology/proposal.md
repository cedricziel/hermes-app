# Proposal

## Why

A long chat reads as one unbroken column of turns. Nothing says where one day ends and the next
begins, and no turn says when it happened, so a reader cannot place a reply against the rest of
their day. Quoting a sentence to answer it means retyping or copying it out of the chat.

## What Changes

- **Day separators in the transcript.** One separator, a heading with a line on each side, before
  the first message of each local calendar day: "Today", "Yesterday", or the localized date. No
  separator sits above the first day of the chat. The boundary follows the device's local time zone.
- **A local time on each message.** Every user bubble and every finished reply (in its action row)
  shows its local time, muted. A desktop pointer sees the exact date and time on hover, and a
  screen reader reads the exact time. A message without a timestamp shows none. The action row is a
  `Wrap`, so the time never pushes it into an overflow at 320 pt and 2× text.
- **Quoting selected reply text.** Selecting text in an assistant message offers Quote — a floating
  action on desktop, an item in the mobile selection toolbar. Quote inserts the selection into the
  composer at the cursor as a `> ` quoted Markdown block followed by a blank line, never sends it,
  never discards a draft, caps the selection at 4,000 characters, and copies the text exactly.
  Read-only surfaces offer no Quote.
- **No reply duration.** The app's model and gateway events carry a reply's creation time but no
  finish time, so this change shows none rather than inventing one.

Non-goals:

- A different timestamp format for the transcript and the sidebar; the existing relative-time and
  exact-time helpers are extended, not replaced.
- Grouping or folding turns by day, or a day overview in the sidebar.
- Recording new timestamps on the server or replaying them from history; no API change.
- Quoting in a user's own message, or quoting across several messages in one action.

## Capabilities

### New Capabilities

- `chat-transcript-chronology`: the day separators, the per-message time, the exact time offered to
  pointers and screen readers, the absent reply duration, and the quote action with its insertion
  rules and the surfaces that do not offer it.

### Modified Capabilities

None. `chat` keeps its requirements; this adds transcript chrome and a composer insertion that no
current requirement covers.

## Impact

- Code: `lib/src/chat/widgets/` (a day separator, a message time, a quotable selection around the
  assistant text, the quote insertion, the relative-time helper, `chat_builders.dart`,
  `message_actions.dart`, `chat_thread_view.dart`) and `lib/src/macos/menu_selection_area.dart`
  (pass a custom selection menu through). One `AppIcons` entry for Quote.
- Platforms: all five app platforms. No native, entitlement, manifest or Xcode change.
- Security and privacy: message text, times and dates stay on the device and in the widget tree. No
  message text, time, date or chat title reaches a breadcrumb, span, log or app event. Quote writes
  into the composer only and sends nothing. App Lock keeps hiding exactly what it hides today.
- Observability: None. Choosing a day separator, reading a time or quoting a sentence is a UI
  affordance that explains itself; a breadcrumb would carry no diagnostic value the user's own
  action does not already show, and could only add the risk of leaking time or text. No span or log
  event is added.
- No dependency, backend or contract change.
