# Tasks

One PR, `feat(chat): sandboxed artifact preview`, stacked on `chat-artifact-cards`. Every behaviour
task starts with a failing test.

## 1. Dependency and gate

- [x] 1.1 Add `webview_flutter` pinned to the current release, with a comment naming why it and not
      `flutter_inappwebview`; verify `flutter pub get` and that Android, iOS and macOS still build
- [x] 1.2 Test the platform gate as a pure function: iOS, Android and macOS support preview;
      Windows, Linux and Fuchsia do not (there is no watchOS `TargetPlatform`); widget tests use
      `debugDefaultTargetPlatformOverride` to cover both branches

## 2. Policy

- [x] 2.1 Test and implement the document builder: the policy is the first element — after a doctype
      the document starts with, or prefixed at position 0 — a fragment is prefixed, an SVG is
      wrapped, a `<head>` or doctype in a comment, an attribute or a sample does not move it, and
      the artifact's text is otherwise untouched
- [x] 2.2 Test and implement the policy itself: default-deny, the allowed script/style networks,
      `img-src data:`, `frame-src 'none'`, `form-action 'none'`, `base-uri 'none'`, and the hostile
      shapes (a `<head>` or a doctype in a comment, an attribute or a sample) that must not move it

## 3. Host and viewer

- [ ] 3.1 Add the Widgetbook use cases for the viewer's new states first (loading, rendered,
      "some content may not load", unsupported platform, load error with Source, link bar) in both
      themes at phone and desktop width
- [x] 3.2 Define the preview host interface and test its state machine against a fake: loading →
      ready, main-frame error → failed, teardown; assert no host is created before the Preview tap.
      Try again is driven by the failure test; the refused-link bar is wired but not driven
- [x] 3.3 Implement the real host for Android, iOS and macOS: no bridge, no file access, no
      downloads, `loadHtmlString` with no base URL, `onNavigationRequest` refused with the browser
      offer, and a load timeout that falls back to Source
- [x] 3.4 Show Preview next to Source only where the gate allows it, fall back to Source with the
      reason on failure, and keep the version stepper working across the two views

## 4. Lifetime

- [x] 4.1 Unload the page and clear cookies, cache and local storage on close, App Lock and leaving
      the foreground; the viewer's dispose and its lock/lifecycle paths are wired, and the clears
      run only in the real host — no unit test observes them, and a test drives leaving the foreground and asserts the host is disposed
- [x] 4.2 Record the breadcrumb `artifact.preview_requested` and the log event
      `artifact.preview.failed` with kind and reason only; a test drives a failing fake host and
      asserts both, and that no title or text reaches them

## 5. Docs and finish

- [x] 5.1 Update `docs/architecture/chat.md` with the preview sandbox, the gate, the CSP and the
      teardown rules, and extend `files_preview_kind.dart`'s comment: the artifact preview is the
      one place model-written HTML is rendered, and a server file is never opened that way
- [ ] 5.2 Check the real thing with `verify-in-app` on macOS and an Android device: an artifact with
      an inline chart, one loading an allowed network, and one trying to reach an outside host and
      the Hermes server; record a screenshot of each
- [ ] 5.3 Run `openspec validate chat-artifact-preview --strict`, `dart format`, `flutter analyze`,
      `flutter test`, `dart run tool/style_score.dart --no-list`, `scripts/tap-report.sh`, and
      confirm the five platform builds in CI
