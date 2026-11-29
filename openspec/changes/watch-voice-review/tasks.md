## 1. Native fixtures

- [ ] 1.1 Add deterministic native DemoClient or SwiftUI preview fixtures for the spec scenarios, old payloads, long content, maximum text size, and VoiceOver before screen wiring. SwiftUI screens cannot be hosted directly in Widgetbook; add Flutter Widgetbook cases first only if this change adds a Flutter widget.

## 2. Behavior

- [x] 2.1 Write failing Swift tests for review, editing, empty speech, explicit fast-send, automatic-stop review, discard, and late transcription. Then separate transcription/draft/send state and add elapsed recording and preference controls.
- [ ] 2.2 Start with failing accessibility/presentation tests where portable, then implement meaningful control labels, non-color status, stable focus, and scrollable large-text content; verify native-only behavior on device.
- [x] 2.3 Start with a failing diagnostic test, then preserve content-free operation/result diagnostics and add new operation allowlist values when applicable. Confirm telemetry exceptions cannot affect replies. No extra UI logs, spans, or breadcrumbs are proposed.

## 3. Compatibility and delivery

- [x] 3.1 Start with failing old-peer and auth-reset regression tests, then implement optional-field fallback and sensitive-state reset. Use the real generated REST client with FakeHermesServer for affected HTTP behavior; use the existing gateway test server for RPC behavior. No new REST route is planned, so no OpenAPI regeneration is required. If implementation changes a REST route or schema, update the spec and regenerate the client in cedricziel/dart-hermes-api, then bump the `hermes_api` dependency here rather than hand-editing generated code.
- [x] 3.2 Review project verify-in-app guidance in .agents/skills and any existing .claude/skills mirror; update only guidance made stale and link the shared native watch lifecycle verification. Add a narrow project skill only if the implemented workflow needs repeatable instructions not already covered.
- [ ] 3.3 Verify with dart format, flutter analyze, flutter test, and swift test --package-path ios/HermesWatch. Run the isolated verify-in-app loop for affected relay/UI behavior and the native watch lifecycle checklist for supported sizes, large text, VoiceOver, offline recovery, and late results. Run openspec validate watch-voice-review --strict. Keep one reviewable PR near 500 lines using feat(watch) or fix(watch), splitting an implementation that exceeds that bound before broadening scope.

## Implementation evidence

Merged to main in PR #708 (`feat(watch): review voice transcripts before sending`). It includes reviewed transcript state, optional manual fast-send, duration-boundary classification, and regression tests for discard ownership and late transcription. Native recording and accessibility acceptance have not run.

Checked implementation tasks describe source and authored regression coverage. They do not
mean that a native acceptance check has passed. Combined verification tasks remain open
until their specified evidence is available. Tasks 1.1 (native fixtures), 2.2 (accessibility
on device) and 3.3 (device and native verification) stay open. Native visual, VoiceOver,
gesture, microphone, and paired lifecycle checks have not run. The user excluded watch
simulators, and local native builds remain paused to limit host load.

The shared watch verification procedure now documents this change's portable
regressions and native acceptance cases. The existing `.claude` procedure links
to it, and the `.agents` forwarding entry remains intact. This documentation
update does not establish that any native acceptance case passed.
