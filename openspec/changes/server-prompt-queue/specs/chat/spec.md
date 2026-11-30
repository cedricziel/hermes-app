# Spec Delta

## Purpose

Makes the gateway's admission FIFO the only prompt queue of a chat: a send becomes an admission, the queue above the composer is the session's pending admissions, and the app keeps no local queue, no dispatch loop and no pause.

## ADDED Requirements

### Requirement: Server-held prompt queue

The chat's queue SHALL be the session's pending admissions as the gateway reports them: the `pending` rows whose status is `queued`, ordered by `sequence`, read from the session snapshot the app receives for that session. A row that is steering, and an `unknown` one as "Unknown admission after an owner restart" says, are shown above the composer too. The app SHALL NOT keep, restore or dispatch a prompt queue of its own.

#### Scenario: Queue in FIFO order

- **WHEN** a chat has three pending admissions with sequences 1, 2 and 3
- **THEN** the composer lists them above its card in that order

#### Scenario: A prompt from another client

- **WHEN** another client admits a prompt on the open chat
- **THEN** the next snapshot read lists it among the chat's pending admissions, in its sequence position

#### Scenario: Nothing queued

- **WHEN** the session snapshot has an empty `pending` list
- **THEN** the composer lists no queue and the chat is otherwise unchanged

#### Scenario: Another chat's queue

- **WHEN** the user opens a chat with no pending admissions after one that has some
- **THEN** the new chat shows no queue and the first chat's admissions stay on the server

### Requirement: Sending is an admission

Every send SHALL submit one admission over `prompt.submit` with the canonical parameters: `submission_id` for the attempt, `input_id` for the prompt, and `queued` while the chat's reply is pending. A refused submit SHALL keep the draft and report the refusal through the message its code selects — for a code this method does not document, which is every code today, that is the version-mismatch message the person can act on. The app SHALL NOT submit the same prompt twice.

#### Scenario: Started at once

- **WHEN** the user sends into an idle chat and the receipt reads `started`
- **THEN** the prompt and its thinking placeholder are in the transcript at once

#### Scenario: Queued behind the running turn

- **WHEN** the user sends into a chat whose reply is pending and the receipt reads `queued`
- **THEN** the prompt is listed above the composer and not in the transcript

#### Scenario: Refused

- **WHEN** the gateway answers `prompt.submit` with a JSON-RPC error
- **THEN** nothing is submitted, the composer keeps the text and attachments, and the refusal is reported through the message its code selects

#### Scenario: Lost answer

- **WHEN** the connection drops after `prompt.submit` was written and the answer never arrives
- **THEN** a pending admission carrying that `input_id` is adopted, and the prompt is not submitted again
- **AND WHEN** no pending admission carries it, because the submit was never accepted or its admission already ended
- **THEN** the reply follows the app's existing lost or unconfirmed handling: it is settled with that note, nothing is resubmitted

#### Scenario: Gateway refuses the canonical parameters

- **WHEN** a gateway validates the legacy parameter set and answers `prompt.submit` with an error for `submission_id`
- **THEN** nothing is submitted, the draft is kept, and the app says this server does not offer prompt admissions

#### Scenario: Offline

- **WHEN** the user sends with no connection
- **THEN** no admission exists, the prompt stays a composer draft and the send is reported as failed

### Requirement: A queued prompt is not a transcript row

While an admission is queued, its prompt SHALL be listed above the composer and SHALL NOT be drawn as a transcript row. When the gateway starts it, it SHALL become the pending turn with a thinking placeholder, unless it is steering: a steering admission keeps one row above the composer and adds no placeholder. A stored row that carries the pending admission's `input_id` SHALL be drawn once; the match is never made on text, and whether a row carries that field is a premise to verify.

#### Scenario: Queued row

- **WHEN** the user sends "next" while the reply is streaming and the receipt reads `queued`
- **THEN** "next" is listed above the composer and is not in the transcript yet

#### Scenario: Moved into the transcript

- **WHEN** the gateway starts that admission
- **THEN** "next" leaves the queue list, appears in the transcript with a thinking placeholder, and its reply streams there

#### Scenario: Never twice

- **WHEN** a stored transcript page arrives that carries the `input_id` of a pending admission
- **THEN** only the queue row is drawn until the admission starts, and only one prompt row after it

### Requirement: Admission controls

