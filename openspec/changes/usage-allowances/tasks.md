# Tasks

Design (owner's step): the Claude Design canvas is not reachable from this session, so the brief is written to `docs/design-briefs/usage-allowances.md` with the states, copy and decisions. Building the canvas is the owner's step; nothing here was checked on a canvas.

One PR, `feat(server-care): show subscription allowances in the usage view`.

## 1. Model and reads

- [x] 1.1 Failing tests, then `lib/src/server_care/usage_allowances.dart`: `UsageAllowance` (label, title, left fraction, reset instant, scope, style) and `UsageAllowances` (kind, plan, gauges, paused reason, credits pay, keep going), parsed leniently from a `billing.state` result. Only `kind: usage_window` yields a plan; a missing `left_fraction` stays null; a gauge without a label is skipped; `paused_reason` and `credits_pay` stay unknown when absent. Tests cover a full window plan, a credits plan, an empty gauge list, a partial gauge, an unknown id, wrong types, and a top-level value that is not an object. Evidence: `test/server_care/usage_allowances_test.dart` (13 parser cases, the used-share rules and the reset-duration rules).
- [x] 1.2 Failing tests, then `lib/src/server_care/usage_allowances_repository.dart` over a `UsageRequest`-shaped function: `billing.state` with `{profile}` (method-not-found is unsupported, a closed socket or a timeout is offline, `ok: false` with `error` is refused with the server's text), and `billing.keep_going_on_credits` with `{profile, enabled}` (applied, `insufficient_scope` needs approval, refused, offline, unsupported). No automatic retry. Evidence: `test/server_care/usage_allowances_repository_test.dart`; a JSON-RPC 401/403 is `unauthorized` so the auth path owns it.
- [x] 1.3 Failing tests, then `UsageAllowancesController`: load, profile change with a generation guard, `hidden` for a credits plan and for an unsupported server, `failed` for a refused or unreachable read, a toggle that only flips the held plan on `ok`, one flip at a time, and telemetry spans `server_care.allowances.fetch` and `.toggle` that carry only outcomes, `enabled` and `hermes.*`. Evidence: `test/server_care/usage_allowances_controller_test.dart` (14 cases, the privacy assertion on both spans).

## 2. Catalog, before the screen

- [x] 2.1 Failing catalog test, then `lib/src/server_care/widgets/usage_allowances.dart`: a `GroupedSection` of allowance rows (title, "62% used", a bar filled with used and coloured by the server's style, "Resets in 5h"), the paused and exhausted-large-model captions, "No allowances reported", the failure row with Try again, and the Keep going switch with its busy caption and error line. Models and callbacks only. Evidence: the widget takes `UsageAllowances`, `failure`/`onRetry`, `keepGoingBusy`/`keepGoingFailure`/`onKeepGoing` and a clock; the page owns the confirmation. `test/server_care/usage_allowances_widget_test.dart` pins the row states the change exists for: "Not reported" with no bar, "Reset time not reported", "Reset time passed" versus "Resets soon", both pause sentences, the localised unit forms in English and German, and the screen-reader sentence.
- [x] 2.2 Widgetbook use cases (`widgetbook/server_care_usage_use_cases.dart`): a plan with three allowances, one nearly used and one used up, the large-model row exhausted with and without credits, a paused plan, no gauges, a failed read, the switch off/on/busy/refused, a partial gauge, largest text, German, phone and desktop width and the Mac. `flutter test test/widgetbook_test.dart -j 1 --name 'UsageAllowances'` passes (60 boards; the environment's locale addon covers German, as the other server-care components do).
- [x] 2.3 Strings in `lib/l10n/arb/app_en.arb` and `app_de.arb` under `@@x-area-server_care`, then `flutter gen-l10n`.

## 3. Screen

- [x] 3.1 Failing tests, then wire the section into `UsagePage` above the totals card, read the page's profile, reload it with the chart's refresh and the page's profile switch, and ask for confirmation before a switch flip (`showConfirmDialog`, Cancel default). Evidence: `test/server_care/usage_page_test.dart` (7 cases: the three rows, the credits/large-model captions, no gateway, the confirmation and both refusals, the failure row with Try again, the profile follow, Refresh).
- [x] 3.2 Provide the shell's gateway as `GatewayRequester` in `AppShell` and carry it to the Server screen's pushed routes (`showServerScreen`, `_carry`, `_open`); add `billing.state` and `billing.keep_going_on_credits` to `calledMethods` in `test/gateway/gateway_contract_test.dart`. Evidence: `gatewayRequesterOf` in `server_care_scope.dart`; `test/gateway/gateway_contract_test.dart` passes.
- [x] 3.3 Workflow test in `test/workflows/server_care_workflow_test.dart` with a fake gateway: the allowances beside the chart, the confirmation and the switch, one failure; look at `build/workflow_screenshots/`. Evidence: `server-care-phone/05-usage.png`, `server-care-ipad-wide/01-usage-default.png`, `server-care-allowances/02-keep-going-question.png` and `03-keep-going-on.png` read; nothing wrong found.
- [x] 3.4 Update `docs/architecture/app-shell.md` (the gateway requester the shell provides, the allowance section and its profile rule).

## 4. Verify

- [x] 4.1 `dart format --output=none --set-exit-if-changed .`, `flutter analyze`, `dart run tool/style_score.dart --no-list` (no regression), the touched test files and every test that names a changed string or symbol. Evidence: analyze clean; tests listed in the PR's Proof.
- [x] 4.2 `npx --yes @fission-ai/openspec@2.1.1 validate usage-allowances --strict` answers "Change 'usage-allowances' is valid".
- [x] 4.3 Review fixes: the four states above had no test and four revert-the-fix mutations survived; they now fail (see the PR's Proof). Also: a passed instant says "Reset time passed"; the reset units are ARB keys; the read uses `requestKeepingConnection` with its own 20 s deadline; a scope refusal is read from `error` or `code`; the duplicate "<1%" key reuses `serverCareUsageShareLessThanOne`; the screen-reader label takes the phrase ("Not reported", not "Not reported used"); the contract-test entry and the architecture line were tidied.
- [x] 4.4 Second review: a lost write said "Couldn't change it"; `offline`/`unreadable` now say the setting may have changed and to refresh, and the widget test fails on the old wording. A refused read no longer draws a machine code; the design brief records "Reset time passed" and the unconfirmed copy; the dead `data.code` fallback is gone.

- [x] 4.5 Third review: a read in flight could revert an acknowledged change (an accepted toggle now advances the read generation, with a test that fails without it); an absent `credits_pay` says the outcome is not reported; the machine-code guard covers any whitespace-free token; the design brief lists all four switch errors; the architecture note records the lost-write and stale-read rules; the proposal's span outcomes name what is emitted.

## Not verified

The gateway payloads were verified against the pinned OpenRPC contract and the Hermes source at `a428f53`, not against a live usage-window account: no paid plan was read. The switch's confirmation and the whole page were checked in workflow tests with a fake socket, not against a real gateway; the German copy is a draft for the owner.
