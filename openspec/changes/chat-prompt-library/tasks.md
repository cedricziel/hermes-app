# Tasks

## 1. Planning

- [x] 1.1 OpenSpec change `chat-prompt-library`: proposal, spec delta, design, tasks.
- [x] 1.2 Design pass recorded in `docs/design-briefs/chat-prompt-library.md` (states, layout, copy, accessibility, decisions; the canvas was not rendered in this session, the brief records the pass).

## 2. Data

- [x] 2.1 Write failing tests for `SavedPrompt` parsing (good row, missing field, wrong type, unreadable time, non-list value) and the caps, then implement the model and `PromptLibraryStore` over `SharedPreferencesAsync` with one serialized write chain.
- [x] 2.2 Write failing tests for a store that starts empty (migration from nothing), round-trips a save, keeps the created time on an edit, refuses a 201st prompt and over-long fields with a result kind, and skips corrupt rows without throwing.

## 3. Insertion

- [x] 3.1 Write failing tests for `insertPrompt`: empty draft, end of a draft, cursor mid-text, an existing blank line, a selection, and a tail after the cursor; then implement it.

## 4. Catalog

- [x] 4.1 `PromptLibraryView` (list, search above eight rows, empty state, row with preview and updated time, delete confirmation copy) and `PromptLibraryEditor` (new, edit, errors, delete row) as plain-model widgets with Widgetbook use cases: empty, rows, search results, editor, delete confirmation, 320 and 900 wide, light and dark, 2x text.
- [x] 4.2 Register the directory in `widgetbook/directories.dart`; run `flutter test test/widgetbook_test.dart -j 1 --name '^Chat prompt library / '`.

## 5. Wiring

- [x] 5.1 `showPromptLibrary` over `showAdaptiveSheet` with a nested navigator for the editor, the store, the draft text and the insert callback; save-current-text with an auto title.
- [x] 5.2 Add the composer action (a `NamedIconButton` in the composer's leading controls) through `ChatComposer`, `buildChatComposer`, `ChatThreadView` and `boundChatThreadView`; only `ChatScreen` passes it.
- [x] 5.3 Write failing widget tests: insert appends, never calls the send callback, closes the sheet; save from the draft; editor save and delete confirm (Cancel keeps it); App Lock closes the sheet and editor; no overflow at 320 pt and 2x text; row and control names.

## 6. Text and rules

- [x] 6.1 Add `chatPromptLibrary*` keys under a new `lib/src/chat/prompt_library` area anchor in `app_en.arb` and `app_de.arb`, sorted, with count plurals; run `flutter gen-l10n` and `flutter test test/l10n`.
- [x] 6.2 Add the breadcrumb and log events; a test asserts no title, body or id reaches them.
- [x] 6.3 Update `docs/architecture/chat.md` (the composer paragraph and a prompt library paragraph).

## 7. Finish

- [x] 7.1 `dart format --output=none --set-exit-if-changed .`, `flutter analyze`, the touched tests, `flutter test test/l10n`, `flutter test test/architecture`, and every test naming the new symbols, keys and strings.
- [x] 7.2 Revert-the-fix evidence for two behaviours recorded in the PR body.
- [x] 7.3 Commit by name, push the branch. No PR, no roadmap edit.

## 8. Review fixes (PR #1460)

- [x] 8.1 Scope the store to the server and account (`PromptLibraryScope`, a digest key), delete the scope on an explicit sign-out and on a server/account change, and prove the cross-account case, the server change, `deleteStored` and the key's contents in tests.
- [x] 8.2 Correct `docs/architecture/chat.md` and the design: only the main window offers the library; the conversation window and the quick panel offer none.
- [x] 8.3 Count caps and cut the auto title in grapheme clusters (`package:characters`), with tests at the emoji boundary.
- [x] 8.4 Drop the unused `PromptLibraryStore.search`, `promptSaveSucceeded` and `SavedPrompt.preview`; the row model owns the preview.
- [x] 8.5 A failed write rolls the change back and returns `notStored` (delete returns false); the editor says "Couldn't save this prompt." and the sheet says "Couldn't delete this prompt.", with tests.
- [x] 8.6 Test every editor refusal through the sheet, the breadcrumb payload (counts only) and the serialized write chain under a gated preferences store.

## 9. Second review round (PR #1460)

- [x] 9.1 Bind the auth listener once as an instance method, remove that same reference, and clear the library fields on dispose; a disposed screen leaves no listener (`chat_screen_prompt_library_test.dart`, plus the app shell and voice-call suites).
- [x] 9.2 Keep the scoped prompts across a session expiry (the scope listener ignores an expiry-only departure), with a test that reopens the library after a recover; docs already said so.
- [x] 9.3 `clearStored` marks the store deleted, waits for a write in flight and then removes the key; later saves report `notStored`. Interleaving and after-clear tests.
- [x] 9.4 Route sign-out through `clearStored` (the public method now has a caller).
- [x] 9.5 Test a failed delete from the row menu and from the editor: the words appear and the row/editor survive.
- [x] 9.6 Replace the polling sign-out test with one condition wait on a probed value, and cover the owner-lost path and the sign-out-event path separately.
