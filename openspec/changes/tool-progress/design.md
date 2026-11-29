# Design

## Facts

- Hermes 0.23 emits `tool.progress` on `/api/ws` for an MCP server's `notifications/progress` for a running call, throttled to one per 500 ms per call. The payload (`ToolProgressPayload` in `openrpc/hermes-gateway.openrpc.json`) has required `tool_id` (string) and `name` (string) and `progress` (number), and optional `total` (number), `percent` (integer) and `message` (string). The frame is session-scoped: `GatewayEvent.sessionId` is the reply's runtime session.
- `tool.start` gives the call the same `tool_id`, so the card can be found by id. `tool.complete` settles it. A call with no id cannot be keyed; the app shows nothing for it.
- The card is built deep in `ToolCallGroup` from a `List<ToolCall>` carried in the message metadata. Changing a `ToolCall` means a new reply mapping, a chat-list notification and a rebuild of the reply's row (see `ChatController._updateReply`). That is too much for a frame that can come twice a second.

## Decision 1: the report lives beside the messages

`ToolProgressStore` (a `ChangeNotifier`, keyed by the pair of the reply's runtime session and `tool_id`) holds only the latest `ToolProgress` per running call. `ChatController` owns one (`chat.toolProgress`). The transport event `ToolProgressUpdated` is handled before the reply switch in `ChatController._onReplyEvent`: it looks for a call of the reply with that id that is still running, writes the store and returns. It does not call `notifyListeners`, does not map a message and does not touch the reply.

The card subscribes to the store in a `ListenableBuilder` that draws only the progress line, under the disclosure header. A frame notifies the store, so every mounted running card's progress builder re-runs (the non-owners return a const `SizedBox.shrink()`) and one line is laid out; the transcript, the reply text and the sequence of messages are untouched, and no chat listener fires. This is the chat-speed requirement of the change: N tiny builder callbacks and one line, not the list.

## Decision 2: the percentage is the server's, or there is none

`percent` is shown only when the frame carries it. `progress` and `total` are kept on `ToolProgress` (they are part of the report) but the card does not derive a share from them: a frame with `progress: 3, total: 12, percent: null` shows only its `message` (or nothing). The bar is determinate at `percent / 100`; no indeterminate bar is drawn for a percent-less frame, since a moving bar would state progress the server did not.

The percentage is clamped to 0..100 when the frame is mapped, so a server that overshoots cannot draw past the bar or print "140%".

## Decision 3: clearing

- The store is written only for a call the reply shows as `running` and not `preparing`, and only when the report can draw something (a percentage or a message). A bare `progress`/`total` report neither stores nor notifies, and clears an earlier bar rather than leaving a share the server stopped stating. A frame for an unknown or settled id clears that id and is otherwise ignored.
- After an event that can settle calls (`tool.complete`, a completion, an idle `session.info`, a rebuilt reply, a folded prompt) the controller drops the progress of every call of the reply that is no longer running.
- `_stopFollowing` (sign-out, server change, profile switch, session expiry, dispose) and App Lock's engagement clear the store; the reports are server text, as the billing details and checkpoint state cleared on lock already.
- The card draws the line only while its call is `running`, so even a missed clear cannot show a stale bar. The clear is about memory and truth, and is tested.

## Decision 4: privacy and leniency

- `ToolProgress.message` and `ToolProgressStore` hold server text in memory only. They are drawn in the chat only, and their `toString` prints neither text nor id. Nothing logs, spans, notifies, snapshots or sends them to the watch.
- The mapper is lenient: a frame without a non-empty string `tool_id` or with a non-numeric `progress` maps to null; a missing or mistyped `name`, `total`, `percent` or `message` leaves that field out. A malformed frame is dropped, never thrown.

## Platforms

iOS, Android, macOS, Windows, Linux. No watchOS change (the watch never gets tool text). No native entitlement, manifest or Xcode change.

## Invariants touched

- Privacy: server-provided text stays in the chat; no telemetry signal is added per frame (see the proposal's Observability note).
- Chat speed: a frame must not notify the chat or rebuild a message.
- Localization: the percentage is an ARB string in English and German.

## Observability

None. The frame is a display update; a per-frame breadcrumb, span or log would be noise and risks carrying server text. The existing reply-ended and reconnect records cover a stalled turn.

## Where the pieces live

- `lib/src/chat/tool_progress.dart`: `ToolProgress`, `ToolProgressStore`.
- `lib/src/chat/chat_transport.dart`: `ToolProgressUpdated`.
- `lib/src/chat/gateway/gateway_event_mapper.dart`: the `tool.progress` case and its decoder.
- `lib/src/chat/chat_controller.dart`: the store, clearing in dispose and `_stopFollowing`.
- `lib/src/chat/chat_controller_streaming.dart`: `_onToolProgress` and the clearing after settle events.
- `lib/src/chat/widgets/tool_call_progress.dart`: `ToolCallProgress` (plain model).
- `lib/src/chat/widgets/tool_call_card.dart` and `tool_call_group.dart`: the store parameter and the listening line.
- `lib/src/chat/widgets/chat_builders.dart`, `chat_thread_view.dart`, `chat_thread_bindings.dart`: the store plumbing; `boundChatThreadView` takes it from `chat.toolProgress`.
- ARB: `chatWidgetsToolProgressPercent`.
