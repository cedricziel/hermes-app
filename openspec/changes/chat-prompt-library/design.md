# Design

## Platforms

iOS, iPadOS, Android, macOS, Windows and Linux, in the one Flutter UI. No native entitlement, manifest or Xcode change. The watch is not involved; nothing is coupled to its lock.

## Storage

`PromptLibraryStore` is a plain `ChangeNotifier` (with `SafeNotifier`, like other preference-backed stores) over `SharedPreferencesAsync`, the app's existing preferences mechanism. No new package and no secure storage: a prompt is user content, not a credential.

- One key per server and account: `hermes.prompt_library.<sha256(serverKey, accountKey)>`, holding a JSON list of objects `{id, title, body, createdAt, updatedAt}` with ISO-8601 times. The server address and the owner key are never written as they are; the name is a digest of both, so it names neither.
- Scope: `PromptLibraryScope(serverKey: auth.baseUrl, accountKey: windowSessionOwnerKey(auth))`, the same owner key the queued prompts and conversation windows use (server, user, organization and provider, hashed). No store exists until both are known, so nothing is read or written unnamed. Another account on the same server, or the same account on another server, reads a different, empty key: another person signing in on the device never sees the previous person's prompts.
- Deletion: `ChatScreen` watches the auth owner through one bound listener. An explicit sign-out (`signedOut` without `sessionExpired`) and a change of server or account delete that scope's stored prompts (`PromptLibraryStore.clearStored`): the store marks itself deleted, waits for a save still in flight, and only then removes the key, so a write that was in flight cannot put the plaintext list back after the delete. A session expiry keeps the prompts (the auth owner becomes unknown while protected requests are closed, so the scope listener does nothing then), since the scope still isolates them and the same person gets them back. The delete is fire-and-forget and its failure reaches the crash reporter; nothing else can be done at sign-out. The listener is an instance method so the same reference is removed when the screen is disposed.
- Reads are lenient: a value that is not a JSON list, a row that is not an object, a row with a missing or blank id, title or body, and a row whose times do not parse are skipped, never thrown. Unreadable preferences go through `reportUnreadablePrefs` with the fixed name "the saved prompt library", and the library reads as empty.
- Writes are serialized through one future chain, as `ThreadListPreferences` does, so two quick saves cannot interleave. A failed write (including a failed delete) rolls the in-memory change back and returns `PromptSaveResult.notStored` / false, which the editor words ("Couldn't save this prompt.") with the text kept; the failure also reaches `reportChatBug`. Nothing is reported as saved when it was not stored.
- The store is created by `ChatScreen` for the life of that screen and loads on first use. Only the main window's composer opens the library; a conversation window and the quick panel have no action and no store.

## Model and caps

`SavedPrompt` is immutable: `id` (a UUID-free local id: milliseconds plus a counter, or `DateTime.now().microsecondsSinceEpoch` in base 36 plus a random suffix), `title`, `body`, `createdAt`, `updatedAt`.

Caps are constants on the model: `kMaxPrompts = 200`, `kMaxPromptBodyLength = 20000`, `kMaxPromptTitleLength = 120`, and the two lengths count characters, meaning grapheme clusters (`package:characters`), so a flag emoji is one character and an auto title never cuts one in half. A write returns a `PromptSaveResult` enum (`saved`, `full`, `titleTooLong`, `bodyTooLong`, `titleEmpty`, `bodyEmpty`, `missing`, `notStored`), and the widget turns the kind into a localized sentence. The store never truncates: a refused save changes nothing.

## Insertion

`insertPrompt(TextEditingValue draft, String prompt)` is a pure function:

- An empty draft becomes the prompt, cursor at its end.
- Otherwise the prompt goes in at the selection (a collapsed caret or a replacing selection), with `\n\n` between it and any text directly before it (one `\n` is topped up to a blank line) and `\n\n` after it when text follows in the draft. Existing text is never removed.
- The function returns a new `TextEditingValue`, so the composer keeps its undo history and its scroll.

`PromptLibrarySheet.onInsert` sets `composerController.value` and pops. It has no send callback at all, so "never sends" is structural, not a check.

## UI

