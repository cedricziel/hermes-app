# Proposal

## Why

The app keeps its own prompt queue: a durable local FIFO (`lib/src/chat/queue_storage/`), one entry dispatched per settled turn (`queued: true` on `prompt.submit`), paused by a client-side hold (`_Hold` in `chat_controller_requests.dart`). That queue is a second source of truth beside the gateway's own admission FIFO, and the two disagree: a failed reply still drained the queue and left the failure note behind, the queue is invisible to another client of the same chat, its ordering duplicates the gateway's, and its behaviour differs from what the gateway does with the same prompt.

The gateway already queues. In the pinned contract (`openrpc/HERMES_REF`, `a428f534`):

- The `prompt.submit` method entry is summarised as "Send a user turn to a live session; busy sessions queue / steer / redirect instead of refusing." (the canonical entry for the same name has no summary).
- The canonical method set (`x-canonical-methods`) holds the admission FIFO: `prompt.receipt` ("Current receipt of one admission the caller submitted (or controls)"), `prompt.cancel` ("Retire a queued admission; a started one is interrupted in the same call"), `prompt.replace_queued`, `prompt.steer_queued`, `prompt.resolve_unknown` ("Acknowledge a turn lost across an owner restart; the FIFO behind it resumes. Never requeues the lost input").
- `CanonicalSubmitParams` carries `submission_id`, `input_id` and `queued`; `AdmissionStatus` reports `admission_id`, `sequence`, `status` (`queued`, `started`, `unknown`, `terminal`), `outcome`, `authority_epoch` and `execution_generation`.
- The canonical session snapshot (`session.create` / `session.resume`) carries `pending`, a list of `CanonicalPendingAdmission` with `admission_id`, `sequence`, `status`, `text`, `controls` and `steering`. The same method names also document a legacy shape: `session.create` → `SessionCreateResult` (session id, stored id, messages, info), `session.resume` → `SessionResumeResult` and `session.activate` (no canonical entry) with `inflight` and `queued` as one `QueuedPrompt` that has a user text and no id. Neither method list names a selector between the two: `runtime.describe` is where one would live, and that is the first thing the implementation verifies.
- Refusal codes are named only for `prompt.replace_queued` (`admission_started`, `admission_conflict`, `queue_full`, `unsupported_control`, `not_found`) and `prompt.steer_queued` (`admission_started`, `session_idle`, `steer_unavailable`, `unsupported_control`, `not_found`). `prompt.submit`, `prompt.cancel`, `prompt.receipt` and `prompt.resolve_unknown` name none.

## What Changes

The local queue is **replaced**, not wrapped:

