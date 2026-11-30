# Proposal

## Why

The chat screen can take back only the last prompt, so fixing a typo or an instruction three turns back means losing the whole conversation or copying it by hand. Branching can copy a chat only from a finished reply, and once a branch exists the app has no way to see the other chats that came from the same original.

Hermes does not offer branch-at-message: `session.branch` forks the live session at its current head and `session.branch_stored` copies the whole stored session. The only supported way to reach an earlier point is repeated `session.undo` on an idle session. This change builds the deepest behaviour the backend actually supports and records the limit rather than faking it.

## What Changes

- **Edit any prompt, not just the last.** Every prompt of an open chat gets an Edit action. Editing a prompt that is not the last one takes back the turns after it, then its own turn, with one `session.undo` per turn, after a confirmation that names how many turns are dropped (count only, never their text) and says that files are not restored. Then the prompt's text goes into the composer; nothing is sent.
- The edit is refused, before any undo, while a reply runs, a durable queue holds prompts, a turn action is held because the server may still run a turn, a checkpoint restore or a folder move holds the chat, the chat is not a remote chat bound to the gateway, or the server cannot undo. A refusal in the middle of the sequence stops the sequence and is reported as the existing turn problem (busy, rejected or unreachable); the app never undoes past the chosen prompt and never claims success for a partial undo.
- The existing last-prompt Edit keeps its place in the reply action bar, its guards and its "This Hermes server can't edit prompts" wording.
- **Branch family sheet.** A branched chat's thread menu gains "Branches", a sheet listing the chats the app can prove belong to the same family: the original (when it is in the loaded list) and every loaded sibling whose session row names the same `_branched_from`, with the open chat marked. Choosing a row opens that chat. The app does not store a private mapping and does not invent an ordinal: the session rows expose a parent id, not a branch number or a complete family, so "Branch N of M" is not shown and the sheet names only loaded chats.
- **Retry with model is not built.** Branching and sending cannot be made exactly-once together: a lost branch answer must not be resent (the branch key would make Hermes return the same copy, but the app cannot know whether the send that follows already happened), and `prompt.submit` is never resent by the app. Sending into a branch whose answer was lost would either duplicate the branch or send twice, so this change leaves it out.

## Non-goals

- No branch-at-message, no server-side branch point, no new gateway method.
- No private local index of branches, no stored sibling lists, no "Branch N of M" when the server cannot prove it.
- No undo of a prompt while the server may still be running its turn.
- No restoration of attachments, files or slash commands: an edited prompt is text only.
- No change to the branch action itself (it still branches at the current head) and no change to Retry.

## Security and privacy impact

None beyond existing chat content. The confirmation carries a count only, never prompt text. The branch sheet shows titles of chats already in the loaded list, which the sidebar already shows; no title, id or parent id reaches a breadcrumb, span, log, notification, snapshot or the watch. Nothing is stored on the device.

## Observability

- Breadcrumb `chat.prompt.edit` with `outcome` (`prefilled`, `refused`, `unsupported`, `partial`) and `dropped` (a count bucket) when an earlier prompt is edited: a user step that explains a later crash. No text, title, id or profile.
- Breadcrumb `chat.branch_family.open` with `rows` (a count bucket) when the sheet opens: shows whether the feature is used without naming a chat.
- No span and no log event: both actions are local UI steps plus existing gateway calls, whose transport telemetry already exists.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `chat`: adds a requirement for editing any prompt, including the guards, the repeated undo, the confirmation and the refusal reporting.
- `chat-branch-header`: adds a requirement for the branch family sheet and records what the session rows do not expose.

## Impact

- `lib/src/chat/chat_controller_commands.dart`, `chat_controller.dart` (public API and guards), `chat_thread_bindings.dart`, `widgets/chat_builders.dart`, a new prompt action widget, `chat_screen*` for the confirmation.
- `lib/src/chat/chat_models.dart` or a small branch-family model, `chat_controller.dart` (family lookup), a new branch family sheet widget, `widgets/thread_actions_menu.dart`, `chat_header.dart`, `mac_chat_toolbar.dart`, `chat_screen_layout.dart`.
- ARB files `lib/l10n/arb/app_en.arb` and `app_de.arb`, the Widgetbook catalog, and tests under `test/chat/`.
- No new dependency, no native change, no REST route and no gateway method.