An admission SHALL offer the controls the gateway lists for it in `controls`: Edit… for `replace` and Steer now for `steer`. Remove SHALL be offered only while this launch holds the admission's receipt — the submit's, or the `prompt.replace_queued` that made an edited row — and never on an `unknown` row. Edit… SHALL send `prompt.replace_queued` with a fresh `submission_id`, Steer now SHALL send `prompt.steer_queued`, and each control SHALL send one call and be disabled while it is in flight.

#### Scenario: Edit

- **WHEN** the user edits a queued admission the gateway lists `replace` for and confirms
- **THEN** one `prompt.replace_queued` is sent and the edited prompt appears as a new row at the end of the queue

#### Scenario: Steer now

- **WHEN** a turn is running, the gateway lists `steer`, and the user taps Steer now
- **THEN** one `prompt.steer_queued` is sent, the row shows that it is steering, it leaves the queued set and stays listed as a steering row, and it starts no new turn of its own

#### Scenario: A row without controls

- **WHEN** a pending admission's `controls` is null or empty
- **THEN** the row offers neither Edit… nor Steer now, and Remove follows its own rule

#### Scenario: After a restart

- **WHEN** the app is launched again and lists another launch's pending admissions
- **THEN** each row offers the controls its `controls` lists, and none offers Remove

#### Scenario: Refused because the queue is full

- **WHEN** Edit… is refused with `queue_full`
- **THEN** the original admission stays queued, the edited text is kept as a composer draft, and the refusal is reported

#### Scenario: Refused because the turn ended

- **WHEN** Steer now is refused with `session_idle`
- **THEN** the row is read again from the server and the refusal is reported without a second call

### Requirement: Removing a queued admission

Remove SHALL read `prompt.receipt` first. While the admission is still queued, the app SHALL send `prompt.cancel`. When the receipt says it has started, the app SHALL ask first, saying that cancelling cuts off the running turn, and send only on a confirmation. An admission that starts between the receipt and the call is interrupted by that same call, which the app accepts. A receipt that reads `terminal` or `unknown` SHALL send nothing and read the row again.

#### Scenario: Remove

- **WHEN** the receipt reads `queued` and the user removes the admission
- **THEN** one `prompt.cancel` is sent and the row leaves the queue

#### Scenario: Started in the window

- **WHEN** the admission starts between the receipt and the cancel
- **THEN** that call interrupts the turn it just started, the row leaves the queue, and the app does not ask afterwards

#### Scenario: Remove races the start

- **WHEN** the receipt reads `started` by the time the user removes it
- **THEN** the app asks first, names the running turn as cut off, and sends `prompt.cancel` only if the user confirms

#### Scenario: Back out

- **WHEN** the user declines that question
- **THEN** nothing is sent and the row stays as the receipt reports it

### Requirement: No pause after a stop or a failure

A stopped or failed turn SHALL NOT make the app hold, pause or cancel the chat's queued admissions, and the app SHALL keep no pause state of its own. The app SHALL remove no queued admission on its own: only an explicit Remove or the gateway's own settlement ends a row.

#### Scenario: After a failure

- **WHEN** a reply fails while the chat has queued admissions
- **THEN** the failure note stays with that reply and no queued row is held, paused or removed by the app

#### Scenario: After a stop

- **WHEN** the user stops a running turn while the chat has queued admissions
- **THEN** no queued row is held, paused or removed by the app

#### Scenario: The failure note belongs to its reply

- **WHEN** the turn after a failed reply has started
- **THEN** the failed reply keeps its own error and the new turn shows its own progress

### Requirement: Voice turns are never queued

A voice turn SHALL be refused while the chat's reply is running, while one of its admissions is steering, and while it has pending admissions. Its other refusals SHALL stay as they are, and no voice turn SHALL join the queue.

#### Scenario: A reply is running

- **WHEN** a call asks for a voice turn in a chat whose reply is running
- **THEN** it is refused as busy and nothing is submitted

#### Scenario: An admission is steering

- **WHEN** one of the chat's admissions is steering into the running turn
- **THEN** a voice turn is refused as busy and nothing is submitted

#### Scenario: Pending admissions

- **WHEN** the chat has pending admissions and no reply is running
- **THEN** a voice turn is refused as queued work and nothing is submitted

#### Scenario: Nothing waits

- **WHEN** the chat has no reply and no pending admission
- **THEN** the voice turn is sent as it is today

### Requirement: Unknown admission after an owner restart

