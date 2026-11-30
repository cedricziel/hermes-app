# Tasks

One PR, `feat(chat): show how long a finished reply took`. Every behaviour task
starts with a failing test.

## 1. Catalog and helpers

- [x] 1.1 Test `replyTook`: a pair, a missing start, a missing finish, a zero
      span, and a finish before the start
- [x] 1.2 Test `formatReplyDuration` at 0 s, 1 s, 59 s, 60 s, 61 s, 1 h,
      1 h 1 min and 2 h 5 min, and the singular German forms
- [x] 1.3 Add `chatWidgetsReplyTook*` to `lib/l10n/arb/app_en.arb` and
      `app_de.arb` under the `chat/widgets` anchor, with ICU plurals and
      descriptions
- [x] 1.4 Add Widgetbook use cases to `MessageActions`: a reply with its time
      and duration, a failed reply with a duration, and the largest text on a
      narrow screen

## 2. The action row

- [x] 2.1 Test `MessageActions` with a duration: it shows the localized
      fragment after the time, and 320 pt at twice the text size does not
      overflow
- [x] 2.2 Test the transcript: a live reply with a start and finish shows the
      duration, a history reply shows none, and a failed reply with both shows
      it
- [x] 2.3 Implement `reply_duration.dart`, the `duration` in `MessageActions`
      and the pair in `chat_builders.dart`

## 3. Privacy and docs

- [x] 3.1 Confirm no time, duration or text reaches a breadcrumb, span, log or
      app event; the change adds no call
- [x] 3.2 Update `docs/architecture/chat.md` (the transcript chronology
      paragraph that says no reply duration is shown)

## 4. Verify

- [x] 4.1 `dart format .`, `flutter analyze`, `flutter test test/l10n`,
      `flutter test test/architecture`, the touched tests, the Widgetbook subset
      naming the changed use cases, and every test naming the changed symbols or
      keys
- [x] 4.2 Revert each of at least two behaviours and watch its test fail;
      restore
- [x] 4.3 Run `npx --yes @fission-ai/openspec@2.1.1 validate chat-reply-timing
    --strict`
