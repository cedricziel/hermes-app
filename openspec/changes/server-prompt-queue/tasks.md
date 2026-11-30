# Tasks

Five stacked PRs on `docs/server-side-queue-proposal`, each under about 500 changed lines. Every behaviour task starts with a failing test that names the behaviour; a test that cannot fail when the behaviour breaks is not evidence.

## 1. PR 1 - `docs(openspec): propose the gateway prompt queue`

- [x] 1.1 Write this change: proposal, design, the `chat` and `durable-prompt-store` deltas and these tasks. No code, no sync into `openspec/specs/`, no archive.
- [x] 1.2 Validate it: `npx --yes @fission-ai/openspec@2.1.1 validate server-prompt-queue --strict`, and fix what it flags.

## 2. PR 2 - `feat(chat): admit prompts through the gateway queue`

Controller and transport only; the screen keeps drawing whatever the controller reports, and the local queue is still wired until PR 4.

- [ ] 2.1 Record the real shapes against a throwaway gateway (`scripts/dev-backend.sh start`, never the real `~/.hermes`): a submit that starts at once, a submit that queues behind a running turn, `prompt.receipt` for both, `prompt.cancel` of a queued admission, `prompt.replace_queued`, `prompt.steer_queued` while a turn runs, `prompt.resolve_unknown` after killing the owner, a `queue_full` refusal, and the session snapshot's `pending` list. Add the answers to `test/fixtures/gateway_queue/` with the revision and a `README.md`, and to `test/real_backend_contract_test.dart` behind `HERMES_DEV_URL` (skips without it). Evidence: the fixture files, the contract test group, and the recorded `outcome` vocabulary of `AdmissionStatus`.
- [ ] 2.2 Write failing tests against `FakeHermesServer`/`fake_chat_transport.dart`, then implement the admission submit in `ChatTransport.send` and `hermes_gateway_transport_sending.dart`: `submission_id` per attempt and `input_id` per prompt, `queued` while the chat's reply is pending, the `AdmissionStatus` read into a `PromptAdmission` model (`admissionId`, `sequence`, `status`, `outcome`, `executionGeneration`, `inputId`), and the legacy `queued`/`streaming`/`steered`/`redirected` statuses mapped onto it. Remove the `queued` parameter from `ChatTransport.send` and every `queued:`-driven local send. Tests: one submit per send; `queued` set only while replying; a receipt without `admission_id` fails the send; a refusal keeps the draft and reports its code.
- [ ] 2.3 Write failing tests, then read the queue from the session snapshot: parse `pending` into the chat's admission list (ordered by `sequence`), read it when a chat is opened or resumed, on reconnect, when the app comes to the front and after each admission call. No timer. Tests: order; another client's admission appears at the next read; an empty list draws nothing; a snapshot without `pending` yields no rows and no local fallback.
- [ ] 2.4 Write failing tests, then the controls: `prompt.cancel`, `prompt.replace_queued` (fresh `submission_id`), `prompt.steer_queued` (only while a turn runs), `prompt.resolve_unknown` (with `execution_generation`), `prompt.receipt` for one admission. One call per action, disabled while in flight, refusals read by `code` (`admission_started`, `queue_full`, `steer_unavailable`, `session_idle`, `unsupported_control`, `not_found`) and reported without a second call. Tests: each control sends once; each refusal maps to its message and leaves the row.
- [ ] 2.5 Write failing tests, then delete the pause: `_Hold`, `_finishTurnHold`, `_turnEnded`'s hold branch, `_queueTurnReady`, `_awaitSettle`, `_settle`, `_settleTimers` and the stop path's hold transitions go; `_turnEnded` keeps only what the reply needs. Tests: a failed reply leaves the admissions queued; a stop leaves them queued; the failure note stays with its reply; no timer is created.
- [ ] 2.6 Write failing tests, then replace every consumer of the local queue with the server's pending admissions: `queuedIn`, `queuePaused` (removed), `queueBusy`, the composer hint, the branch prompt count, the workspace-move and full-restore guards, and `submitVoiceTurn`'s refusals (`queuePaused`/`busy` become "the chat has pending admissions"). Tests: each guard refuses on a pending admission and allows with none.
- [ ] 2.7 Add the observability the proposal names, with a privacy test that plants a marker in the text, the admission id and the profile and searches every span, event, breadcrumb and log: span `chat.queue.control` (`op`, `outcome`, refusal `code`, `hermes.*`), event `chat.queue.admission`, breadcrumbs `chat.queue.steer|remove|edit|resolve_unknown`. No text, title, profile, address, admission id or session id.
- [ ] 2.8 Update `docs/architecture/chat.md` and `docs/architecture/gateway.md` for the admission submit, the snapshot read and the removed pause. Then `/simplify`, `dart format --output=none --set-exit-if-changed .`, `flutter analyze`, and every test file that names a symbol this PR changes (including `test/gateway/gateway_contract_test.dart`).

