# Design

## Context

See `proposal.md` - Why, and `specs/chat-drafts/spec.md` for the behaviour this design implements.

The composer's draft is `_drafts`, a `Map<(String?, String?), TextEditingValue>` on `_ChatScreenState`, keyed by `(profile, chat id)` and swapped in `_changed()` when `_composerOwner` changes. It is memory only.

The durable queue (`lib/src/chat/queue_storage/`) is the working precedent for chat text at rest: `QueuePersistence` (a `ChangeNotifier` provided in `app_lock_providers.dart`) gates access on App Lock, the authenticated session and `windowSessionOwnerKey`; `DurableQueueStore` writes AES-256-GCM rows under `${DurableQueues}/<serverHash>/<accountHash>/<scopeHash>/` with a key per account from `SecureQueueKeys`, an AAD that binds the exact scope, atomic rename, one file-locked chain per directory, tombstones for a deletion that was interrupted, and a `settle` hook for tests. `queueDirectory()` reaches the platform's protected folder through the `hermes_app/queue_storage` channel (iOS `FileProtectionType.complete`, 0700, no backup; Android `noBackupFilesDir`; Linux/Windows application support, 0700 on Linux).

`PromptLibraryStore` shows the alternative (shared preferences, scope digest) and is not reused: its bodies are plaintext, which a draft must not be.

## Goals / Non-Goals

Goals beyond the proposal: the screen change stays small (one new `part` file plus listener and hook), the store is unit-testable without a screen, and every ordering question (save vs clear vs sign-out) is answered in code, not by timing.

Non-goals are the proposal's. Additionally the design does not introduce a cross-process broker like `QueueOperationBroker`: drafts are only written by the main window, and the store's single `_locks` chain plus file lock is enough.

## Decisions

### A dedicated store beside the queue, not a queue record

A draft is not a queued prompt: it is never dispatched, has no state machine and no attachments. Adding it to `PromptQueueStore` would put draft rows in every queue read and let a queue delete take drafts with it. The draft store reuses the model (scope, keys, directory, cipher, AAD, atomic write, serialization, tombstones) in its own files instead.

Directory: `${queueDirectory()}/drafts`, so the platform already created the protected parent; the store creates its own subtree with the same rules (a `.lock` file beside it). Rows live at `${drafts}/<serverSha>/<accountSha>/<scopeSha>/draft.rec`, where `scopeSha` digests the profile and chat id; none of the four values is readable from the path.

### Own key namespace, same protection settings

`SecureDraftKeys` mirrors `SecureQueueKeys` with `hermes_drafts_v1` / `hermes.draft.key.v1.<accountSha>`, the same `unlocked_this_device` accessibility and no-backup. A separate key namespace keeps a draft-key problem from making queued prompts unreadable and lets either store be deleted without touching the other's key material. The key is AES-256-GCM (the queue's cipher); AAD is `draft.v1/<serverSha>/<accountSha>/<scopeSha>/draft.rec`.

### The scope, and what a "chat id" is

`DraftScope(serverKey, accountKey, profile, conversationId)`, built by `DraftPersistence.scopeFor(chatId, profile)` from `auth.baseUrl`, `windowSessionOwnerKey(auth)` and a non-empty profile, exactly as `QueuePersistence.scopeFor` does, plus `!lock.covered` and a ready connection. A null scope means "do not read or write", not an error.

Conversation id is `ChatController.selectedId`, the thread's id. Hermes ids are stable across launches. A local "New chat" gets a per-launch microseconds id, so its row is orphaned on relaunch (evicted by the cap) and is never restored into a different chat; within one session the in-memory map already covers it.

### Screen wiring: one autosave, one restore pass

`DraftAutosave` (plain class, no widgets) owns the debounce and the per-scope write chain; it calls the persistence (`write`, `delete`), never the store, so the persistence's chain decides the order against a sign-out. It reports no failure itself: the store (or the persistence, for a store that cannot be opened) records it, and the autosave only swallows it so the composer keeps working. The screen holds one per `ChatScreen` state, created only when `DraftPersistence` is provided (the main window).

- `_composerController` gets a second listener, `_draftTextChanged` (`chat_screen_drafts.dart`), which ignores programmatic sets (`_applyingDraft`, set by `_setComposerQuietly`) and calls `_draftAutosave.changed(scope, text)`, bumping `_draftEdit`. An empty text clears the stored draft: that is how a send's local `clear()` and a delete-by-hand both land. The send path itself is unchanged.
- `_changed()` flushes the autosave for the owner being left before swapping `_composerOwner`, then asks for a restore once per owner (`_draftRestored`, a set of owners this screen has asked for), and leaves the owner unmarked when no scope was available (locked, not ready) so unlocking retries through `_appLockChanged`.
- The restore is one `read`: it applies only if the owner is still the open one, `_draftEdit` has not moved since the read started, the in-memory `_drafts[owner]` is empty and `_composerController.text` is empty. Apply sets `TextEditingValue(text:, selection: collapsed(end))` under `_applyingDraft`.
- `didChangeAppLifecycleState` flushes on `paused`/`hidden`. `dispose` flushes and disposes the autosave; a flush after dispose is dropped by the autosave's `_closed` flag, so a disposed screen cannot write.
- Adoption (a new chat whose thread object takes the session id) already moves the in-memory draft; the same branch deletes the stored row under the old scope, so no orphan is left behind when the old id was persisted.
- `_checkAvatarOwner` (sign-out, server change, account change) already clears the composer and `_drafts`; it now cancels the autosave first and suppresses the resulting text change, so a sign-out never writes a last row. Deletion of stored rows is `DraftPersistence`'s job (below).