An admission that reads `unknown` SHALL be shown as a turn Hermes lost across a restart, with a line saying it was not sent again, and SHALL offer Acknowledge only. Acknowledge SHALL send `prompt.resolve_unknown` with the admission's `execution_generation`, and nothing SHALL be resubmitted. When the row has no `execution_generation`, Acknowledge SHALL NOT be offered until a receipt answers with one.

#### Scenario: Shown

- **WHEN** a pending admission reads `unknown`
- **THEN** its row says Hermes restarted while it was running and that it was not sent again, and, with an `execution_generation`, it offers Acknowledge

#### Scenario: Acknowledged

- **WHEN** the user acknowledges it and the gateway answers a terminal status
- **THEN** the row leaves the queue and the prompt is not submitted again

#### Scenario: The queue behind it

- **WHEN** the acknowledgement lands
- **THEN** the FIFO behind the lost turn resumes and its rows are read again

### Requirement: Prompt queue RPC contract

The queue SHALL use the gateway's admission methods over `/api/ws` — `prompt.submit`, `prompt.receipt`, `prompt.cancel`, `prompt.replace_queued`, `prompt.steer_queued`, `prompt.resolve_unknown` — each carrying the chat's profile where the contract takes one, and the `pending` list of the session read that opens or resumes the chat. The contract baseline is the ref pinned in `openrpc/HERMES_REF`; no minimum release is established, so the mismatch message names what is missing, not a version.

#### Scenario: Snapshot read

- **WHEN** a chat is opened or resumed, reconnected or brought to the front
- **THEN** its queue is read from that session answer's `pending` list, and no timer polls for it

#### Scenario: Answer without `pending`

- **WHEN** the session answer has no `pending` list, as the gateway's other documented session shape has none
- **THEN** no queue row is shown, the reply path keeps what that answer carries, and no local queue is kept

#### Scenario: Refusal read by code

- **WHEN** a control is refused
- **THEN** only the JSON-RPC error `code` decides what the app does, the server's error message is not shown, and the app shows its own localized message for that code — a generic refusal for a code the control does not document, after reading the row again

### Requirement: A local prompt store is not read

A prompt store left by an earlier version SHALL NOT be read, restored or submitted: the app SHALL start normally with one on disk and SHALL show no queue row for it. Its key SHALL be deleted first and its directory after it, silently, on every launch while either is still there, and whatever a launch cannot delete SHALL be retried on the next launch. No drain, migration or notice SHALL exist for it.

#### Scenario: Stale store at startup

- **WHEN** the app starts with a prompt store written by an earlier version
- **THEN** it starts normally and draws no queue row from it

#### Scenario: Nothing submitted

- **WHEN** that store holds records
- **THEN** no prompt is submitted from them, in any order, and no attachment is re-read

#### Scenario: Wipe until it succeeds

- **WHEN** a launch cannot delete the store's key or its directory, as a locked device can
- **THEN** nothing is read or submitted, and the next launch tries again
- **AND WHEN** a launch deletes it
- **THEN** a later launch finds nothing to delete, with nothing submitted and no notice shown

## MODIFIED Requirements

### Requirement: Sending a message and queueing

When the user sends, the app SHALL submit the message as an admission and SHALL clear the composer; blank text with no attachments SHALL NOT be sent. A send into a chat whose reply is pending SHALL be submitted with `queued` set and SHALL be listed above the composer, not in the transcript, until the gateway starts it. Other chats SHALL NOT be affected.

#### Scenario: Send shows prompt and placeholder

- **WHEN** the user sends "hello" into an idle chat and the admission starts
- **THEN** the transcript shows "hello" and a thinking placeholder, and the composer is emptied

#### Scenario: Enter sends

- **WHEN** the user presses Enter in the composer
- **THEN** the message is sent
- **AND WHEN** the user presses Shift+Enter
- **THEN** a line break is added and nothing is sent

#### Scenario: Whitespace-only message

- **WHEN** the composer holds only whitespace and there are no attachments
- **THEN** nothing is sent

#### Scenario: Send button state

- **WHEN** the composer is empty and there are no attachments
- **THEN** the send button is disabled
- **AND WHEN** there are attachments, even with no text
- **THEN** it is enabled

#### Scenario: Overlapping sends

- **WHEN** the user sends in several chats while an earlier reply in another chat is still streaming
- **THEN** every reply streams into its own place beside its own prompt

#### Scenario: Queued while the reply streams

- **WHEN** the user sends again in a chat whose reply is still streaming
- **THEN** the message is submitted with `queued` set, listed above the composer and not in the transcript, and the composer is emptied

