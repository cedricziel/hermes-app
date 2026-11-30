# Tasks

One PR, `feat(chat): artifact cards and viewer`. Every behaviour task starts with a failing test.

## 0. Design pass

- [ ] 0.1 Run the Claude Design pass over the card and the viewer (surfaces and states are in the
      proposal's "Design pass" section), record decisions and copy in
      `docs/design-briefs/chat-artifact-cards.md`, and update that section with the canvas link
      before any Widgetbook work starts

## 1. Artifact index

- [x] 1.1 Add the fence scanner as a pure function, with a parity test over the forms both it and
      the renderer understand (plain, ~~~, up to three spaces of indent, CRLF, nested backticks,
      unterminated); a quoted or list-item fence is deliberately not carded
- [x] 1.2 Classify blocks (HTML/SVG document at ≥ 1,000 characters; any block at ≥ 60 lines or
      ≥ 4,000; open fence never; assistant messages only) with a table test on both sides of every
      threshold and the three unlabelled-document prefixes
- [x] 1.3 Derive titles (`<title>`, first `<h1>`, leading filename comment, fixed name per kind) and
      group versions by equal (kind, title) in document order, tested per source, a missing title,
      an entity in a title, and three same-titled blocks
- [x] 1.4 The scan is one linear pass with no backtracking and the existing 1,000-fence
      render-cost test stays the bound; no separate measurement was added

## 2. Card

- [x] 2.1 Add the Widgetbook use cases first — each kind, a derived title, a very long title,
      several cards in one reply, a streaming reply beside a card — in both themes at phone and
      desktop width, and make them build in `test/widgetbook_test.dart`
- [x] 2.2 Render the card from `BoundedMarkdown`'s `codeBuilder` when the renderer reports the fence
      closed and its body is one the index read, and as plain code when it is not; tests: an HTML
      fence becomes a card, a small fence stays code, a reply without an artifact is unchanged, a
      user message is unchanged, a mismatch falls back to code, and a card is not syntax-coloured
      and is not charged against the highlight budget
- [x] 2.3 Give the card one accessible control (title, kind, size, open hint) and assert in a
      semantics test that the label carries no more than those facts and that the node can be
      activated; Copy lives in the viewer

## 3. Viewer

- [x] 3.1 Add Widgetbook use cases for the viewer (short source, long source, version stepper,
      long title) before the viewer exists
- [x] 3.2 Build the viewer: full-screen, source through the markdown code pipeline, Copy, Save,
      Share (iOS and Android), close; the version stepper opens at the tapped card's version;
      widget tests cover Copy, close and the "2 of 3" label (Save and Share need the platform
      sheets and are not unit-tested)
- [x] 3.3 Save through the existing path-based blocks (temp file in the app cache, then `FileExport`
      or `share_plus` by path) and delete the temp file as soon as the sheet returns; a test asserts
      the name comes from the title slug and the extension from the kind
- [x] 3.4 App Lock coverage comes from `AppLockGate`, which wraps the navigator; the viewer holds
      nothing across the close — the temp file is gone when the sheet returns
- [x] 3.5 Add the strings to `app_en.arb` and `app_de.arb` under the chat area anchor, run
      `flutter gen-l10n`, and keep the widget tests green

## 4. Telemetry

- [x] 4.1 Record the breadcrumbs `artifact.opened`, `artifact.source_opened` and the log events
      `artifact.copied`, `artifact.saved`, with only kind and how; a test drives the card and the
      copy action and asserts no title, text, size, path, id, server or profile reaches them (the
      save and share paths need the platform sheets and are not unit-tested)

## 5. Docs and finish

- [x] 5.1 Update `docs/architecture/chat.md` with the artifact path (index, card, viewer, save) and
      add the card to `docs/building-blocks.md` if it becomes one
- [x] 5.2 Add an artifact step to `test/workflows/chat_workflow_test.dart` (phone and desktop, light
      and dark) and check its screenshots
- [x] 5.3 Run `openspec validate chat-artifact-cards --strict`, `dart format`, `flutter analyze`,
      `flutter test`, `dart run tool/style_score.dart --no-list` and `scripts/tap-report.sh`, and
      `verify-in-app` for the UI
