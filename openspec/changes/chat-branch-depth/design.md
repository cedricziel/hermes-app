# Design

## Context

See `proposal.md` for motivation. The current state that shapes the approach:

- `ChatController.editLastPrompt` already does the whole last-prompt path: it guards on activity, binding, queues, holds, a running action, a checkpoint restore, a folder move and a running reply; it calls the transport's `undoLastTurn`, which resumes the stored chat, sends one `session.undo` and returns `null` when the gateway has no such method; it drops the local turn, marks the next reply as regenerated, and hands the prompt text to `onPrefill`.
- The transport already owns `_undoLastTurn` (`session.undo` with `intent` and the older-gateway fallback). No new transport call is needed.
- A branch's lineage is known only from a session row's `_branched_from` (read by `HermesChatRepository._thread`); `parent_session_id` is also a compression continuation or a sub-agent. Rows carry no branch ordinal and no complete family.
- `session.branch_whole` and `session.branch` fork the live session at its current head; `session.branch_stored` copies the whole stored session. There is no branch-at-message method.
- UI work starts in the Widgetbook catalog, and every new public widget needs a use case in light and dark at phone and desktop widths.

## Goals / Non-Goals

**Goals:**

- Edit any prompt through the existing undo machinery, with one confirmation that names the dropped-turn count and no new transport call.
- Make the family a chat can prove visible without storing anything or inventing an ordinal.
- Keep the existing last-prompt edit path and wording byte-for-byte in behaviour.

**Non-Goals:**

- No branch-at-message, no server-side branch point, no change to how a branch is created.
- No local branch index, no sibling cache, no "Branch N of M".
- No retry with a chosen model (see Decisions).
- No restoration of files, attachments or commands.

## Decisions

### One controller plan, one confirmation, a repeated undo loop

`ChatController` gains a plain `PromptEditPlan? promptEditPlan(ChatThread, String messageId)` and `Future<void> editPrompt(ChatThread, String messageId, {PromptEditPlan? confirmed})`.

- The plan is null unless the message is a prompt with text that does not start with a slash, the chat is active and bound, not reclaimed, not replying, has no durable queue, no held turn, no checkpoint or move hold and no running turn action, and no turn of another client may run. It carries the prompt's text and `droppedTurns` (the number of prompts after it, by the same rule `_promptsAfter` already uses for branching: commands shown only in this visit and failed prompts do not count).
- The screen asks `showDestructiveConfirm` only when `droppedTurns > 0`; the dialog's message names the count and says files are not restored. Cancel is the default, as every destructive confirmation. The confirmed plan is passed in, so a chat that gained a turn meanwhile is refused before any undo instead of dropping an uncounted turn.
- `editPrompt` re-checks the plan, then loops: undo the turns after the target one at a time, then undo the target's own turn, so sending its text again replaces it instead of adding a second copy. `_undoLastTurn` removes the last prompt and everything after it locally only when the server says it removed something, so the loop naturally converges; before every undo it checks again that no turn of another client runs, and it checks that the target is the last prompt before its own turn. After each call it re-checks activity and the session-action generation. A null answer (the gateway has no `session.undo`) ends with the existing "This Hermes server can't edit prompts. Update Hermes to edit." wording; a 0 answer is a refusal, not a success; a thrown error ends through `_failTurnAction` as busy, rejected or unreachable. A count that did not shrink, or a target that is not last, stops the loop as rejected, so the app never undoes a turn it did not ask for.
- The prompt's text goes back only after the target's turn is gone. While that chat is still selected it goes to the composer; when another chat is in front it is kept for that chat, as a stop phrase's words are, so the new chat's draft is not overwritten. A partial undo leaves the chat shorter and reports the failure; it never prefills and never pretends the edit happened.
- The existing `editLastPrompt` stays as the reply bar's action; it is the one-turn case of the same rules and keeps its guard order and its wording. `editPrompt` on the last prompt does the same without a confirmation.

Alternatives considered: a new gateway method (does not exist), `session.branch_stored` plus undo on the copy (slower, creates a chat the user did not ask for, and leaves a copy to delete), a client-side local rewind (the server would still hold the turns).

### The Edit affordance lives under each prompt, in its own small widget

`PromptActions` is a public widget under `lib/src/chat/widgets/`: one Edit icon button with a label, a tap target per platform, and an optional unavailable state. It is built under a user prompt in `chat_builders.dart` only when the controller's plan for that prompt is non-null; on the last prompt it is drawn only when a finished reply under it provides the reply bar's Edit, so there is never a duplicate button and a thread ending on a prompt with no reply still offers Edit.