#### Scenario: Queued while a request is pending

- **WHEN** the reply waits on an approval or clarify request that is not answered yet
- **AND WHEN** the user sends again in that chat
- **THEN** the message is submitted with `queued` set and listed above the composer

#### Scenario: Allowed after completion

- **WHEN** the reply in a chat has completed
- **AND WHEN** the user sends again in that chat
- **THEN** the message is sent

#### Scenario: Allowed after a broken stream

- **WHEN** the reply stream of a chat broke and the reply is marked failed
- **AND WHEN** the user sends again in that chat with nothing queued
- **THEN** the message is sent

#### Scenario: Other thread unaffected

- **WHEN** a chat has a pending reply
- **AND WHEN** the user switches to another chat and sends
- **THEN** the message is sent under that other chat

### Requirement: Submit outcome

The app SHALL read the answer to `prompt.submit`. On `queued`, from a legacy status or a receipt, the prompt waits above the composer; on `started` its reply waits for the turn's events; on a legacy status of `steered` or `redirected`, or a terminal receipt whose outcome is `steered`, the text was folded into the running turn, so no placeholder stays. An answer with neither an admission nor a legacy status the app knows SHALL be reported as a version mismatch and SHALL NOT be resubmitted.

#### Scenario: Folded into the running turn

- **WHEN** the answer is a legacy status of `steered` or `redirected`, or a terminal receipt with outcome `steered`
- **THEN** no thinking placeholder stays behind for that message, nothing is marked failed, and the running turn's reply goes on streaming

#### Scenario: Queued by the server

- **WHEN** the answer is a legacy status of `queued` or a receipt that reads `queued`
- **THEN** the prompt is listed above the composer until the gateway starts that turn

#### Scenario: The reply arrives before the submit answer

- **WHEN** `message.start` and deltas arrive before `prompt.submit` is answered
- **THEN** they stream into the reply as usual

### Requirement: Chat reconciliation after recovery

After verified same-account activity resumes, the app SHALL reload server-owned chat state and preserve the selected profile and chat when they remain valid. It SHALL NOT resend a submitted or queued prompt and SHALL read a chat's queue from the server again instead of restoring one locally.

#### Scenario: Recover the selected conversation

- **WHEN** activity resumes and the previously selected profile and chat still exist
- **THEN** the refreshed transcript is selected on that profile without another prompt submission

#### Scenario: Recover queues outside the first page

- **WHEN** activity resumes with pending admissions in chats outside the first session page
- **THEN** nothing is read for them until one of those chats is opened, and no prompt is submitted
- **AND** their admissions stay on the server

#### Scenario: The previous profile is no longer available

- **WHEN** recovery switches away from a profile that no longer exists
- **THEN** no queue is restored anywhere
- **AND** a session with the same id on the replacement profile shows only its own pending admissions

#### Scenario: A local reply lost its stream before a server binding

- **WHEN** activity resumes with an unbound local chat whose old reply stream was suspended
- **THEN** the chat keeps its settled messages and has no queue
- **AND** an explicit send creates a new session

#### Scenario: A fresh local send begins during reconciliation

- **WHEN** an authorized explicit send begins after resume while reconciliation is still pending
- **THEN** reconciliation preserves that fresh send and its pending reply

#### Scenario: A local queue or conversation is created during reconciliation

- **WHEN** the user creates a conversation or sends while resumed reconciliation waits
- **THEN** publication preserves the latest conversation, selection and pending reply
- **AND** no prompt is submitted automatically

## REMOVED Requirements

### Requirement: Queued messages

**Reason**: The local FIFO is deleted. Its behaviour is replaced by "Server-held prompt queue", "A queued prompt is not a transcript row", "Admission controls", "Removing a queued admission" and "No pause after a stop or a failure".

**Migration**: None. A store left on disk by an earlier version is never read or submitted (see "A local prompt store is not read").

### Requirement: Durable queued submission ownership

**Reason**: There is no local record to own. Ownership transfers on the admission receipt, and a lost answer is matched by `input_id` (see "Sending is an admission").

**Migration**: None. Records left in any state are ignored.

### Requirement: Queue recovery backend contract

**Reason**: Replaced by "Prompt queue RPC contract", which names the admission methods the app now requires instead of promising that no new RPC is needed.

**Migration**: None. A gateway without the admission methods shows no queue and never gets a local one.
