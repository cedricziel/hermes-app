# Tasks

## 1. Catalog first

- [x] 1.1 Add a `PromptActions` use case (edit available, edit unavailable, 320 pt and 2x text) and a `BranchFamilySheet` use case (original and branches, only branches, empty) to the Widgetbook; `flutter test test/widgetbook_test.dart -j 1 --name '^(Chat / PromptActions|Branched chat / BranchFamilySheet) '` builds every state in both themes.
- [x] 1.2 Add the en and de ARB keys for both widgets and the confirmation; `flutter gen-l10n` succeeds and no hard-coded English is left in the widgets.

## 2. Editing any prompt

- [x] 2.1 Add a failing controller test: `promptEditPlan` is null while replying, with a durable queue, with a held turn, with a checkpoint or move hold, for a local chat, for a slash prompt and for an empty prompt; then implement the plan and guard, and `flutter test test/chat/edit_prompt_test.dart` passes.
- [x] 2.2 Add a failing fake-transport test: editing a prompt with three later turns sends three `session.undo` calls for them and one for the prompt itself, pre-fills the target's text, sends no `prompt.submit`, and never undoes more than that; implement the loop and make it pass.
- [x] 2.3 Add a failing test that a refusal (4009, a closed socket, a `removed: 0`) stops the loop, reports the existing turn problem kind, and puts no text in the composer; implement the stop and make it pass.
- [x] 2.4 Add a failing test that a gateway without `session.undo` keeps the "can't edit prompts" wording and changes nothing; make it pass and confirm the last-prompt `editLastPrompt` tests still pass.
- [x] 2.5 Wire `PromptActions` under user prompts through `ChatThreadView.onEditPrompt` and `boundChatThreadView`, with the confirmation only when later turns are dropped; a widget test pins that the last prompt and the reply bar both still work and that the confirmation names the count.

## 3. Branch family

- [x] 3.1 Add a failing test for `branchFamilyOf`: a branch lists its loaded original and loaded siblings, an original lists its loaded children, a chat with no provable family returns null, and no ordinal is exposed; implement the model and lookup and make it pass.
- [x] 3.2 Add the `Branches` entry to `ThreadActionsButton` and `macThreadMenuItems` only when a family offer is passed, and open `BranchFamilySheet` from `ChatScreen`; a widget test pins that the entry is absent without a family and opens the sheet with a family.
- [x] 3.3 Add a test that choosing a row opens that chat and sends no branch or prompt request; make it pass.
- [x] 3.4 Record the backend limit (no branch-at-message, no ordinal, loaded rows only) in `docs/architecture/chat.md` and `docs/architecture/gateway.md` where the branch and undo behaviour is described.

## 4. Observability and verification

- [x] 4.1 Add the breadcrumbs `chat.prompt.edit` (`outcome`, `dropped` bucket) and `chat.branch_family.open` (`rows` bucket) with a test that they carry no text, title, id or profile; make it pass.
- [x] 4.2 Run `dart format --output=none --set-exit-if-changed .`, `flutter analyze`, the touched test files, `flutter test test/architecture`, and every test that names a changed ARB key or public symbol; all pass.
- [x] 4.3 Revert the fix for two behaviours (the undo count and the family-null case) and watch the new tests fail; restore and re-run them.

## Workflow follow-up

- Run the OpenSpec validation: `npx --yes @fission-ai/openspec@2.1.1 validate chat-branch-depth --strict`.
- Archive the change after the project's review requirements are satisfied.
