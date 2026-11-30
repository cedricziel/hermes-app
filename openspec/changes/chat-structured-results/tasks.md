# Tasks

## 1. Model and parser

- [x] 1.1 Write failing parser tests for every type, every cap boundary, wrong JSON types, an
      unknown type, a 2,001-character string and a missing key; verify they fail on the empty model.
- [x] 1.2 Add the sealed `ChatDataPart` model and `ChatDataPart.parse`, plus link safety through
      `PageLink`; verify `test/chat/parts/chat_data_part_test.dart` passes and a fuzzed/malformed input
      never throws.
- [x] 1.3 Write the registry precedence tests (first matching entry wins, a null builder falls
      through, a throwing builder falls through, the fallback runs, an empty card is declined); add
      `ChatPartRegistry`; verify `test/chat/parts/chat_part_registry_test.dart` passes.

## 2. Catalog and widgets

- [x] 2.1 Add the en and de ARB keys under `chatDataPart*` in their area, sorted; run
      `flutter gen-l10n` and verify no key is missing in either locale.
- [x] 2.2 Build one widget per type plus the invalid/none state under
      `lib/src/chat/parts/widgets/`, with plain models and callbacks only; verify with widget tests for
      each state.
- [x] 2.3 Add `widgetbook/chat_data_part_use_cases.dart` (one use case per type, light/dark, 320 and
      900 width, 2x text) and register it in `widgetbook/directories.dart`; verify
      `flutter test test/widgetbook_test.dart -j 1 --name '^Chat data parts / '`.
- [x] 2.4 Add the options receipt behaviour (tap once, read-only after, a line when no send is
      possible) and verify with widget tests.

## 3. Ingress

- [x] 3.1 Write a failing ingress test with a fake tool result carrying `ui`: part under the call,
      raw JSON not repeated, no part for an error call, generic card on a malformed payload.
- [x] 3.2 Add `ChatDataPartIngress`, the registry entry that suppresses the rows body for a valid
      part, and the slot under each call in `ToolCallGroup`; verify the ingress test and
      `test/tool_call_group_test.dart`.
- [x] 3.3 Thread the existing send callback and the in-memory choice receipts from `ChatScreen`
      through `ChatThreadView`/`buildChatBuilders`/`ToolCallGroup`; verify a tap sends exactly one
      prompt and that catalog/window contexts show the unavailable line.

## 4. Observability and privacy

- [x] 4.1 Record `chat.part.rendered` with `type` and `outcome` only, once per call, through
      `Breadcrumbs` with `Breadcrumbs.none` fallback; add a test asserting the breadcrumb and that no
      part content appears in it.
- [x] 4.2 Add an architecture/style run and confirm no `Image.network`/`NetworkImage`, no English
      literal in the new widgets and no new raw JSON duplication; verify
      `flutter test test/architecture` and `dart run tool/style_score.dart --no-list`.

## 5. Verification

- [x] 5.1 Run `dart format --output=none --set-exit-if-changed .`, `flutter analyze`, the touched
      test files and `flutter test test/architecture`; verify all green.
- [x] 5.2 Revert one parser cap and one ingress rule, watch the named tests fail, restore; record
      the commands and output for the report.
- [x] 5.3 Grep `test/`, `widgetbook/` and `integration_test/` for every new ARB key and public symbol
      and run every matching file.
- [x] 5.4 Update `docs/architecture/chat.md` with the parts channel and its rules; verify the
      Markdown diff holds only the intended lines.
- [x] 5.5 Commit with Conventional Commits, stage files by name, push `feat/chat-data-parts`; do not
      open or merge a PR and do not edit `docs/roadmap.md`.

## 6. Review fixes

- [x] 6.1 Sanitise a facts row's label and value with `wellFormedText` and cover a lone surrogate
  in the widget test.
- [x] 6.2 Make `chatDataPartTableLabel` a nested ICU plural for columns and rows in English and
  German, and put `chatDataPartProgressPercent` on `_noPlural`; run `test/l10n`.
- [x] 6.3 Make the send path report acceptance, record an options receipt only after acceptance,
  disable the choices while a send is in flight, and pass no send path when the composer cannot
  send (including App Lock); cover a refused and a pending send.
- [x] 6.4 Key choice receipts by profile and chat id (`ChatPartReceipts.follow`) so a list re-read
  keeps them; cover it.
- [x] 6.5 Give the ingress widget test the live result text and assert the raw `ui` JSON is not
  painted; prove the suppression entry is needed.
- [x] 6.6 Re-resolve a slot when its send or open callback changes, so a rebuilt slot cannot keep
  the old send path; cover it.
- [x] 6.7 Bound the table to its first 50 rows with Show more, cut a cell to 120 characters and use
  fixed-width columns; a table with no cell is the empty state. Cover both.
- [x] 6.8 Reject a non-finite percent; update the design record names and behaviour; pass the
  conversation window's and quick panel's send path to their parts.

## 7. Second review fixes

- [x] 7.1 Keep the options view's element at its position across a re-resolve and write an
  accepted choice to the chat's receipt store even when the row was rebuilt meanwhile; a
  chat-screen test taps twice and sees one send, one receipt, and the draft untouched.
- [x] 7.2 Give the conversation window and the quick panel their own `ChatPartReceipts`, threaded
  through `boundChatThreadView` and keyed by chat id.
- [x] 7.3 Add `clearDraft: false` to a part send in the main screen, a window and the panel, so a
  draft equal to the option's label is not cleared.
- [x] 7.4 Scope the App Lock claim in `docs/architecture/chat.md` to the main screen.
- [x] 7.5 Add `Chat data parts / Slot` use cases (rendered, no result, invalid, fallback,
  no-send-path).
- [x] 7.6 Guard the table's fixed, bounded column widths with a widget test.

## 8. Third review fixes

- [x] 8.1 Unmount a sending slot and prove the receipt is recorded and the rebuilt part is
  read-only; prove a re-resolved options part cannot send a second choice while the first is in
  flight.
- [x] 8.2 Cover a choice that carries none of the composer's staged attachments and leaves them.
- [x] 8.3 Put the part body entry after every named tool view and before the rows fallback; prove a
  terminal and a web search keep their own view, and a viewless tool takes the part.
- [x] 8.4 Prove the main screen and the quick panel drop a receipt when the chat changes; document
  that a conversation window holds one chat for its life.
- [x] 8.5 Cover App Lock in the main screen: the choices read unavailable and nothing is sent.
- [x] 8.6 Make a slash-labelled option visibly unsendable on every surface and refuse it in every
  send path.
- [x] 8.7 Let an accepted quick-panel send touch the resume window again, and document the receipt
  key overlap for calls without an id.
