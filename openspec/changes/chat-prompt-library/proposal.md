# Proposal

## Why

People type the same prompts again and again: a review checklist, a house style, a bug report template. The chat has no place to keep them, so the text is retyped or copied from another app. A small on-device library solves it without a server round trip and without a new dependency.

## What Changes

- A **Prompt library**, opened from a composer action in the chat: a sheet on phones, a dialog on the Mac and wide windows.
- Prompts are saved on the device in the app's existing preferences store. Each has a title, a body, a created time and an updated time. There is no server route and nothing leaves the device.
- Caps: at most 200 prompts, at most 20,000 characters per body, at most 120 characters per title. A save beyond a cap is refused with a localized message and changes nothing.
- The list shows title, a one-line preview and when the prompt was last updated; a search field appears above eight rows (or while searching).
- Tapping a prompt **inserts it into the composer** at the cursor, with a blank line between it and the text already there, and closes the sheet. It never sends, and it puts the prompt at the selection (replacing a selection) without clearing the rest of the draft.
- The current composer text can be saved as a new prompt from the sheet; its title comes from the first line and can be changed in the editor.
- An editor page creates, renames and edits prompts. Delete asks first (Cancel is the default).
- App Lock closes the sheet and the editor; nothing about a prompt goes to notifications, the surface snapshot or logs.
- The strings are written in English and German (`chatPromptLibrary*`), and the widgets are in the Widgetbook catalog first.

Non-goals (deliberately not in this change):

- Syncing prompts between devices, profiles or servers, or sharing them. Storage is local to the installation.
- Variables, placeholders, folders, tags or reordering. The list is newest-updated first.
- Sending a prompt directly from the library, attachments, or slash-command awareness.
- Import and export of the library.
- Coupling anything to the watch.
- A new package: the store uses `shared_preferences` through the app's existing pattern.

## Capabilities

### New Capabilities

- `chat-prompt-library`: saving, finding, editing, deleting and inserting prompts from the chat composer, all on the device.

### Modified Capabilities

None. The composer gains one action; no existing requirement changes.

## Impact

- Code: `lib/src/chat/prompt_library/` (store, model, insertion, sheet, widgets), `lib/src/chat/widgets/chat_composer.dart`, `lib/src/chat/widgets/chat_composer_builder.dart`, `lib/src/chat/widgets/chat_thread_view.dart`, `lib/src/chat/chat_thread_bindings.dart`, `lib/src/chat/chat_screen*.dart`, both ARB files, Widgetbook.
- Dependencies: none.
- Backend: none. No route is called and no server version is required.
- Security and privacy: prompt text is user content kept in the device's preferences under a key made from a digest of the server and the signed-in account (`PromptLibraryScope`). Another account on the same device reads an empty library; an explicit sign-out or a change of server or account deletes that scope's prompts. It is never logged, never put in a span, a breadcrumb, a notification or the surface snapshot, and it never leaves the device. Secure storage is not used: a prompt is not a credential, and the preferences store is the app's existing place for user settings. App Lock closes the sheet and editor because the app switcher's snapshot and a locked screen must not show prompt text.
- Observability: breadcrumb `chat.prompt_library.opened` with `source` (`composer`) and `count` bucket; log event `chat.prompt_library.saved` with `outcome` (`saved` | `full` | `titleTooLong` | `bodyTooLong` | `titleEmpty` | `bodyEmpty` | `missing` | `notStored`) and `created` (a flag); `chat.prompt_library.deleted` with `outcome` (`deleted` | `missing` | `failed`) only. No title, body, id, count or profile. Nothing about insert (it is a local edit and needs no signal).
