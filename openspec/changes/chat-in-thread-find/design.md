# Design

## Context

See `proposal.md` — Why.

- Transcript state lives in `ChatController.selectedThread.messages`
  (`List<ChatMessage>`), rendered by `ChatThreadView` → `Chat` (`flutter_chat_ui`) →
  `FollowingChatList` (`ChatAnimatedList`). Each thread has its own
  `InMemoryChatController`, so the loaded messages are the only ones the list can show.
- `ChatMessage` carries `content` (the text, live), `displayText` (what a command or
  stored row shows instead of the prompt) and `sealedProse` (prose written before a tool
  call), each mapped to a text bubble or a custom card. Tool arguments, results,
  reasoning, approvals and clarifications are not message text.
- `InMemoryChatController` mixes in `ScrollToMessageMixin`; `ChatAnimatedList` attaches
  `scrollToMessageId`/`scrollToIndex` through the `scrollview_observer` package. This is
  the existing way to jump by message id without rebuilding the list.
- `FollowingChatList` keeps the list at the bottom while content grows; a jump has to stop
  that, or the next growth pulls the reader back down.
- Menu items are declared once in `menuLayout` (`MenuEntry` with `MacCommand`, a Mac/iPad
  chord and Windows/Linux chords); screens offer the command through `MacCommandScope`.
  ⇧⌘F is View > Show Files (`MacCommand.showFiles`) on macOS and Ctrl+Shift+F on Windows
  and Linux, so it cannot also be Find in Conversation.
- The Mac Edit menu is hand-built in `macMenus`; the iPad and the optional Windows/Linux
  menu bar read `menuLayout` sections.
- A conversation window is its own engine with no menu bar; the main engine's
  `ConversationWindowsMenu` routes menu commands to the key window over the window link
  (`kInspectorWindowCommand` is the pattern).

## Goals / Non-Goals

Goals:

- One matcher with no widget dependency, tested on its own.
- One plain-model surface widget, built in the catalog before any screen wiring.
- Jump through the existing list API, not a rebuilt list or a second scroll view.

Non-goals:

- Highlighting matches inside the transcript.
- Searching history the chat has not loaded.
- A second search box in the quick panel.

## Decisions

### One hit per message, in transcript order

Each loaded message contributes at most one hit: its first match in the order its searchable
text is shown (`displayText ?? content`, then `sealedProse`). The count is then "messages",
which matches what the list shows and what next/previous moves through. A message that says
the same word three times is one row, not three.

Alternative: one hit per occurrence. Rejected: the results would repeat the same message
with near-identical snippets, and next/previous would appear stuck.

### Searchable text

`displayText ?? content` plus every `sealedProse` text. Reasoning (`reasoning`,
`toolCalls[].reasoning`) and tool arguments/results are excluded: they are not what the
message says, and searching tool JSON would make short queries match nearly every reply.

### Case folding with `toLowerCase`

Plain `String.toLowerCase` on both sides, then `indexOf`. No regex, so a query with `.` or
`(` is literal text. Locale-sensitive folding is not worth a dependency here; a Turkish `İ`
is an accepted limit.

### Query normalized like the text, snippet cut to 120

Matching runs against the text with each whitespace run collapsed to one space, so the
query is normalized the same way before it is capped at 200 characters: a pasted line break
or a double space matches the message's single space instead of never matching anything.
Snippets are built from that normalized text (case preserved), keep 60 characters either
side of the hit up to a hard 120 whatever the match's own length (a 200-character query
shows the start of the hit), and pass through `safePathText` so bidi controls and invisible
characters are drawn as placeholders instead of reordering the row.

### The surface is a widget in the transcript column, not an overlay

`ChatThreadView` gains an optional `findBar`, drawn in the transcript's own slot below the
header, the activity line, any branch or workspace notice and the Bot Chat banner, and
above the transcript. It scrolls nothing by itself, leaves the composer in its own
`Positioned` slot, and dismisses with Escape (through `CallbackShortcuts` above the field)
or its close button. A sheet or dialog would take the composer and the transcript behind it
away, which the request forbids. The field owns its text and caret: a keystroke only resets
the active hit, so typing in the middle of a query or an input method's composition is left
alone. Picking a match makes a row a button a screen reader can activate
(`Semantics.onTap`, not a button flag alone).

