# Design

## Context

See `proposal.md` for the why and `specs/chat-structured-results/spec.md` for the contract. Today a
tool call is one `ToolCall` in a `kKindToolGroup` custom message; the opened card's body comes from
`ToolBodyRegistry.standardToolBodyEntries`, whose last entry is `RowsToolBody` (flat rows) and whose
fallback is the generic input/result sections. `ChatThreadView` already has the chat's
`onSend` callback (the composer's own path) and the tool group already accepts per-call widgets
through its `preview` slot pattern.

## Goals / Non-Goals

**Goals:**

- One plain, testable data model and one strict parser, independent of Flutter.
- A registry where a part type is one ordered entry, a declining builder falls through, and the
  fallback is a real state.
- A part drawn under the call in the assistant transcript, replacing the rows body, with no raw
  `ui` JSON repeated.
- Choice parts that send through `onSend` and then become a receipt.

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
- **Caps as constants next to the parser** (`kChatDataPartFactsLimit`, etc.) so a test names the
  exact boundary. The 2,000-character cap is measured in runes (`characters` is not needed; a strict
  code-unit count is enough and deterministic).
- **Link safety via `PageLink`** (`lib/src/chat/page_link.dart`), already used by tool link bodies:
  `PageLink.parse(url).opens` decides whether a part's link is a control, and `copyText`/`host`
  supply the shown text. No new URL rules and no `Image.network`/`NetworkImage` (an existing guard
  already bans both in `lib/`).
- **Registry in `lib/src/chat/parts/chat_part_registry.dart`.** `ChatPartEntry(type, builder)` in
  order; `ChatPartRegistry.build(part)` tries entries whose type matches, catches a throw, then
  tries a final `fallback` entry. The standard registry maps each type to a widget and uses
  `ChatDataPartEmpty` as fallback, e.g. for a `card` with nothing to show. The registry returns a
  `Widget?`; `null` from every entry is the caller's cue to use the generic card. This mirrors
  `ToolBodyRegistry` so the two read alike, but is independent: it keys on the part type, not the
  tool name.
- **Ingress in the tool-call run.** `ToolCallGroup` gains an optional `partFor` builder and an
  optional `onPartChoose`/`receipts`. For each card it places the built part in a column directly
  under `ToolCallCard`, outside the disclosure, so it is visible without opening the card. To stop
  the raw JSON reappearing, `standardToolBodyEntries` gains an early entry whose predicate is a
  valid part and whose builder returns an empty body, so the card's details skip
  `RowsToolBody`/generic result while `Raw arguments` stays. Alternative: put the part only inside
  the opened details — rejected because a choice or progress part would be hidden until the reader
  opens a technical card.
- **Resolution result, not a bare part.** `ChatDataPartIngress.read(ToolCall)` returns
  `({ChatDataPart? part, String type, ChatDataPartOutcome outcome})`. It returns `part: null` for a
  missing `ui` (no event), for an error/cancelled call, and for any parse failure (`invalid`,
  `type: unknown` when the type is not one of the six). The widget layer records the breadcrumb.
- **Telemetry once per call.** A small stateful `ChatDataPartSlot` resolves once per call identity
  (keyed by `call.id` or a name+status fallback in memory), records `chat.part.rendered` and
  rebuilds when the call object changes. The crumb carries `type` and `outcome` only. `Breadcrumbs`
  is read through a `Provider` with the existing `Breadcrumbs.none` fallback, so the catalog and
  tests need no telemetry.
- **Receipts are plain memory.** `ChatPartReceipts` is a tiny plain store (a `Map<String, String>`
  of call key to chosen label) plus a `ValueNotifier`-free `Listenable`; `ChatScreen` owns one and
  passes it through `ChatThreadView`. The options widget shows `receipts.choiceFor(key)`; a tap
  first records the label, then calls `onSend(label)` exactly once. No store is needed where no
  send is possible (catalog, conversation windows, the quick panel), so those read as read-only with
  the localized reason. Alternative: persist the receipt in the tool result (impossible) or in
  preferences (out of scope; the part is not content that outlives the reply).
- **Widgets are plain models + callbacks**, one file per type under
  `lib/src/chat/parts/widgets/`, built in `widgetbook/chat_data_part_use_cases.dart` first. They use
  the app's theme text roles, `HermesColors`, spacing scale and radius tokens, and no literal
  English. A table scrolls horizontally inside a bounded box; a long cell cuts with an ellipsis and
  stays readable in the semantics label. Progress uses a themed bar (no plain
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