`ChatThreadView` gains `promptEditPlan` (a plan per flyer message id) and `onEditPrompt` (message id plus the plan the user agreed to); `boundChatThreadView` binds the plan from the controller, and only the main window passes the callback (`editable`), so conversation windows and the quick panel do not offer it, as they do not offer Edit today. A prompt whose plan is null (replying, held, queued, a command, another client's turn) draws no button rather than a button that does nothing.

Alternatives considered: a long-press menu on the bubble (undiscoverable, and it collides with text selection), reusing `MessageActions` (it would add Copy and read-aloud semantics to user rows and change its catalog), a single "Edit a prompt…" sheet in the header menu (extra navigation for a per-message action).

### Branch family from loaded rows only

`ChatController.branchFamilyOf(ChatThread)` returns a `BranchFamily?` built from `_threads`:

- For a branch, the parent id is `thread.branchParentId`; the parent row is the loaded thread with that id; siblings are loaded threads whose `branchParentId` equals it, plus the open thread itself.
- For an original, the family exists only when at least one loaded thread names it as parent; the parent row is the open thread and the rows are those children.
- Null when there is neither a parent nor a loaded child. Rows are ordered as the list orders them (most recently active first), the open chat is marked, and the original is marked as the original.
- `ChatController.branchFamilies()` builds every loaded chat's family from one pass over `_threads`, indexing threads by id and branches by parent id once; `ChatScreen` uses that map per rebuild, so a sidebar pass over a long list is not a family scan per row.

The sheet is `BranchFamilySheet` (public, plain model: rows with a title, a kind and a current flag, plus `onOpen`), shown through `showAdaptiveSheet` from the thread menu's new `Branches` entry. The entry is offered by `ThreadActionsButton`/`macThreadMenuItems` only when a `BranchFamilyOffer` is passed, which `ChatScreen` builds from the controller map; the sidebar, conversation window and quick panel pass none. The sheet does not call the server; a row opens through the existing `open(..., fetchMissing: false)` path because every row is loaded. Each non-current row is a semantics button with a tap action and an "Open <title>" hint, so a screen reader can activate it.

No ordinal is computed. The session rows do not expose one and the list is paged, so any number would be a lower bound presented as a fact.

Alternatives considered: deriving "N of M" from `created_at` (still incomplete), fetching the whole list to complete the family (a paged list request per sheet, and still no server ordinal), a local map from parent id to children (forbidden by the brief and stale after another client branches).

### Retry with model is skipped

A clean retry-with-model would have to branch at the head, set the model on the new chat and send the last prompt exactly once. The branch answer can be lost: the app must not resend `session.branch_whole` (it keeps the key for the next tap, but the user's next tap is a new intent), and `prompt.submit` is never resent. There is no way to know whether a send into a branch whose answer was lost happened, so the app could either duplicate the branch or send twice. The feature is left out and the limit is recorded in the proposal and this design rather than shipped with a weaker guarantee.

## Risks / Trade-offs

- **A partial undo is visible.** The chat loses the turns that were undone before the failure. → The failure is reported as a turn problem, the composer is not prefilled, and the spec pins it. The alternative (pretending success) is worse.
- **Another client writes between the count and the undos.** → Each iteration re-counts the local prompts after the target and checks the session-action generation; the loop never undoes past the target, and a mismatch stops it as rejected.
- **The family sheet can be incomplete.** → It says it lists loaded chats (the spec records it), and it never shows a total or a position.
- **The prompt action bar adds a row under every user message.** → One icon at the platform tap target, the same subtle colour as the reply bar; the catalog covers 320 pt and 2x text, and the row wraps rather than overflowing.

## Platforms

iOS, Android, macOS, Windows and Linux. No watchOS surface, no native entitlement, manifest or Xcode project change. The confirmation uses the shared adaptive dialog; the sheet uses the shared adaptive sheet.

## Invariants

- API layering: no new REST call and no hand-written client method; the edit uses the existing gateway transport.
- Privacy: the confirmation and the breadcrumbs carry a count and an outcome only; the sheet shows titles already in the loaded list; nothing is stored.
- Telemetry: breadcrumb `chat.prompt.edit` (`outcome`: prefilled, refused, unsupported, partial; `dropped`: a count bucket) is recorded in the controller's edit path, and `chat.branch_family.open` (`rows`: a count bucket) where the screen opens the sheet. No span and no log event: the network work is already covered by the gateway transport's own telemetry.
