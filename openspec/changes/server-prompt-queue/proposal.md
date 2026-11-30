# Proposal

## Why

The app keeps its own prompt queue: a durable local FIFO (`lib/src/chat/queue_storage/`), one entry dispatched per settled turn (`queued: true` on `prompt.submit`), paused by a client-side hold (`_Hold` in `chat_controller_requests.dart`). That queue is a second source of truth beside the gateway's own admission FIFO, and the two disagree: a failed reply still drained the queue and left the failure note behind, the queue is invisible to another client of the same chat, its ordering duplicates the gateway's, and its behaviour differs from what the gateway does with the same prompt.

The gateway already queues. In the pinned contract (`openrpc/HERMES_REF`, `a428f534`):

- `prompt.submit` is documented as "Send a user turn to a live session; busy sessions queue / steer / redirect instead of refusing."
- The canonical method set (`x-canonical-methods`) holds the admission FIFO: `prompt.receipt` ("Current receipt of one admission the caller submitted (or controls)"), `prompt.cancel` ("Retire a queued admission; a started one is interrupted in the same call"), `prompt.replace_queued`, `prompt.steer_queued`, `prompt.resolve_unknown` ("Acknowledge a turn lost across an owner restart; the FIFO behind it resumes. Never requeues the lost input").
- `CanonicalSubmitParams` carries `submission_id`, `input_id` and `queued`; `AdmissionStatus` reports `admission_id`, `sequence`, `status` (`queued`, `started`, `unknown`, `terminal`), `outcome`, `authority_epoch` and `execution_generation`.
- The canonical session snapshot (`session.create` / `session.resume`) carries `pending`, a list of `CanonicalPendingAdmission` with `admission_id`, `sequence`, `status`, `text`, `controls` and `steering`; `session.resume` and `session.activate` also carry a `queued` `QueuedPrompt`.
- The refusals are named in the contract: `queue_full`, `admission_started`, `admission_conflict`, `steer_unavailable`, `session_idle`, `unsupported_control`, `not_found`.

## What Changes

The local queue is **replaced**, not wrapped:

- `lib/src/chat/queue_storage/` is deleted: the durable store, the records, the persistence, the broker, the key store and the directory. So is the local FIFO and dispatch loop in `chat_controller_queues.dart`, the `_Hold` pause machinery that exists only to gate it, and every `queued:`-driven local send in `ChatTransport.send`. No feature flag, no fallback path, no dual write, no compatibility branch for a gateway without admissions.
- Every send is an admission: `prompt.submit` with a `submission_id` per attempt and an `input_id` per prompt, reading the returned `AdmissionStatus`.
- The queue shown above the composer is the chat's `pending` admissions from the session snapshot, in `sequence` order. A queued admission's prompt moves into the transcript when the gateway starts it.
- The row controls are the admission methods: Remove → `prompt.cancel`, Edit… → `prompt.replace_queued`, Steer now → `prompt.steer_queued` (only while a turn runs).
- A failed or stopped turn no longer holds anything: the spec rule changes, and the gateway starts the next admission. The app keeps no pause state.
- An admission that reads `unknown` is shown as such and acknowledged with `prompt.resolve_unknown`; its prompt is never resubmitted.
- Existing local records are **dropped**: the code that read them is deleted, nothing is drained, migrated, shown or announced, and a store left on disk by an earlier version is never read.
- What stays local: the composer draft, its attachments, the model pick and the working directory. None of them is a queue.

## Non-goals

- No backend change. The gateway already has the admission FIFO; no route, RPC field or server-side pause flag is added.
- No offline queueing: a prompt is only ever queued by an accepted admission, so nothing is queued without a gateway.
- No migration at all: existing local records are discarded with the code that read them, not drained, not shown, not announced.
- No durable composer drafts: a draft still lives in the screen, as today.
- No change to reply streaming, reconnect and replay, branching, checkpoints, workspace moves or the model pill, beyond reading a chat's pending admissions where they used to read the local queue.
- No change to the app's other behaviour.

## Security and privacy impact

Queued prompt text now lives on the server. That is not a new class of data leaving the device: a sent prompt is already stored by Hermes, and a queued admission is a sent prompt the gateway has not started. What changes is the promise: a prompt the user queued used to be held only in the app's encrypted local store, and is now stored by Hermes, visible to every client of the same profile, and part of the session's stored history, export and backups. The app stops writing prompt text to local storage at all: the encrypted store and its key are no longer read, and a copy left on disk by an earlier version is never opened.

Unchanged: no token, address, profile or prompt text reaches a breadcrumb, log, span or the surface snapshot; App Lock still hides the queue rows while the app is locked; nothing is queued while offline.

## Observability

- Span `chat.queue.control`: one per admission control call, with `op` (`receipt`, `cancel`, `replace`, `steer`, `resolve_unknown`), `outcome` (`ok`, `refused`, `lost`) and the refusal code; `hermes.*` attributes from the connection. A control call crosses the socket and can be slow or refused, which is what a span is for.
- `AppEventLogger` `chat.queue.admission`: the outcome of each send's admission (`queued`, `started`, `steered`, `terminal`, `unknown`, `refused`) and, when refused, the code. Worth counting: a queue that fills or refuses is a server-side condition the user cannot see otherwise.
- Breadcrumbs `chat.queue.steer`, `chat.queue.remove`, `chat.queue.edit`, `chat.queue.resolve_unknown`: user steps that explain a later crash.
- None carries prompt text, a title, a profile, an address, an admission id or a session id.

## Design pass

The queue area changes shape (new controls, an unknown state, one notice) and needs a recorded design pass in `docs/design-briefs/chat-server-queue.md` with a canvas before the UI layer, per the `design-pass` skill. That is a task of this change, not an assumption of this proposal.

## Delivery

One change, five stacked PRs on the proposal branch, each reviewable on its own and each under about 500 changed lines:

1. This proposal (docs only).
2. Controller and transport: admission submit, receipt, snapshot `pending`, controls, no local queue.
3. UI: the queue rows, controls and unknown state (catalog first).
4. Deletion: `queue_storage/`, its tests and its Widgetbook use cases, and the now-dead hold/settle code.
5. Spec sync and archive, only when the owner says so.