Catalog first: `PromptLibraryView` (list, search, empty) and `PromptLibraryEditor` (title, body, save/delete) are plain-model widgets with callbacks and no store, in `lib/src/chat/prompt_library/widgets/`, with use cases in `widgetbook/chat_prompt_library_use_cases.dart`.

The sheet (`showPromptLibrary`) is a `showAdaptiveSheet`: a bottom sheet on phones, a dialog on the Mac and from 900 pt of window width (700 on an iPad), mirroring the folder picker (`lib/src/workspaces/ui/workspace_picker_sheet.dart`): a `SettingsScaffold` with a Cancel/close leading control, title "Prompt library", a count subtitle, an add action and a More-free body with a nested `Navigator` for the editor page. The editor is a page of that nested navigator, not a second route on the root navigator, so one close takes both down and App Lock has one thing to close.

Rows use `GroupedRow`: title, one-line subtitle (the body's first line, whitespace run together, cut with the row's own ellipsis), and a muted value with the updated time through `relativeTimeLabel`. The whole row is the Insert control (its merged semantics name is its title, preview and updated time), so the primary action is one tap; a trailing `NamedPopupMenuButton` (its own control, named "Actions for <title>") offers Edit and Delete. This avoids a row that inserts and a row that edits fighting for the same tap.

The bar's add action opens the editor for a new prompt. When the sheet was opened with a non-empty draft, the bar also offers "Save current text", which opens the editor prefilled with the auto title (the first line, whitespace run together, cut to 120) and the draft body. Saving it never changes the draft.

Search appears when there are more than eight rows or a query is present, as the folder picker does, through `SettingsSearch`.

Delete is `showDestructiveConfirm` (Cancel is the default, the destructive label is plain). The editor's Delete row is below the fields and is the only destructive control; the bar's Save stays the primary action.

## App Lock

`showPromptLibrary` takes the `AppLockController` (optional, for tests and the quick panel). The sheet listens; when `covered` becomes true it cancels nothing and closes its own route (`dismissRoute`), which also takes the editor and an open delete question down. No prompt text lives in a notification or the surface snapshot because nothing in the library path touches `NotificationService` or `SurfaceSnapshotStore`; the store test pins that its log events carry outcomes only. The sheet and the editor are removed from the tree, so no prompt text survives in a widget App Lock left mounted. The store keeps the user's list in memory for the life of the chat screen, as the screen keeps its other state.

## Accessibility and text size

- Row semantics: one merged node named "Insert <title>, <updated time>"; the trailing menu is its own control with the label "More actions for <title>".
- Targets: 44 pt iOS, 48 dp Material, 28 pt Mac, from the shared widgets (`GroupedRow`, `NamedIconButton`).
- Text scale is never capped. The editor is a scroll view, the sheet a bounded page; both are checked at 320 pt width and 2x text in the catalog and in a widget test.

## Observability

- Breadcrumb `chat.prompt_library.opened` with `source: composer` and a `count` bucket (`0`, `1-5`, `6-20`, `20+`), because it explains a later crash path without naming a prompt.
- Log event `chat.prompt_library.saved` with `outcome` and `created`; `chat.prompt_library.deleted` with `outcome`.
- No span: nothing crosses a boundary or takes time worth a trace. No attribute, message or log line carries a title, body, id, profile or server address.

## Decisions

- **On-device only, scoped to the account.** There is no server route, no profile scope and no new package. Prompts follow the server and the signed-in account (not the profile), are unreadable to another account on the device, and are deleted on an explicit sign-out or a server/account change. A prompt deliberately does not outlive either.
- **Insert appends.** A library tap is an edit to the draft, never a send. This keeps the existing send gate (model readiness, queue, restore holds) meaningful.
- **Tap inserts, the menu edits.** The primary action is named in the spec, so it gets the row's main tap.
- **No variables or ordering.** Newest-updated first is enough for the first version; the editor's updated time tells the user when it last changed.
- **Known limits.** Only the main window offers the library; a conversation window and the quick panel have no composer action in this change. A session expiry keeps the scoped prompts (they stay isolated until the same account signs in again). A sign-out loses the prompts on purpose.
