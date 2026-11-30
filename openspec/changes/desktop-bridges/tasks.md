# Tasks

## 1. Desktop session surface

- [x] 1.1 Write failing tests that `session.create` and `session.resume` carry `source: desktop` on macOS, Windows and Linux and `source: hermes_app` on iOS and Android, through the real transport and fake gateway. Then add the platform-aware source helper in `lib/src/api/session_source.dart` and use it in every create, resume, branch and agent-work call.
- [x] 1.2 Write a failing test that a failed or unsupported `desktop` source still leaves chat usable (send and stream on the pinned fake). Then make sure no failure path treats the source as required.
- [x] 1.3 Write failing tests that the hint repository reads and writes the platform's key (`desktop` on macOS, Windows and Linux, `hermes_app` on iOS and Android), that the prompt names it, and that an operator's own `desktop` entry is left alone. Then make the repository's key injectable and platform-aware, and update the prompt copy.

## 2. Window below

- [x] 2.1 Write failing unit tests for `pickWindowBelow`: the nearest overlapping other-process window, own windows skipped, no overlap, only own windows, an empty list, and front-to-back order. Then implement the pure function and the `WindowSnapshot` model in `lib/src/desktop_bridges/window_below.dart`.
- [x] 2.2 Write failing tests for the bridge handler through the fake gateway: a `window.read` for the shown runtime session answers `{value: <json>}` with `window`, `frontmost` and `platform`; a session that is not the shown one answers error `4404`; a registered handler that is not active (background, hidden tab, App Lock) answers `4404`; no handler at all answers `4404`; the window data never reaches the logger or a span. Then implement the handler and the transport gate.
- [x] 2.3 Write a failing test that the shown-session lookup follows the selected thread and is cleared when the chat screen is disposed or the selection changes. Then add `runtimeSessionOf` to the transport and the selected-runtime getter to `ChatController`, and register the handler from `ChatScreen`.

## 3. Native macOS enumeration

- [x] 3.1 Add `WindowBelowBridge` to `macos/Runner/MainFlutterWindow.swift` and register `hermes_app/window_below`: on-screen layer-0 windows front to back with app, title (empty when `CGPreflightScreenCaptureAccess` is false), bounds, id and pid, plus `selfPid` and the withheld-title note; `{error, platform}` on failure.
- [x] 3.2 Write failing tests that a mocked channel answer with no title still produces the note, that the macOS answer maps to the result shape, and that a `MissingPluginException` on Windows or Linux becomes `{error, platform}`. Then implement the channel client and the platform fallback.
- [x] 3.3 Check the real enumeration by hand on this Mac with a window behind the app; record the observed JSON in the PR body. It is not verified on Windows or Linux.

## 4. Theme mode

- [x] 4.1 Write failing tests that `theme.apply` with `mode: dark|light|system` writes through `ThemeController` and answers success, that an accent, a layout or an unknown mode answers a failure and changes nothing, and that a request for another chat answers `4404`. Then implement the handler.

## 5. Other bridges and contract

- [x] 5.1 Write failing tests that `terminal.read`, `preview.read`, `preview.act` and `tour` answer a structured failure for the shown chat and never invent text, and that `theme.pick` and `setup_beat` keep their refusal. Then add the unavailable answers and move the affected methods in `test/gateway/gateway_contract_test.dart` from the refused table to the answered one with their reasons.
- [x] 5.2 Add the `desktop.bridge` span and log event with a test that a window answer carries no app name, title, bounds, id, pid or chat id in any signal, and that a failing logger does not break the answer.

## 6. Documentation and verification

- [x] 6.1 Update `docs/architecture/chat.md` with the desktop surface, the bridge handler and the `4404` rule, and `docs/architecture/macos.md` with the window channel and the Screen Recording preflight rule. Update the `verify-in-app` skill with how to drive a desktop-source session and the `window.read` bridge against a throwaway backend.
- [ ] 6.2 Record one real `window.read` answer against `scripts/dev-backend.sh` with a scripted model that calls `read_window_below`, using the `verify-in-app` rules (never the real `~/.hermes`); note anything a fake could not show.
- [ ] 6.3 Run `dart format .`, `flutter analyze`, the affected tests, `dart run tool/style_score.dart --no-list` and a `verify-in-app` pass on macOS.
