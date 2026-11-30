# Design

## Context

See `proposal.md` for the why and `specs/chat-structured-results/spec.md` for the contract. Today a
tool call is one `ToolCall` in a `kKindToolGroup` custom message; the opened card's body comes from
`ToolBodyRegistry.standardToolBodyEntries`, whose last entry is `RowsToolBody` (flat rows) and whose
fallback is the generic input/result sections. `ChatThreadView` owns the chat's `onSend` callback
(the composer's own path), and `ToolCallGroup` builds each call's card in `_make`, which is where a
part joins the run.

## Goals / Non-Goals

**Goals:**

- One plain, testable data model and one strict parser, independent of Flutter.
- A registry where a part type is one ordered entry, a declining builder falls through, and the
  fallback is a real state.
- A part drawn under the call in the assistant transcript, replacing the rows body, with no raw
  `ui` JSON repeated.
- Choice parts that send through the chat's own send path and become a receipt once it accepts.

**Non-Goals:**

- Any controller, repository, request, storage or persisted receipt.
- A part in a user message, a notification, a snapshot or the watch.
- Editing the backend, `hermes_api`, or the pinned Hermes revision.

## Decisions

- **Model + parser in `lib/src/chat/parts/chat_data_part.dart`.** A sealed `ChatDataPart` with one
  subtype per type, all `const`. `ChatDataPart.parse(Object? json)` is pure and returns
  `ChatDataPart?`; null is every contract violation. It reads only JSON-decoded shapes
  (`Map<String, Object?>`, `List`, `String`, `num`), never Dart objects from a widget. Alternative:
  lenient coercion (trimming, truncating, dropping bad rows) — rejected because the spec says a
  broken payload falls back, and silent repair hides a producer's bug.
- **Caps as constants next to the parser** (`kChatDataPartMaxStringLength`,
  `kChatDataPartMaxFacts`, `kChatDataPartMaxColumns`, `kChatDataPartMaxRows`,
  `kChatDataPartMaxOptions`, `kChatDataPartMaxSteps`) so a test names the exact boundary. The
  2,000-character cap is measured in runes; a percent must be finite.
- **Link safety via `PageLink`** (`lib/src/chat/page_link.dart`), already used by tool link bodies:
  `PageLink.parse(url).opens` decides whether a part's link is a control, and `copyText`/`host`
  supply the shown text. No new URL rules and no `Image.network`/`NetworkImage` (an existing guard
  already bans both in `lib/`).
- **Registry in `lib/src/chat/parts/chat_part_registry.dart`.** `ChatPartEntry(type, builder)` in
  order; `ChatPartRegistry.build(part)` tries entries whose type matches, catches a throw, then
  tries a final `fallback` entry. The standard registry maps each type to a widget and uses
  `ChatDataPartEmptyView` as fallback, e.g. for a `card` with nothing to show or a table with no
  cell. It returns a `ChatPartRender` (`view`, `fallback`); a null `view` means nothing could be
  drawn and the generic card stays. This mirrors `ToolBodyRegistry` so the two read alike, but is
  independent: it keys on the part type, not the tool name.
- **Ingress in the tool-call run.** `ToolCallGroup` gains `onPartChoose`, `onOpenLink` and
  `partReceipts` and places a `ChatDataPartSlot` in a column directly under `ToolCallCard`, outside
  the disclosure, so the part is visible without opening the card. To stop
  the raw JSON reappearing, `standardToolBodyEntries` gains an entry whose predicate is a valid part
  and whose builder returns an empty body. It sits after every named view and before the rows
  fallback, so a terminal, search, link, file or memory call keeps its own result (a memory-full
  warning included) and only a tool with no view of its own skips the generic result; `Raw
  arguments` stays. Alternative: put the part only inside
  the opened details — rejected because a choice or progress part would be hidden until the reader
  opens a technical card.
- **Resolution result, not a bare part.** `resolveChatDataPart(ToolCall)` returns a
  `ChatDataPartResolution` (`part`, `type`, `outcome`). It returns `part: null` for a missing `ui`
  (no event), for an error/cancelled/running call, and for any parse failure (`invalid`,
  `type: unknown` when the type is not one of the six). The widget layer records the breadcrumb.
- **Telemetry once per call.** A small stateful `ChatDataPartSlot` resolves once per call object
  identity, the read receipt and the send/open callbacks; it records `chat.part.rendered` when the
  outcome changes and re-resolves when the parent hands it another call or another callback (so a
  slot rebuilt without a send path cannot keep the old one). The options view keeps its element at
  the same position across a re-resolve while its prompt goes out (the same slot builds the same
  widget type), so its state survives without a per-part key; an accepted choice is written to the
  chat's receipt store before that state checks whether it is still mounted, so even a replaced
  row starts read-only. The crumb carries
  `type` and `outcome` only. `Breadcrumbs` is read through a `Provider` with the existing `Breadcrumbs.none` fallback, so
  the catalog and tests need no telemetry.
- **Receipts are plain memory.** `ChatPartReceipts` is a tiny plain store (a `Map<String, String>`
  of call key to chosen label); the main screen, each conversation window and the quick panel own
  one, call `follow(profile:, chatId:)` on every build (a list re-read with the same id keeps it)
  and pass it through `ChatThreadView`. A tap awaits the send and records the label only when the
  chat accepted it; while it waits the choices are disabled, and a part send takes no attachments
  and leaves the composer's draft alone. Each surface passes its own send path when its composer
  can send; the catalog and a composer that is off show the localized reason, and the main screen
  also drops it while App Lock covers the app.
  Alternative: persist the receipt in the tool result (impossible) or in preferences (out of scope;
  the part is not content that outlives the reply). A call without an id uses its position in the
  run, so two messages whose ids are both empty can share a receipt key for the same position, as
  in the tool-call expansion store.
- **Widgets are plain models + callbacks**, one file per type under
  `lib/src/chat/parts/widgets/`, built in `widgetbook/chat_data_part_use_cases.dart` first. They use
  the app's theme text roles, `HermesColors`, spacing scale and radius tokens, and no literal
  English. A table scrolls horizontally with fixed-width columns, draws its first 50 rows and adds
  the rest on request, and cuts a cell to 120 characters, so untrusted text cannot stall layout;
  the semantics label keeps the total. Progress uses a themed bar (no plain
  `CircularProgressIndicator`).

## Risks / Trade-offs

- [A part duplicates what the raw result says] → it replaces the rows body; the card's own
  `Raw arguments` disclosure remains the escape hatch, and a parse failure shows the generic card.
- [A choice is sent into a running turn] → it goes through `onSend`, which already queues or
  refuses exactly like the composer; the part never calls the transport.
- [A chosen label outlives the transcript row] → the receipt is in memory only: the screen owns
  the store, keeps it while the same chat is open (so a row scrolled away and back stays a
  receipt), and clears it on another chat or profile. Nothing is persisted; the sent prompt is in
  the transcript anyway.
- [A malicious payload looks like UI] → text only, no HTML, no network, links through `PageLink`;
  caps bound layout cost.
- [A new type needs two edits (model + registry)] → that is the design: a typed part cannot exist
  without a parser branch, and the registry entry is one line.

## Platforms

iOS, Android, macOS, Windows, Linux and watchOS. Plain Flutter widgets; no native entitlement,
manifest or Xcode project change.

## Invariants touched

- API layering: no request, no repository; nothing to route through `hermes_api`.
- Telemetry: opt-in and swallowed; the new breadcrumb goes through `Breadcrumbs`, with fixed
  `type`/`outcome` values only. It is recorded in `ChatDataPartSlot`, in the widget layer.
- Auth/App Lock: a part holds no token or secret; with App Lock up no send callback is passed, so
  choices read as unavailable.
- Privacy: no part content in any signal, surface, notification or storage.

## Migration Plan

No migration: the feature is additive and inert until a tool result carries `ui`. Rollback is
reverting the PR; no stored state to clean.

## Open Questions

None.
