# Proposal

## Why

Hermes 0.23 relays an MCP server's `notifications/progress` for a running tool call as a `tool.progress` frame on `/api/ws`, at most one per 500 ms per call. A long call (an index, a download, a batch job) shows only a spinner and an elapsed time in this app, while the server is stating how far it has got and often what it is doing. The app drops the frame today; `test/gateway/gateway_contract_test.dart` records it as a gap.

The value is a live percentage and the server's own status line on the call's card, updating in place, so a long call looks alive instead of stuck. The cost has to stay at zero for the chat: the transcript must not rebuild per frame (see the `hill-climb-chat-speed` skill).

## What Changes

- **A progress line on the running call's card.** While a call runs and the server reported a percentage, its tool card shows a thin progress bar and the percentage. When the frame carries a `message`, the card shows that line beside the percentage (or alone, when no percentage came). The line updates in place, keyed by the call's runtime session and `tool_id`.
- **No invented percentage.** A frame with `progress` and `total` but no `percent` shows its message only; the app never derives a share the server did not state.
- **Cleared when the call settles.** A completion, a failure, a stop or a lost turn drops the line with the call's running state, and a late frame for a settled call is dropped, so a stale bar never outlives its call.
- **The frame is classified as shown** in `test/gateway/gateway_contract_test.dart`, with the reason.
- **No list rebuild per frame.** The report lives beside the messages, in a store the cards listen to; a progress frame notifies the store (each mounted running card's progress builder re-runs, the non-owners returning a const `SizedBox.shrink()`), lays out one line, and notifies no chat listener, adds no message and touches no reply text.

## Non-goals

- Progress for a tool call read from history, for a settled call, or for a call Hermes did not name: nothing is shown.
- A percentage derived from `progress`/`total`, an estimate, an animation between frames, or a count such as "3 of 12".
- Progress in the Activity panel, notifications, the Lock Screen, Live Activities, widgets, Spotlight, the surface snapshot or the watch.
- A new gateway call, REST route, setting, or per-server capability probe. The frame is optional: a server that never sends one shows what it shows today.
- Reading progress for a call of another session or another open chat.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `chat`: a running tool call's card can carry the server's own progress percentage and status line from `tool.progress`, with the bounds and clearing rules; the backend contract record lists the frame as shown.

## Impact

- `lib/src/chat/chat_transport.dart` gains `ToolProgressUpdated`; `gateway/gateway_event_mapper.dart` maps `tool.progress` leniently (a missing or mistyped field drops the frame, never throws).
- `lib/src/chat/tool_progress.dart` (new) holds `ToolProgress` and `ToolProgressStore`, a listenable keyed by tool id. `ChatController` owns one, records a frame only for a call it is showing as running, and clears it on settle and when following stops.
- `chat_controller_streaming.dart` handles the frame before the reply is touched, so no reply changes and no chat listener fires.
- `widgets/tool_call_progress.dart` (new) draws the line; `ToolCallCard` shows it under its header through a `ListenableBuilder`; `ToolCallGroup`, `buildChatBuilders`, `ChatThreadView` and `boundChatThreadView` pass the store down (the bindings take it from `chat.toolProgress`).
- New ARB key for the percentage (English and German), Widgetbook use cases for the card with and without a percentage and with a message only.
- `docs/architecture/chat.md` and `docs/architecture/gateway.md` record the frame and the store.
- No REST route, no OpenAPI or `hermes_api` change (the frame is in `openrpc/hermes-gateway.openrpc.json`), no native, entitlement or manifest change.

## Security and privacy

- `message` is server-provided tool text. It is drawn in the chat only: never in a breadcrumb, span, log event, notification, Live Activity, widget, Spotlight entry, the surface snapshot or the watch. `ToolProgress` and `ToolProgressStore` print no text or id from `toString`.
- The report lives in memory for the life of the running call and is dropped when the call settles and when following stops (sign-out, server change, profile switch, dispose).
- No token, credential or secure-storage change.

## Observability

- None beyond what exists. A progress frame is a display update at most twice a second; a span, log event or breadcrumb per frame would add noise and could carry server text, and the outcome the app already records (`chat.reply.ended`, the gateway reconnect events) covers a turn that stalls. The privacy rule is the reason there is no per-frame signal.
