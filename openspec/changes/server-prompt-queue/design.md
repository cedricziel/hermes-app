# Design

## Server surface

Read from `openrpc/hermes-gateway.openrpc.json` at `openrpc/HERMES_REF` = `a428f5344f777ccafe389c79d5b09384abef1437`. The app already speaks the legacy views of `session.create`, `session.resume` and `prompt.submit`; the admission methods exist only in the canonical set (`x-canonical-methods`), which documents the same method names with the canonical parameter and result shapes.

- **Submit.** `prompt.submit` (`CanonicalSubmitParams`): `session_id`, `text`, `submission_id`, `input_id`, `queued`, `attachments`, `profile`, `surface`, `model_override`, … The result is `CanonicalSubmitResult`: an `AdmissionStatus` or `{voice_stopped: true}`. `AdmissionStatus` = `admission_id`, `ref` (`profile_id`, `session_id`), `sequence`, `status` (`queued`, `started`, `unknown`, `terminal`), `outcome` (nullable string), `authority_epoch`, `execution_generation`. The legacy `PromptSubmitResult` carries `status`, `user_row_id`, `admission_id`, `survivor_*` and `turn_isolation`.
- **Control.** `prompt.receipt` (`session_id`, `admission_id`, optional `include_result`) answers `PromptReceiptResult` (an `AdmissionStatus` plus `result` and `usage`). `prompt.cancel` (`session_id`, `admission_id`) answers `AdmissionStatus` and retires a queued admission; a started one is interrupted in the same call. `prompt.replace_queued` (`session_id`, `admission_id`, `submission_id`, `text`, optional `attachments`) cancels the queued admission and admits the edited prompt as a new admission at the FIFO tail; refusals `admission_started`, `admission_conflict`, `queue_full`, `unsupported_control`, `not_found`. `prompt.steer_queued` (`session_id`, `admission_id`) hands a still-queued admission's text to the running turn: the admission reads `started` with that turn (pending snapshots mark it `steering`), settles `steered` when the turn completes with its text, else `interrupted`; a text the turn never consumed goes back to its queue place. Refusals `admission_started`, `session_idle`, `steer_unavailable`, `unsupported_control`, `not_found`. `prompt.resolve_unknown` (`session_id`, `admission_id`, `execution_generation`) acknowledges a turn lost across an owner restart; the FIFO behind it resumes and the lost input is never requeued.
- **Read.** The canonical session snapshot, returned by `session.create` and `session.resume`, has `pending`: a list of `CanonicalPendingAdmission` with `admission_id`, `ref`, `sequence`, `status`, `outcome`, `authority_epoch`, `execution_generation`, `input_id`, `text`, `controls` (`steer`, `replace`) and `steering`. It also has `messages`, `display_messages`, `running`, `authority_epoch`, `replay_epoch`, `last_sequence`, `subscription_id`, `revision`, `execution_generation`, `prompts` and `info`. The legacy `SessionResumeResult` / `SessionActivateResult` carry `queued` as one `QueuedPrompt` with a `user` text and no id, which cannot address a control call.
- **Refusals.** The contract names the codes; the app reads `code` and never the message, as it already does for `4064` (unknown profile) and `4000` (unknown parameter).
- **No push for admissions.** `x-notifications` has no admission event. A change made by another client is seen at the next snapshot read (opening a chat, resume, reconnect, app to front), not by polling.

## What the app has

- `chat_controller_queues.dart` (829 lines): restore from the protected store, `_hiddenQueueOrder`, `_restoredQueues`, `_suspendedQueues`, `_drainQueue`, `_awaitSettle` with a 2 s timer, `_dispatchProtected`, `_enqueueProtected`, `_acceptedQueue`, `_removeProtectedQueue`, `_queueIdentityChanged`, `_prepareQueueDeletion`, and the `_ProtectedQueuedSend` claim.
- `chat_controller_requests.dart`: `_Hold` (`none`, `asked`, `askedEnded`, `stopping`, `paused`), `_turnEnded` / `_finishTurnHold`, `_queueTurnReady`, the stop path's hold transitions.
- `lib/src/chat/queue_storage/`: `durable_queue_store.dart`, `queue_record.dart` (`QueueRecordState`, `QueueScope`, attachments), `queue_persistence.dart`, `queue_broker.dart`, `queue_keys.dart`, `queue_directory.dart`.
- `chat_transport.dart`: `send(..., queued: false)`, documented as "asks Hermes to queue this message behind a turn still running in the thread". `hermes_gateway_transport_sending.dart` sends `queued: true` and reads the legacy `status`.
- The screen: `queuesVisible` (false under App Lock), `queuedIn(thread)`, `queuePaused(thread)`, `queueBusy`, `removeQueued`, `sendQueued`, `queueErrorIn`, `queueNeedsReview`, plus `widgets/` queue rows and `widgetbook/queue_recovery_use_cases.dart`.
- Voice turns refuse while a queue holds prompts (`VoiceTurnRefusal.queuePaused`, `busy`); workspace moves and a full restore are refused while queued prompts exist.
- Tests that name the store: `test/chat/queue_storage/*` (6 files), `test/chat/durable_queue_recovery_test.dart`, `test/chat/voice_turn_controller_test.dart`, `test/reaction_queue_test.dart`, `test/l10n/arb_layout_test.dart` (an area prefix for `chat/queue_storage`), `test/widgetbook_test.dart` (through the catalog use cases).

## Alternatives

