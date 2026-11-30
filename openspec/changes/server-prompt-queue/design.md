# Design

## Server surface

Read from `openrpc/hermes-gateway.openrpc.json` at `openrpc/HERMES_REF` = `a428f5344f777ccafe389c79d5b09384abef1437`.

### Two documented shapes, no selector

The contract documents `session.create`, `session.resume` and `prompt.submit` twice, with different parameter and result shapes and **no field, header or method that says which one a call gets**:

- `methods` (the shape the app speaks today): `session.resume` → `SessionResumeResult`, which carries `inflight` (`InflightTurn` with `assistant`), `queued` as one `QueuedPrompt` (`user` text only) and `open_requests`; `prompt.submit` → `PromptSubmitResult` (`status` in `streaming`/`queued`/`redirected`/`steered`, `user_row_id`, and an optional `admission_id` with no `sequence`).
- `x-canonical-methods` (the admission surface): `session.create` / `session.resume` → `CanonicalSnapshot`, which has `pending` (the admission list) and `running`, but **no `inflight`** — and `additionalProperties: false`, so the canonical shape cannot also carry the legacy fields; `prompt.submit` → `CanonicalSubmitResult` (`AdmissionStatus`).

The app reads `inflight.assistant` today (`hermes_gateway_transport_reconnect.dart`), so the reply restore and the queue read pull on the two shapes at once. This design does not invent the selector: it requires the app to read `pending` from **the session answer it already receives** and to keep reading `inflight` **when that answer carries it**, and it leaves the mechanism that makes an answer carry one shape, the other, or both as the first thing task 2.1 settles against a real gateway. Until it is settled, the requirement is the conservative one: an answer without `pending` shows no queue, and the reply path is unchanged.

### Methods

- **Submit.** `prompt.submit` in the canonical shape (`CanonicalSubmitParams`): `session_id`, `text`, `submission_id`, `input_id`, `queued`, `attachments`, `profile`, `surface`, `model_override`, … The result is `CanonicalSubmitResult`: an `AdmissionStatus` or `{voice_stopped: true}`. `AdmissionStatus` = `admission_id`, `ref` (`profile_id`, `session_id`), `sequence`, `status` (`queued`, `started`, `unknown`, `terminal`), `outcome` (nullable string), `authority_epoch`, `execution_generation`. The legacy method entry is summarised as "Send a user turn to a live session; busy sessions queue / steer / redirect instead of refusing."; the canonical entry has no summary.
- **Control.** `prompt.receipt` (`session_id`, `admission_id`, optional `include_result`): "Current receipt of one admission the caller submitted (or controls)." It answers `PromptReceiptResult` (an `AdmissionStatus` plus `result` and `usage`). `prompt.cancel` (`session_id`, `admission_id`): "Retire a queued admission; a started one is interrupted in the same call." It answers `AdmissionStatus` and names no refusal. `prompt.replace_queued` (`session_id`, `admission_id`, `submission_id`, `text`, optional `attachments`): cancels the still-queued admission and admits the edited prompt as a new admission at the FIFO tail, in one write bound to the replaced admission. `prompt.steer_queued` (`session_id`, `admission_id`): hands a still-queued admission's text to the running turn; the admission reads `started` with that turn (pending snapshots mark it `steering`), settles `steered` when the turn completes with its text, else `interrupted`; a text the turn never consumed goes back to its queue place. `prompt.resolve_unknown` (`session_id`, `admission_id`, `execution_generation`): "Acknowledge a turn lost across an owner restart; the FIFO behind it resumes. Never requeues the lost input."
- **Refusals, by the method that documents them.** Only two summaries name codes: `prompt.replace_queued` → `admission_started`, `admission_conflict`, `queue_full`, `unsupported_control`, `not_found`; `prompt.steer_queued` → `admission_started`, `session_idle`, `steer_unavailable`, `unsupported_control`, `not_found`. No refusal code is documented for `prompt.submit`, `prompt.cancel`, `prompt.receipt` or `prompt.resolve_unknown`; those are read as "an error", and the app shows the code it got.
- **Read.** `CanonicalSnapshot.pending` is a list of `CanonicalPendingAdmission`: `admission_id`, `ref`, `sequence`, `status`, `outcome`, `authority_epoch`, `execution_generation`, `input_id`, `text`, `controls` (nullable list of `steer`, `replace`) and `steering`. There is no submitter field. `SessionResumeResult` / `SessionActivateResult` carry `queued` as one `QueuedPrompt` with a `user` text and no id, which cannot address a control call.
- **No push for admissions.** `x-notifications` has no admission event. A change made by another client is seen at the next snapshot read (opening a chat, resume, reconnect, app to front), not by polling.