The panel keeps the last search and recomputes it only when the query or the messages'
text changed (keyed by the query, the count, and the last message's identity and text
length), because a streaming reply rebuilds the panel on every chunk. Chat switching closes
the surface: `ChatScreen` remembers the profile and chat it opened on and drops it when the
selection moves. A chat whose own first page is still loading or failed says so instead of
"No matches".

The panel and the transcript share one `Expanded` slot of the transcript column, and a
`LayoutBuilder` inside it bounds the panel by the room the fixed rows above leave — the
header (including the folder row a large text size puts under the phone bar), the activity
line and any branch or workspace notice. The whole panel scrolls as one — field, count,
notes and hits — inside that room, with a 360 pt cap for the tall case; the field and the
count give way too, since at the largest text sizes they alone can be taller than a
phone's body once the keyboard is up. Without the bound a 375x667 phone with the keyboard
up overflowed the column by 58 px (157 px at 320x568); without the whole panel scrolling,
320x568 at 2x with a 260 pt keyboard overflowed by 17 px and a 667x375 landscape phone at
3x with 202 pt by 48 px; and with the folder row under the header, 320x568 at 2x by 9 px
and the 3x landscape case by 73 px. The scroll view is `Flexible` only under a bounded
height, since the catalog's `frame` leaves it open.

### Jump through `scrollToMessage`, and stop following first

A small `TranscriptJump` notifier is owned by the screen that shows the chat and passed to
`FollowingChatList` through `ChatThreadView`. On a request the list sets `_following =
false`, disarms the blank-list watchdog, lets the frame settle, then asks the
`InMemoryChatController` (read from the provider `Chat` installs) to `scrollToMessage` the
id. Following stays off until the reader scrolls back to the bottom, as after any manual
scroll up: a reply that keeps growing after the jump must not carry the reader back down
(`followingForTest` and the screen's growth test pin it).

Alternative: `Scrollable.ensureVisible` on the message's context. Rejected: a message far
off screen has no element, so the list could not reach it.

### Chords: ⌥⌘F and F3

⇧⌘F and Ctrl+Shift+F belong to View > Show Files, and Ctrl+Alt chords are out (AltGr on
Windows and Linux). Find in Conversation therefore takes ⌥⌘F on macOS and iPad (no text
editing binding, no system chord) and F3 on Windows and Linux (the platform's own find key;
F1, F5, F8 and F10 are the other function keys in use). ⌘F and Ctrl+F are untouched.
`menu_layout_test.dart` scans every platform's layout for a repeated chord, so a later item
cannot quietly take one.

### Edit menu placement

`menuLayout` gains an `edit` section holding the item. `macMenus` renders that section's
groups inside the native Edit menu after Select All, so macOS shows Edit > Find in
Conversation. The iPad menu bridge and the Windows/Linux menu bar read the same section, so
the item appears once per platform with the same label.

Alternative: put it in the Chat section next to Find. Rejected: two items named Find in one
menu read as duplicates, and the system put "find" in Edit.

### Conversation windows toggle their own surface

The window owns its Find state, like its inspector. The main engine offers
`MacCommand.findInConversation` from `ConversationWindowsMenu`, routed to the key window as
a new link command (`find`), mirroring `kInspectorWindowCommand`. While the quick panel is
shown the entry is disabled, so the panel never opens a find surface.

## Risks / Trade-offs

- A reader expects the count to cover the whole chat: the surface says older messages are
  not loaded, but only when older pages exist. The signal is `ChatController.hasOlder`,
  which the transcript's "Load older" row already follows; when it is false the note stays
  away.
- A jump to a message that is being removed (a chat re-read mid-jump) finds no index and
  does nothing; the reader is still on the results list, which is repainted from the live
  messages.
- ⌥⌘F differs from the ⇧⌘F the first draft of the request assumed; the clash with Show
  Files is the reason, and the clash test now enforces the rule.

## Migration Plan

None: a new surface with no stored state, no server call and no data migration. Rolling
back is deleting the widget and its menu entry.

## Open Questions

None.