1. **Keep the local queue** (do nothing). Rejected: it is the defect. Two orderings, two owners, a pause the server cannot represent, and a queue no other client can see.
2. **Hybrid** — server FIFO for ordering, local store as a durable outbox for the submission step. Rejected: it keeps the store, the claim, the restore path and the App Lock/sign-out rules alive for a window of milliseconds per send, and the owner's rule is no backwards-compatible layer. A lost answer is handled by `input_id` and the snapshot instead, with no local state.
3. **Server queue with a local fallback** for a gateway that lacks admissions. Rejected: it is the same hybrid with a feature flag, it doubles the display rules, and the pinned contract carries the methods.
4. **Server queue only** — chosen.

## Decisions

1. **The admission FIFO is the only queue.** The app holds no queue, no ordering, no pause and no restore. A queue that disagrees with the server is impossible because there is only one.
2. **Submit is canonical.** `prompt.submit` is sent with `submission_id` (one UUID per attempt, kept only for a resend of the same prompt after a lost answer) and `input_id` (one UUID per prompt, stable across attempts), plus `queued: true` when the chat's reply is pending. The app reads the returned `AdmissionStatus`. A gateway whose answer has no `admission_id` is an unsupported server for the queue: the app shows no queue rows and keeps the transcript behaviour it has today, and it never falls back to a local queue.
3. **The queue is read from the snapshot, not polled.** The `pending` list of the session snapshot is read when a chat is opened or resumed, on reconnect, when the app comes to the front, and after each admission call. No timer, no polling loop. Another client's admission therefore shows up at the next read, not instantly; that is the accepted cost of not polling.
4. **A queued prompt is not a transcript row.** While an admission is `queued`, its prompt is listed above the composer and not in the transcript. When the admission reads `started` (or the turn's `message.start` arrives), the prompt becomes the pending turn with a thinking placeholder, as a send does today. This keeps the current user-visible rule ("listed above the composer, not in the transcript yet") without a local record. A stored transcript row that matches a pending admission is not drawn twice: the match is the admission's `input_id` against the send's receipt, never the text.
5. **Controls map to the admission methods.** Remove is `prompt.cancel`; Edit… is `prompt.replace_queued` with a fresh `submission_id` (the edited prompt is a new admission at the tail, which the contract states); "Send now" is replaced by **Steer now** → `prompt.steer_queued`, offered only while a turn runs, because the action no longer starts a new turn and the old label would promise one. A row this client did not submit offers no controls: the contract scopes control to admissions the caller submitted or controls, and a refusal is `not_found`.
6. **No pause.** A failed or a stopped turn does not hold, pause or cancel the chat's queued admissions; the gateway starts the next one. Reasons: the client cannot hold the server's FIFO without cancelling admissions the user asked for; the contract states the FIFO resumes behind an interrupted turn; and the pause was the second source of truth that produced the stuck failure note. The user's escape hatch is Remove on each row, before it starts. The spec rule is changed accordingly, not implemented as a client gate.
7. **Unknown is shown, not repaired.** An admission whose status is `unknown` is a turn lost across an owner restart. The row says so, says it was not sent again, and offers Acknowledge (`prompt.resolve_unknown` with the admission's `execution_generation`) and Remove. Acknowledging lets the FIFO behind it resume. The app never resubmits the text; the row keeps it visible until the user acts.
8. **Multi-client is the same queue.** Every pending admission of the chat is shown, whoever submitted it, because the FIFO is the chat's. Controls appear only on rows this client submitted; the server refuses the rest.
9. **Existing local records are dropped, with nothing said.** The code that read them is deleted, so there is no migration path, no drain, no review step and no notice. Reasons: a drain would submit prompts the user queued under a different contract, possibly days earlier, with no review step, and would need the attachment-read and protected-dispatch code the change deletes; a notice would keep a migration concept alive in the UI for a store nobody can act on any more. The one obligation left is that a store left on disk by an earlier version cannot break startup: nothing opens it, and a test starts the app with a populated store directory to prove it.
10. **What stays local.** The composer draft, its attachments, the model pick and the working directory. A draft is not a queue: it is never submitted without an accepted admission, and it is still not durable across a launch.
11. **Voice turns.** A voice turn is never queued. It is refused while the chat has pending admissions, read from the server (replacing `VoiceTurnRefusal.queuePaused`/`busy` on a local queue). Its other refusals are unchanged.
12. **Consumers of "queued prompts".** A workspace move, a full restore, a branch and the composer hint read the chat's pending admissions instead of the local queue; their rules stay the same, only the source changes.

## Platforms

iOS, Android, macOS, Windows, Linux: Dart only. watchOS: none (the watch has no queue). No native entitlement, manifest or Xcode project change.

## Invariants touched

- **Privacy.** Prompt text leaves the app for the server as an admission; the app writes none of it locally. No new field reaches a breadcrumb, log, span or the surface snapshot, and App Lock still hides the rows.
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

No gateway was run for this proposal: the canonical shapes are read from the pinned contract, not recorded from a live server. In particular, the exact `outcome` vocabulary of `AdmissionStatus`, whether the canonical snapshot also carries the legacy `inflight` fields the reply path restores from, and whether `prompt.submit` dedupes a repeated `submission_id` are unchecked. The apply layer proves each against a throwaway Hermes (`scripts/dev-backend.sh`, `HERMES_DEV_URL`) before relying on it, and the design falls back to the `input_id` match where dedupe is not guaranteed.
