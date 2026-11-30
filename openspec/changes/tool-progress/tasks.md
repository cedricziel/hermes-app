# Tasks

One PR, about 500 changed lines or fewer, `feat(chat): show live progress of a running tool call`.

## 1. Contract and transport

- [x] 1.1 Write the failing mapper tests: a `tool.progress` frame with `tool_id`, `name`, `progress`, `total`, `percent` and `message` maps to `ToolProgressUpdated` with every field; a frame with `progress` and `total` but no `percent` has a null percentage; a missing `tool_id`/`name`/`progress`, a mistyped `percent`/`message`, and a random or truncated payload map to null or a null field without throwing. Then add the event and the lenient decoder.
- [x] 1.2 Update `test/gateway/gateway_contract_test.dart`: `tool.progress` is `Use.shown`, with the reason that a running call's card shows its live progress, and a sample payload that maps.

## 2. Controller and store

- [x] 2.1 Write the failing controller test with `FakeChatTransport`: a progress frame lands on the right call by id and not another; a frame for a settled or unknown call stores nothing; a `tool.complete` and an idle settle clear the call; a late frame after the settle is dropped; sign-out/`_stopFollowing` clears the store; a progress frame notifies no chat listener (the list does not rebuild) and leaves the reply's messages identical. Then implement `ToolProgressStore`, `ChatController.toolProgress`, `_onToolProgress` and the clears.
- [x] 2.2 Write a failing test that `ToolProgress` and the store print neither the message nor a tool id.

## 3. Catalog and screen

- [x] 3.1 Run the design pass and record it: `docs/design-briefs/tool-progress.md`, with the decisions in `design.md`. The canvas needs the repo owner's Artifact access; if it is not reachable, the brief is the record and the canvas is the owner's step.
- [x] 3.2 Build `ToolCallProgress` and its Widgetbook use cases in `widgetbook/chat_use_cases.dart` (with a percentage and message; a message only; nothing to show), in both themes and at phone and desktop width; run `flutter test test/widgetbook_test.dart -j 1 --name '^Chat / ToolCallCard '`.
- [x] 3.3 Write the failing widget tests: the card shows the percentage and message from the store and updates in place; no percentage without `percent`; the line goes when the call settles; the line is absent for a settled card even if the store still holds a value. Then wire `ToolCallCard`, `ToolCallGroup`, `buildChatBuilders`, `ChatThreadView` and `boundChatThreadView`.
- [x] 3.4 Write the failing chat-screen test: a running call with a long burst of progress frames renders the latest percentage and message with no exception, and clearing the call removes the line.

## 4. Copy, docs, verify

- [x] 4.1 Add `chatWidgetsToolProgressPercent` to `lib/l10n/arb/app_en.arb` and `app_de.arb` under the `chat/widgets` anchor and run `flutter gen-l10n`.
- [x] 4.2 Update `docs/architecture/chat.md` (tool call cards, the store, clearing) and `docs/architecture/gateway.md` (`tool.progress` as shown).
- [x] 4.3 Check `.claude/skills` for an entry this makes stale (the `gateway_contract_test` classification and the tool-card description); update it or note why not.
- [x] 4.4 Run `dart format --output=none --set-exit-if-changed .`, `flutter analyze`, `dart run tool/style_score.dart --no-list` (no regression from S 1114), every test file that names a changed string, key or symbol, and `npx --yes @fission-ai/openspec@2.1.1 validate tool-progress --strict`.
- [x] 4.5 (workflow screenshots looked at: `chat-phone/07-tool-progress.png`, `chat-desktop/07-tool-progress.png`; a real MCP server's frames and a device look were not available) UI check: `verify-in-app` or the workflow screenshots, and one real device look; list what was not checked on a device.