## What the app has

- `chat_controller_queues.dart` (829 lines): restore from the protected store, `_hiddenQueueOrder`, `_restoredQueues`, `_suspendedQueues`, `_drainQueue`, `_awaitSettle` with a 2 s timer, `_dispatchProtected`, `_enqueueProtected`, `_acceptedQueue`, `_removeProtectedQueue`, `_queueIdentityChanged`, `_prepareQueueDeletion`, and the `_ProtectedQueuedSend` claim.
- `chat_controller_requests.dart`: `_Hold` (`none`, `asked`, `askedEnded`, `stopping`, `paused`), `_turnEnded` / `_finishTurnHold`, `_queueTurnReady`, the stop path's hold transitions.
- `lib/src/chat/queue_storage/`: `durable_queue_store.dart`, `queue_record.dart` (`QueueRecordState`, `QueueScope`, attachments), `queue_persistence.dart`, `queue_broker.dart`, `queue_keys.dart`, `queue_directory.dart`.
- `chat_transport.dart`: `send(..., queued: false)`; `hermes_gateway_transport_sending.dart` sends `queued: true` and reads the legacy `status`.
- The screen: `queuesVisible` (false under App Lock), `queuedIn(thread)`, `queuePaused(thread)`, `queueBusy`, `removeQueued`, `sendQueued`, `queueErrorIn`, `queueNeedsReview`, plus `widgets/queued_prompts.dart` and `widgetbook/queue_recovery_use_cases.dart`.
- Voice turns refuse while a queue holds prompts (`VoiceTurnRefusal.queuePaused`, `busy`); workspace moves and a full restore are refused while queued prompts exist.
- Tests that name the store: `test/chat/queue_storage/*` (6 files), `test/chat/durable_queue_recovery_test.dart`, `test/chat/voice_turn_controller_test.dart`, `test/reaction_queue_test.dart`, `test/l10n/arb_layout_test.dart` (an area prefix for `chat/queue_storage`), `test/widgetbook_test.dart` (through the catalog use cases).

## Alternatives

1. **Keep the local queue** (do nothing). Rejected: it is the defect. Two orderings, two owners, a pause the server cannot represent, and a queue no other client can see.
2. **Hybrid** — server FIFO for ordering, local store as a durable outbox for the submission step. Rejected: it keeps the store, the claim, the restore path and the App Lock/sign-out rules alive for a window of milliseconds per send, and the owner's rule is no backwards-compatible layer. A lost answer is matched by `input_id` in the next snapshot instead, with no local state.
3. **Server queue with a local fallback** for a gateway that lacks admissions. Rejected: it is the same hybrid with a feature flag, it doubles the display rules, and the pinned contract carries the methods.
4. **Server queue only** — chosen.

## Decisions

