# Tasks

## 1. Matcher

- [x] 1.1 `lib/src/chat/find/conversation_find.dart`: `findInConversation(messages, query)`
      returning ordered hits (message id, role, snippet, hit offset), the trimmed query and
      the count; 200-character cap, blank query yields nothing, one hit per message.
- [x] 1.2 Snippet builder: 120 characters around the first hit, whitespace collapsed,
      ellipses where cut, `safePathText` for display.
- [x] 1.3 Unit tests: case-insensitivity, surrounding whitespace, cap, no tool/reasoning
      hits, ordering, count, snippet bounds and placeholders.

## 2. Surface widget (catalog first)

- [x] 2.1 `lib/src/chat/find/widgets/conversation_find_panel.dart`, plain model: query +
      results + active index + callbacks; field row, count/position row, results list,
      close; Escape through `CallbackShortcuts`; no-results and older-messages notes.
- [x] 2.2 ARB strings in `app_en.arb` and `app_de.arb` under a new
      `@@x-area-chat/find` anchor, count as a plural; run `flutter gen-l10n`.
- [x] 2.3 Widgetbook use cases under `Chat find`: empty, results, no results, older
      messages not loaded; light/dark, phone/desktop width and 2x text come from the
      global addons.

## 3. Jump to a message

- [x] 3.1 `TranscriptJump` notifier and `FollowingChatList.jumpTo`: stop following, then
      `InMemoryChatController.scrollToMessage`.
- [x] 3.2 `ChatThreadView.findBar` slot between header and activity line.
- [x] 3.3 Tests: selecting a hit asks for the right message id and the list scrolls;
      following resumes only at the bottom.

## 4. Entry points

- [x] 4.1 `MacCommand.findInConversation`; `edit` section in `menuLayout` with ⌥⌘F
      (Mac/iPad) and F3 (Windows/Linux); render it inside the Mac Edit menu and the
      desktop bar; label in both locales.
- [x] 4.2 `ChatScreen`: the menu handler, the phone header action, and the panel wired to
      the open chat's messages and `hasOlder`.
- [x] 4.3 Conversation windows: their own panel, a `find` link command and the
      `ConversationWindowsMenu` entry; disabled while the quick panel is shown.
- [x] 4.4 Tests: chord registry has no repeated chord on any platform, ⌘F still opens the
      cross-chat search, the phone header action opens the panel, Escape closes it, the
      quick panel offers none.

## 5. Verify

- [x] 5.1 `dart format`, `flutter analyze`, touched tests, `test/l10n`,
      `test/architecture`, the catalog subset and every test naming the new symbols.
- [x] 5.2 Revert-the-fix evidence for the chord clash scan and for the jump callback.
- [x] 5.3 `npx --yes @fission-ai/openspec@2.1.1 validate chat-in-thread-find --strict`.
