# Tasks

One PR, `feat(chat): transcript chronology and quoting`. Every behaviour task starts with a failing
test.

## 1. Catalog and helpers

- [x] 1.1 Add Widgetbook use cases first: `ChatDaySeparator` (Today, Yesterday, a date), and
      `ChatMessageTime` (a time, and the same in the narrow frame), in both themes at phone and
      desktop width
- [x] 1.2 Test `daySeparatorLabel` and `localDayOf`/`startsNewLocalDay`: across local midnight, two
      offsets of the same instant, yesterday, older dates, and an injected clock
- [x] 1.3 Add `chatWidgetsDayToday`, `chatWidgetsDayYesterday`, `chatWidgetsQuote`, and their German

## 2. Separators and times

- [x] 2.1 Test `ChatDaySeparator`: a real heading with the label in its semantics, and no overflow at
      320 pt and 2× text
- [x] 2.2 Test the transcript: one separator before the first message of a day, none above the first
      day, and the day boundary of a chat that crosses midnight
- [x] 2.3 Test `ChatMessageTime`: local time text, exact time in semantics, desktop hover tooltip,
      and no widget when there is no timestamp
- [x] 2.4 Test the action row with a time at 320 pt and 2× text: it wraps and does not overflow
- [x] 2.5 Implement the separator and the times in `chat_builders.dart` and `message_actions.dart`
- [x] 2.6 Check for a real reply start/finish pair; ship no duration when none exists and state the
      gap in the PR body

## 3. Quote

- [x] 3.1 Test `insertQuoteIn`: insertion at the cursor, the draft kept on both sides, a capped
      4,000-character selection, exact text, a blank line, and a collapsed cursor after the block
- [x] 3.2 Test a real composer: quoting changes the draft and sends nothing
- [x] 3.3 Test the quote offers: an item in the selection menu on a touch platform, a floating action
      on a desktop, and no Quote when the surface offers none
- [x] 3.4 Implement `QuotableSelection`, the quote insertion, and the `onQuote` wiring from
      `ChatThreadView` to the assistant text
- [x] 3.5 Add the Widgetbook use case for `QuotableSelection`, including the read-only state

## 4. Privacy and docs

- [x] 4.1 Confirm no message text, time, date or title reaches a breadcrumb, span, log or app event;
      no test adds one, and the change adds no call
- [x] 4.2 Update `docs/architecture/chat.md` with the day boundary, the message times and the quote
      insertion

## 5. Verify

- [x] 5.1 `dart format .`, `flutter analyze`, `flutter test test/l10n`, `flutter test
    test/architecture`, the touched tests, the Widgetbook subset naming the new use cases, and
      every test naming the changed symbols or keys
- [x] 5.2 Revert each of at least two behaviours and watch its test fail; restore
- [x] 5.3 Run `npx --yes @fission-ai/openspec@2.1.1 validate chat-transcript-chronology --strict`