- `lib/src/chat/queue_storage/` is deleted: the durable store, the records, the persistence, the broker, the key store and the directory. So is the local FIFO and dispatch loop in `chat_controller_queues.dart`, the `_Hold` pause machinery that exists only to gate it, and every `queued:`-driven local send in `ChatTransport.send`. No feature flag, no fallback path, no dual write, no compatibility branch for a gateway without admissions.
- Every send is an admission: `prompt.submit` with the canonical parameters, `submission_id` per attempt and `input_id` per prompt, reading the returned `AdmissionStatus`; the parameter-shape refusal is a version mismatch that names what the server lacks (prompt admissions), and any other refusal leaves the prompt as a failed reply, as a failed send does today.
- The queue shown above the composer is the chat's `pending` admissions from the session snapshot, in `sequence` order. A queued admission's prompt moves into the transcript when the session read after a `message.start` reports it as the only `started` row and it is not steering; a steering row stays one row above the composer, and two `started` rows (a read answered after the next turn began) keep both above it while the transcript comes from history.
- The row controls are the admission methods: Edit… → `prompt.replace_queued` and Steer now → `prompt.steer_queued` where the server's `controls` lists them; Remove → `prompt.cancel`, offered only while this launch holds the admission's receipt (the submit's, or the `prompt.replace_queued` that made an edited row), never on an `unknown` row, and only after reading `prompt.receipt`, because a started admission is interrupted in the same call.
- A failed or stopped turn no longer holds anything: the app keeps no pause state and cancels nothing. What the gateway does with the FIFO after such a turn is not documented and is the second thing the implementation verifies.
- An admission that reads `unknown` is shown as such and acknowledged with `prompt.resolve_unknown`; its prompt is never resubmitted.
- A voice turn is never queued: it stays refused while a reply runs, while an admission is steering and while the chat has pending admissions, and nothing else about voice changes.
- Existing local records are **dropped**: the code that read them is deleted, nothing is drained, migrated, shown or announced, and a store left on disk by an earlier version is never read. Its key is wiped first and its directory after it, on every launch while either is still there, silently and retried after a failed attempt, so an earlier version's encrypted text and attachment copies do not stay at rest.
- What stays local: the composer draft, its attachments, the model pick and the working directory. None of them is a queue.

## Non-goals

- No backend change. The gateway already has the admission FIFO; no route, RPC field or server-side pause flag is added.
- No offline queueing: a prompt is only ever queued by an accepted admission, so nothing is queued without a gateway.
- No migration at all: existing local records are discarded with the code that read them, not drained, not shown, not announced.
- No durable composer drafts: a draft still lives in the screen, as today.
- No change to reply streaming, reconnect and replay, branching, checkpoints, workspace moves or the model pill, beyond reading a chat's pending admissions where they used to read the local queue.
- No change to the app's other behaviour.

## Security and privacy impact

Queued prompt text now lives on the server. That is not a new class of data leaving the device: a sent prompt is already stored by Hermes, and a queued admission is a sent prompt the gateway has not started. What changes is the promise: a prompt the user queued used to be held only in the app's encrypted local store, and is now stored by Hermes, visible to every client of the same profile, and part of the session's stored history, export and backups. The app stops writing prompt text to local storage at all: the encrypted store and its key are no longer read, and a copy left on disk by an earlier version is never opened. What that copy holds stays at rest until a launch deletes the old queue key and then its directory, silently and without reading either; whatever a launch cannot delete is retried on the next launch.

Unchanged: no token, address, profile or prompt text reaches a breadcrumb, log, span or the surface snapshot; App Lock still hides the queue rows while the app is locked; nothing is queued while offline.

## Observability

- Span `chat.queue.control`: one per admission control call, with `op` (`receipt`, `cancel`, `replace`, `steer`, `resolve_unknown`) and `outcome` — `ok`, `lost`, or a fixed name for a documented refusal code, `other` for anything else; `hermes.*` attributes from the connection. The raw code is never recorded, because it is an open set. A control call crosses the socket and can be slow or refused, which is what a span is for.
- `AppEventLogger` `chat.queue.admission`: the admission's status (`queued`, `started`, `unknown`, `terminal`) and, for a terminal one, its outcome (`steered` in its own field, or `cancelled`), nothing else. Worth counting: a queue that fills or is refused is a server-side condition the user cannot see otherwise.
- `AppEventLogger` `chat.queue.wipe`: once per successful deletion of the old store, with a count of deleted records. It explains a queue that vanished with the upgrade.
- Breadcrumbs `chat.queue.steer`, `chat.queue.remove`, `chat.queue.edit`, `chat.queue.resolve_unknown`: user steps that explain a later crash.
- None carries prompt text, a title, a profile, an address, an admission id or a session id.

## Design pass

The queue area changes shape (server-driven controls, the receipt-first Remove, the unknown state) and needs a recorded design pass in `docs/design-briefs/chat-server-queue.md` with a canvas before the UI layer, per the `design-pass` skill. That is a task of this change, not an assumption of this proposal.

## Delivery

One change, five stacked PRs on the proposal branch, each reviewable on its own and each under about 500 changed lines:

1. This proposal (docs only).
2. Controller and transport: admission submit, receipt, snapshot `pending`, controls, no local queue.
3. UI: the queue rows, controls and unknown state (catalog first).
4. Deletion: `queue_storage/`, its tests and its Widgetbook use cases, and the now-dead hold/settle code.
5. Spec sync and archive, only when the owner says so.