### Deletion belongs to the persistence object

`DraftPersistence` mirrors `QueuePersistence`: it listens to `AuthController.signedOut`; an explicit sign-out queues a delete of the account (or the whole server when the address is already gone) and runs it through its own serialized chain, so it lands after any write that had started; a session expiry only notifies. A chat deletion goes through the existing `ThreadHousekeeping.prepareDelete` hook, which already deletes the chat's queue: `ChatController` gains an optional `draftDelete` callback, and the cleanup runs both deletes before `forget(thread)` and reports a partial cleanup in the same way.

This keeps the ordering guarantee in one place: every write, delete and cleanup of this object runs through one chain, so a write cannot land after the delete a sign-out started. The autosave asks the persistence to write, not the store, so its write is ordered against that chain; and a write names a scope whose server and account must still be the connection's (`windowSessionOwnerKey`, `auth.baseUrl`), so a write that arrives during or after a sign-out, a server change or an account change stores nothing. A locked app is not a reason to drop a write: the text was typed before the lock, and only _reads_ are refused while covered.

### Caps

20,000 characters is checked on grapheme clusters (`characters`), like the prompt library, so an emoji counts once. The count runs once the debounce fires (`DraftAutosave._flushPending`), not on every keystroke. Text over the cap is not stored and the last good draft stays; the composer keeps the full text. 50 chats per account is enforced on write: count `draft.rec` files under the account, and if the write would add a 51st, record the row then delete the least recently modified one. `File.lastModified()` is the recency and needs no index; a failed enumeration drops the write's eviction step rather than failing the save.

### Failure and corruption

Reads: any decrypt, JSON, version or scope mismatch makes the row read as no draft; the row is not deleted (a later write replaces it) and `chat.draft.storage_failed` records `load` with `corrupt_row`. A row whose account key is missing or unreadable also reads as no draft (`key_unavailable` / `invalid_key`), since nothing can open it. Writes and deletes: the failure is recorded once, by the layer that knows the reason — `DurableDraftStore._failure` for a store operation (with `reportChatBug` for an `Error`, while an I/O `Exception` stays a counted event), and `DraftPersistence._openFor` for a store that cannot be opened. The persistence and the autosave never report the same failure again; the autosave only swallows it so the composer keeps working. Nothing reaches the composer.

### App Lock and other surfaces

`DraftPersistence.visible` follows `QueuePersistence.visible` (`!lock.covered`), and `scopeFor` refuses while covered, so a locked app reads no draft. Conversation windows and the quick panel have their own provider trees without `AppLockController` or `DraftPersistence`; `ChatScreen` reads it with `_maybeRead`, so those surfaces never read or write drafts. No snapshot, notification, watch or Siri path is touched.

### Platforms and invariants

Affected: iOS, Android, macOS, Windows, Linux. watchOS is not (it relays through the phone and holds no draft). No entitlement, manifest or Xcode project change: the store lives under the folder the existing `hermes_app/queue_storage` channel already creates, and uses only `dart:io`.

Invariants touched:

- App Lock and privacy: a draft is user content; it is encrypted at rest, scoped, deleted on sign-out and kept out of every surface a locked app shows. No token, server address, profile name or chat id is stored in readable form.
- Telemetry must never break the app: every event call is inside the store's existing catch-all convention, and a failing logger cannot fail a save.
- No REST or RPC call is added, so the API layering invariant is untouched.

### Observability

- `chat.draft.storage_failed` (`AppEventLogger`, `DurableDraftStore._failure`, and `DraftPersistence._openFor` for a store that cannot be opened): `operation` one of `load` | `write` | `delete` | `cleanup`, `reason` a fixed word (`corrupt_row`, `invalid_key`, `key_unavailable`, `cleanup_pending`, `text_too_long`, `unavailable`), `error.type`. It counts a broken store and says which step failed; none of the three attributes can hold text.
- `reportChatBug` (`DurableDraftStore._run` and `DraftPersistence._openFor`, one place per failure) hands an `Error` to the crash reporter with the fixed place name "a chat draft store"; an I/O `Exception` stays the event above, and the autosave reports nothing itself so no failure is counted twice.
- No span: local file I/O with no remote boundary. No breadcrumb: the composer's text is not a navigation step, and a breadcrumb per save would be noise.

## Risks / Trade-offs

- [Orphaned rows from local "New chat" ids and from thread objects replaced by an id change] → eviction by the 50-chat cap; the adoption branch deletes the old id's row when it is known.
- [A debounced write lost if the process is killed without a lifecycle event] → the debounce is short (400 ms) and pause/hidden flush; a hard kill between a keystroke and the flush loses at most that window, which is the same exposure the OS gives any autosave.
- [A large draft in a very long composer costs a grapheme count per change] → the count runs on the debounced tick, not per keystroke.
- [Encryption key lost from secure storage (keychain reset) makes rows unreadable] → reads treat them as no draft; the next write makes a fresh key and deletes the rows it can never open (their scope rows too), so drafts keep persisting rather than failing forever; queued prompts keep their own key.
- [A `Timer` write after the screen is gone] → `_closed` in `DraftAutosave` drops it, and `dispose` flushes first.
- [Two screens for one chat (a handoff rebuild) both writing] → the store's chain serializes; the last write is the current composer, and both run in the same isolate.

## Migration Plan

No stored data exists to migrate; a first run writes nothing until the user types. Rolling back the app leaves encrypted rows that the old build never reads; they are removed by sign-out, a chat delete or the account's next 51st draft, and are not readable without the key. No flag or version gate is needed.

## Open Questions

None.
