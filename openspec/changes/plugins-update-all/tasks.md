# Tasks

One PR. The Claude Design canvas was not reachable from the session that wrote
this change, so the brief is `docs/design-briefs/plugins-update-all.md` and the
canvas pass is the owner's step.

## 1. Contract and models

- [x] 1.1 Write failing repository tests against `FakeHermesServer` through the
      real generated client: the auto-update read parses `auto_apply` and
      `check_hours` and treats a body without a boolean as unreadable; 404 is
      unsupported. The PUT sends `{"enabled": true}`, adopts the answer, reports a
      4xx `detail`, and reports a timeout as a lost answer. Update-all sends one
      POST, parses `results`/`skipped`/`current` leniently (unknown status,
      missing lists, rows without a name), and reports a timeout, a 5xx and a
      non-object body as a lost answer, a 404/405 as unsupported, and a 4xx
      `detail` as a refusal. Assert no request carries `profile`.
- [x] 1.2 Implement the models in `lib/src/plugins/plugin_updates.dart` and the
      three repository methods.

## 2. Controller

- [x] 2.1 Write failing `PluginsController` tests: the auto-update read's four
      states; the optimistic switch adopting the answer; a refusal rolling back
      with the server's reason; a lost answer rolling back, reading once and never
      resending; one write at a time. The update-all run: one POST while running,
      a refresh after a done answer, the summary counts, a 4xx refusal without a
      refresh, a lost answer refreshing once and never resending, unsupported
      hiding the action, and the two fixed telemetry names with counts only.
- [x] 2.2 Implement the controller additions.

## 3. Design pass and catalog

- [x] 3.0 Write `docs/design-briefs/plugins-update-all.md` (the canvas pass is
      the owner's step; the brief records the decisions this change follows).
- [x] 3.1 Build `PluginsUpdateSection` in
      `lib/src/plugins/widgets/plugins_update_section.dart` as a plain-model widget
      on `GroupedSection`, `GroupedActionRow`, `GroupedSwitchRow` and `AppBanner`.
- [x] 3.2 Add its Widgetbook use cases in `widgetbook/plugins_use_cases.dart`:
      no updates, updates can be applied, switch off and on, running, partial
      failure with per-plugin rows, lost answer, refusal, auto-update loading and
      load failure, saving, and the largest text size in German. Run
      `flutter test test/widgetbook_test.dart`.

## 4. Screen and copy

- [x] 4.1 Write failing widget tests: the count in the confirmation, Cancel
      sending nothing, Confirm sending one POST with progress, the summary and its
      rows, the switch read/off/on, a refused save rolling back, a lost save, an
      old server hiding both controls, and TalkBack/VoiceOver names.
- [x] 4.2 Add the `@@x-area-plugins` strings to `app_en.arb` and `app_de.arb`
      (ICU plurals for every count) and run `flutter gen-l10n`.
- [x] 4.3 Compose the section in `InstalledTab` above the list, with
      `showConfirmDialog` (Cancel first and default).
- [x] 4.4 Add the workflow test screens (confirm, running, summary with a held
      back and a failed plugin, switch off and on) and look at
      `build/workflow_screenshots/`.

## 5. Docs and checks

- [x] 5.1 Update the Plugins paragraph of `docs/architecture/settings-screens.md`.
- [x] 5.2 Run `openspec validate plugins-update-all --strict`, `dart format
--output=none --set-exit-if-changed .`, `flutter analyze`, the tests named
      above, `dart run tool/style_score.dart --no-list` and the architecture
      ratchet; record the results in the PR's `## Proof`.
- [x] 5.3 Report the roadmap row to the orchestrator (this agent does not edit
      `docs/roadmap.md`).
