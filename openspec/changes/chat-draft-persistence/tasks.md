# Tasks

One PR, `feat(chat): keep composer drafts across launches`. Every behaviour task starts with a failing test.

## 1. Store

- [x] 1.1 Add `DraftScope` and the `DraftStore` interface (`read`, `write`, `delete`, `deleteAccount`, `deleteServer`) with the 20,000-character and 50-chat constants; a scope test proves equal scopes match and another profile or chat does not
- [x] 1.2 Add `DurableDraftStore` (AES-256-GCM, `SecureDraftKeys`, `${queueDirectory()}/drafts`, hashed path levels, AAD-bound scope, atomic rename, one file-locked chain): round-trip, per-chat isolation, ciphertext without the text, wrong-scope row reads as none — `test/chat/drafts/durable_draft_store_test.dart`
- [x] 1.3 Caps and eviction in the store: a 20,000-character draft stores, 20,001 does not, the 51st chat evicts the least recently written, and a failed eviction leaves the new row — same test file
- [x] 1.4 Corrupt rows (truncated, wrong AAD, wrong version, invalid JSON) read as no draft without throwing and record `chat.draft.storage_failed`; `deleteConversation`, `deleteAccount` and `deleteServer` remove rows and keys — same test file
- [x] 1.5 Serialized writes: interleaved writes and deletes land in call order and `settle` waits for the chain — same test file

## 2. Autosave and persistence

- [x] 2.1 Add `DraftAutosave` (debounce 400 ms, one write chain, empty text clears, over-cap skipped, `_closed` after dispose): tests for debounce coalescing, a write then a clear ordering, an over-cap skip and a failure reported without throwing — `test/chat/drafts/draft_autosave_test.dart`
- [x] 2.2 Add `DraftPersistence` (scope gating on lock, readiness, profile and window owner; sign-out cleanup; session expiry kept) — `test/chat/drafts/draft_persistence_test.dart`
- [x] 2.3 Provide `DraftPersistence` in `app_lock_providers.dart` beside `QueuePersistence`, opened lazily with the telemetry event logger — a provider test or the existing app-shell test builds it

## 3. Screen

- [x] 3.1 Add `chat_screen_drafts.dart`: a composer listener that ignores programmatic sets, schedules the autosave, clears on empty text, flushes on owner change, `paused` and `hidden`, restores once per owner without overwriting typed text and never sends; a widget test proves round-trip across two screen instances, per-chat isolation and no overwrite — `test/chat/draft_composer_test.dart`
- [x] 3.2 Clear the stored draft on an accepted send, on chat delete (through `ThreadHousekeeping.prepareDelete` and a new `ChatController.draftDelete`), and on sign-out/server change after in-flight writes; session expiry keeps it; the adoption branch deletes the old id's row — widget tests in the same file (a deleted chat's row is gone; a new chat's words move from its local id to the session id)
- [x] 3.3 Prove App Lock reads nothing and a 320 pt / 2x layout is unchanged — widget test in the same file

## 4. Checks and docs

- [x] 4.1 Allowlist the new intentional catch-alls in `test/architecture/architecture_guards_test.dart` with reasons (telemetry, corrupt rows, cleanup) and run `flutter test test/architecture`
- [x] 4.2 Update `docs/architecture/chat.md` with the draft store's scope, protection, caps, clearing and known limits
- [x] 4.3 `dart format .`, `flutter analyze`, the draft, composer, chat-screen, queue, l10n and architecture tests, every file naming a changed symbol, and `npx --yes @fission-ai/openspec@2.1.1 validate chat-draft-persistence --strict`