1. **The admission FIFO is the only queue.** The app holds no queue, no ordering, no pause and no restore. A queue that disagrees with the server is impossible because there is only one.
2. **Submit is canonical, and an attempt is never repeated.** `prompt.submit` is sent with `submission_id` (this attempt) and `input_id` (this prompt, so a snapshot can match it), both generated once and never reused, plus `queued: true` when the chat's reply is pending. The app reads the returned `AdmissionStatus`. A lost answer is matched by `input_id` in the next snapshot and the prompt is **not** submitted again, as the app's existing never-resend rule says; the ids are not an idempotency key the app relies on for a retry. An answer that is not an admission is not a failure: the reply is followed as today and no queue row appears.
3. **The queue is read from the session answer, not polled.** The `pending` list of the session read that opens or resumes a chat is read there and then, again on reconnect and when the app comes to the front, and after each admission call. No timer. An answer without `pending` (the other documented session shape) shows no rows; the app never falls back to a local queue.
4. **A queued prompt is not a transcript row.** While an admission is `queued`, its prompt is listed above the composer and not in the transcript. When the admission reads `started` (or the turn's `message.start` arrives), the prompt becomes the pending turn with a thinking placeholder, as a send does today. A stored transcript row that matches a pending admission is not drawn twice: the match is the admission's `input_id`, never the text.
5. **The server decides which controls a row has; the receipt decides Remove.** `controls` is the only source for Edit… (`replace`) and Steer now (`steer`). Remove needs `prompt.cancel`, which the contract scopes to "a queued admission … a started one is interrupted", and `CanonicalPendingAdmission` carries no submitter, so Remove is offered only while this launch holds the admission's receipt from its own submit; after a restart, rows keep their `controls` and lose Remove. A Remove tap reads `prompt.receipt` first: still `queued` → `prompt.cancel` at once; already `started` → the app asks, names the running turn as cut off, and sends only on a confirmation. `prompt.cancel` documents no refusal, so the app never expects `admission_started` from it. "Send now" is replaced by **Steer now** (`prompt.steer_queued`), because the action no longer starts a new turn.
6. **No pause, on the app's side only.** A stopped or failed turn does not make the app hold, pause or cancel the chat's queued admissions, and the app keeps no pause state. This is stated as the app's rule, not as a claim about the gateway: only `prompt.resolve_unknown` documents the FIFO resuming behind a lost turn, and nothing in the contract says what happens to queued admissions after a stopped or failed turn. The premise is in "Not verified" and is the first thing task 2.1 checks; if the gateway holds the FIFO after a failure, the rule still holds for the app, and the rows simply stay until the gateway moves them. The user's escape hatch is Remove, before the admission starts.
7. **Unknown is shown and acknowledged, nothing else.** An admission whose status is `unknown` is a turn lost across an owner restart. The row says so, says it was not sent again, and offers Acknowledge (`prompt.resolve_unknown` with the admission's `execution_generation`). It offers no Remove: `prompt.cancel` is documented for queued and started admissions only, and the contract does not say what it does to an unknown one. Acknowledging lets the FIFO behind it resume; the text is never resubmitted.
8. **Multi-client is the same queue, with the server's controls.** Every pending admission of the chat is shown, whoever submitted it, because the FIFO is the chat's. Edit… and Steer now appear exactly where `controls` lists them, which is the gateway's own answer to "may this caller control it". Remove is the one control the contract does not expose that way (see decision 5), so it is the one the app can lose.
9. **Existing local records are dropped, and the old directory is wiped once.** The code that read them is deleted, so there is no migration path, no drain, no review step and no notice. A drain would submit prompts the user queued under a different contract, possibly days earlier, and would need the attachment-read and protected-dispatch code the change deletes. What the old store leaves behind is data at rest: until it is wiped, an earlier version's encrypted prompt text and attachment copies stay in app-private storage with their key. So the first launch after the upgrade deletes the old queue directory and its key once, silently; nothing is read first, and a store that reappears later is never opened either.
10. **What stays local.** The composer draft, its attachments, the model pick and the working directory. A draft is not a queue: it is never submitted without an accepted admission, and it is still not durable across a launch.
11. **Voice turns.** A voice turn is never queued. It is refused while the chat has pending admissions, read from the server (replacing `VoiceTurnRefusal.queuePaused`/`busy` on a local queue). Its other refusals are unchanged.
12. **Consumers of "queued prompts".** A workspace move, a full restore, a branch and the composer hint read the chat's pending admissions instead of the local queue; their rules stay the same, only the source changes.

## Open questions

1. **Submitter identity.** `CanonicalPendingAdmission` has no field naming who submitted an admission, so after a restart the app cannot offer Remove on its own rows. Should the contract carry one (then Remove survives a restart and `prompt.cancel` can be scoped like the other controls), or does Remove stay a this-launch control?
2. **Stop and the admissions behind it.** The app currently does not cancel them. Should Stop also `prompt.cancel` each admission this launch queued behind the turn? That would preserve today's "stop means halt" intent, at the cost of destroying prompts the user may still want, which are gone from the FIFO.
3. **Which documented shape a session read answers with.** See "Two documented shapes, no selector" and task 2.1. If no single answer can carry both `pending` and `inflight`, this design needs a second read or a different surface, and the requirement is amended before the layer lands.
4. **The label.** Is "Steer now" the wording for `prompt.steer_queued` (it folds the text into the running turn rather than starting one)?

## Platforms

iOS, Android, macOS, Windows, Linux: Dart only. watchOS: none (the watch has no queue). No native entitlement, manifest or Xcode project change.

## Invariants touched

- **Privacy.** Prompt text leaves the app for the server as an admission; the app writes none of it locally, and the old store's data at rest is wiped once. No new field reaches a breadcrumb, log, span or the surface snapshot, and App Lock still hides the rows.
- **Auth.** The new calls go over the existing managed socket; a refusal is not a sign-out, and a 401 follows the existing refresh path.
- **API layering.** All admission calls are JSON-RPC over `/api/ws` through the existing gateway transport, not REST and not a hand-written client.
- **Telemetry.** Opt-in and guarded, as today; every new signal is fixed names, codes and counts.
- **One source of truth.** Nothing in the change recreates a local queue under another name.

## Observability

- Span `chat.queue.control` in `hermes_gateway_transport_requests.dart` around each admission call: `op`, `outcome`, refusal `code`, `hermes.*` attributes. No admission id, session id, profile or text.
- `AppEventLogger` `chat.queue.admission` in the sending path: `outcome`, refusal `code`. No text.
- Breadcrumbs `chat.queue.steer`, `.remove`, `.edit`, `.resolve_unknown` in the controller: no ids.
- None holds user content; the privacy test in the apply layer plants a marker in the text, the admission id and the profile and searches every signal.

## Not verified

No gateway was run for this proposal: everything below is read from the pinned contract, not recorded from a live server, and each is a task 2.1 acceptance check before the layer that relies on it lands.

- **Which shape a session read answers with**, and whether one answer can carry both `pending` and the legacy `inflight` the reply restore reads. `CanonicalSnapshot` is `additionalProperties: false` and has no `inflight`; no selector is documented.
- **What the gateway does with the FIFO after a stopped or a failed turn.** Only `prompt.resolve_unknown` documents the FIFO resuming (after a lost turn); `session.interrupt`, `prompt.cancel` and `message.complete` say nothing about queued admissions.
- **Refusal codes outside `replace_queued` and `steer_queued`.** `queue_full` is documented only in `prompt.replace_queued`; `prompt.submit` names no code, so a full queue at submit time may fail some other way.
- **Whether `prompt.submit` dedupes a repeated `submission_id`.** Nothing in the contract says; the design does not rely on it and never resubmits.
- **The `outcome` vocabulary** of `AdmissionStatus`: `steered` and `interrupted` are named in `prompt.steer_queued`, `cancelled` appears in its description of a completion frame; the rest is unknown and read as "ended".
- **`prompt.cancel` on an `unknown` admission**: undocumented, which is why the row offers no Remove.
