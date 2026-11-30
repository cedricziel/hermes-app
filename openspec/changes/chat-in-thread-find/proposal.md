# Proposal

## Why

The only search the app offers is the sidebar's cross-chat search, which reads the
dashboard and replaces the thread list. Inside a long conversation a reader has no way to
find a phrase they remember: they scroll, or they search every chat and lose their place.
A find surface over the messages already on screen closes that gap without a request.

## What Changes

- A **Find in Conversation** surface over the open chat: a query field, the matching
  messages with a short snippet and their author, a result count, and next/previous. Picking
  a result scrolls the transcript to that message.
- Find searches only the messages already loaded in the open chat. It sends no request and
  reads no history. When older messages are not loaded, the surface says so and offers
  nothing that would silently miss them (no "search the server" action, no result that
  claims to be complete).
- Matching is case-insensitive plain text over the text a message shows: the query is
  trimmed and capped at 200 characters, a blank query shows nothing, and snippets are cut
  around the hit to at most 120 characters. Tool arguments, tool output, reasoning and
  request cards are not searched.
- Entry points: **Edit > Find in Conversation** with ⌥⌘F on macOS and iPad, the same
  command with F3 on Windows and Linux, and a header button on phones. ⌘F stays the
  cross-chat search. Escape and a close button dismiss the surface; the composer keeps
  working while it is open.
- The surface is offered by the main chat and by conversation windows. The quick panel
  offers none.
- The widget is a plain-model component with catalog use cases (empty, results, no
  results, older messages not loaded; light and dark; phone and desktop width; 2× text).

## Capabilities

### New Capabilities

- `chat-find`: finding text in the messages already loaded in the open conversation,
  including the entry points, matching rules, and the surface's read-only scope.

### Modified Capabilities

- `ipad-keyboard-commands`: the iPad menu list gains the Edit menu with Find in
  Conversation… (⌥⌘F), and a requirement says ⌘F stays the sidebar's chat search.

## Impact

- `lib/src/chat/find/` (matcher and surface widget), `lib/src/chat/chat_screen_*.dart`,
  `lib/src/chat/widgets/{chat_thread_view,following_chat_list}.dart`,
  `lib/src/windows/{conversation_window_screen,conversation_windows,conversation_windows_menu}.dart`,
  `lib/src/macos/{mac_commands,menu_layout,mac_menu_bar}.dart`,
  `lib/src/navigation/desktop_menu_models.dart`, the ARB files and `widgetbook/`.
- No server route, RPC method, dependency or platform permission is added. Nothing new is
  persisted.
- Security and privacy: the query is typed into a widget and compared in memory. It is
  never logged, sent, written to preferences or put into a breadcrumb, a span or a
  notification. The surface shows only text the transcript already shows.
- Observability: none. Matching is local, instant and has no failure mode to count; a
  breadcrumb would carry a reader's search habit for no diagnostic gain, and the privacy
  rules would forbid the query itself in any signal. Nothing applies here.
- Non-goals: searching unloaded history or the server; highlighting hits inside the
  transcript; replacing ⌘F or the sidebar's cross-chat search; searching tool arguments,
  tool output, reasoning or attachments; find in the quick panel.