## 3. PR 3 - `feat(chat): queue rows and admission controls`

Design pass first: record `docs/design-briefs/chat-server-queue.md` and its canvas (`design-pass` skill) for the queue rows, the three controls, the steering and unknown states and the App Lock cover.

- [ ] 3.1 Build the queue row and the queue area as Widgetbook use cases first (`component-catalog` skill): `widgetbook/queue_use_cases.dart` with one row in each state (queued with controls, queued without controls, steering, unknown, in-flight control, refusal) and the area with none, one and several; both themes, phone and desktop, largest text, German, App Lock covered. Plain models and callbacks, no controller. `test/widgetbook_test.dart` builds them.
- [ ] 3.2 Add every string to `lib/l10n/arb/app_en.arb` and `app_de.arb` under `@@x-area-chat`, run `flutter gen-l10n`: "Queue a message…", Remove, Edit…, Steer now, Acknowledge, the unknown line and the refusal messages. Read them with `context.l10n`.
- [ ] 3.3 Wire the rows into `buildChatComposer` above the card, replacing the local queue rows, and delete `widgetbook/queue_recovery_use_cases.dart`. Workflow test (`test/workflows/`) on phone and desktop, light and dark: send while streaming, the row appears, it moves into the transcript when started, Remove, Steer now, an unknown row, a refusal. Look at the screenshots (`workflow-screenshots` skill).
- [ ] 3.4 Update `docs/architecture/chat.md` for the rows and the controls. Then `/simplify`, `dart format`, `flutter analyze`, `flutter test test/widgetbook_test.dart`, and every test that names a string, ARB key or widget this PR changes.

## 4. PR 4 - `refactor(chat): delete the local prompt store`

- [ ] 4.1 Write the failing tests first: nothing under `lib/` imports `queue_storage`, and a search for `_Hold`, `_drainQueue`, `_awaitSettle` and `_ProtectedQueuedSend` finds nothing (an `arch.*` guard in `test/architecture/`, naming the admission methods as the replacement); and the app starts normally with a prompt store directory left by an earlier version, shows no queue row from it, submits nothing from it and says nothing about it (no drain, no migration, no notice).
- [ ] 4.2 Delete `lib/src/chat/queue_storage/`, the rest of `chat_controller_queues.dart` that only served it, and the dead parts of `chat_controller_requests.dart`; drop `queueStore` from `ChatController` and its callers (`chat_screen.dart`, `main.dart`, headless runtime, `reaction_queue_test.dart`, `voice_turn_controller_test.dart`).
- [ ] 4.3 Delete the tests that only tested the store (`test/chat/queue_storage/*`, `test/chat/durable_queue_recovery_test.dart`) and the `chat/queue_storage` area prefix in `test/l10n/arb_layout_test.dart`; keep and re-point every test that names a behaviour the change keeps.
- [ ] 4.4 Remove the `durable-prompt-store` capability at archive time only: the delta removes all five requirements, so `openspec/specs/durable-prompt-store/` has nothing left. Note it in the archive report; do not delete the directory before the owner archives. A store left on disk needs no cleanup code: nothing reads it, and deleting it is not part of this change.
- [ ] 4.5 Update `CLAUDE.md` (the Chat line's "durable queues" and any store mention), `docs/architecture/chat.md` and `docs/architecture/gateway.md`; check `.claude/skills/` for a skill that names the store or the pause and fix it. Then `/simplify`, `dart format`, `flutter analyze`, `flutter test`, and `scripts/verify.sh all` against a throwaway gateway.

## 5. PR 5 - spec sync and archive

- [ ] 5.1 Sync the deltas into `openspec/specs/` and archive the change, **only when the owner says so**. Record the removed `durable-prompt-store` capability in the archive report.

## Not verified on a device

Nothing in this change needs a device: it is Dart and JSON-RPC only. The real-gateway shapes of task 2.1 are the one thing that must be recorded before the controller layer relies on them.
