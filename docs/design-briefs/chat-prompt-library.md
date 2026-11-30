# Design brief: Prompt library

Change: `openspec/changes/chat-prompt-library/`. Its `design.md` holds the
storage, insertion and observability facts; this brief records the visual and
copy pass and the decisions the catalog work follows.

## Design (done): brief recorded, canvas not rendered in this session

The design pass was worked through against the Hermes App design system as it
is recorded in the merged briefs (Server care, Tools, Skill curator) and the
shared widgets in `lib/src/widgets/`. A Claude Design canvas was not created
in this session: the artifact tools were not available where the work ran. The
decisions below are therefore the pass's output, and the first PR that adds a
screen should open the canvas from this brief and correct it if the canvas
disagrees.

## Who and why

The person who chats with Hermes on their phone or laptop and retypes the same
instructions: a review checklist, a house style, a bug report shape. They want
the text back in one tap without leaving the chat, and they do not want it
uploaded anywhere.

The composer is where they are when they want it, so the only new entry point
is one control there. The library itself is a sheet, not a destination: it
opens over the chat, puts text into the draft and closes. It is never a tab and
never a second place to write messages.

## States

Prompt library (sheet, or dialog on the Mac and wide windows):

- empty: "No saved prompts", "Save a prompt from the composer, or add one here.",
  an "Add a prompt" button, no search field;
- a few rows (one to eight): no search;
- nine or more rows: search above the list;
- search with matches;
- search with no matches: "No prompts match", "Try another word.", "Clear search";
- the bar with the add action, and with "Save current text" when the draft is
  not blank;
- the row's menu open (Edit, Delete);
- German, dark, 2x text, 320 pt wide.

Editor (a page inside the same sheet/dialog):

- new prompt, empty fields;
- new prompt prefilled from the draft, title from the first line;
- editing an existing prompt, with "Added …" and "Updated …" lines;
- each error: empty title, empty body, title too long, body too long, library
  full, prompt deleted meanwhile, save failed;
- Delete row below the fields;
- German, dark, 2x text, 320 pt wide.

Delete confirmation: the shared destructive question, Cancel first and the
default, Delete destructive and never filled. On Material two text buttons,
Cancel first.

## Layout

- **iPhone / Android phone.** A bottom sheet at 94% of the window height (the
  folder picker's height), `SettingsScaffold` chrome: Cancel or close leading,
  "Prompt library" title, the count as subtitle, the add buttons in the bar.
  Rows are `GroupedRow`s in one `GroupedSection`, newest-updated first. The
  editor is pushed inside the sheet's own navigator, so one close takes it
  down.
- **iPad, wide Android, Windows, Linux, Mac.** The same content in a dialog
  (a centred 520 pt dialog from 900 pt of window width, 700 on an iPad, the Mac's dialog
  always), 640 pt tall at most. The Mac bar has no Cancel, so the dialog draws
  a Cancel at the foot, as the folder picker does.
- **Rows.** Title, one-line preview of the body, updated time at the end. The
  row's tap inserts the prompt; the menu beside it is its own control with
  Edit and Delete. Nothing is a filled button except the editor's Save (a
  bar form action) and the empty state's single action.

## Copy (added by the pass)

"Prompt library", "No saved prompts", "Save a prompt from the composer, or add
one here.", "Add a prompt", "New prompt", "Save current text", "Search
prompts", "No prompts match", "Try another word.", "Clear search", "Prompts are
saved on this device only.", "Prompt", "Title", "A name for this prompt", "The
text that goes into the composer", "Added {time}", "Updated {time}", "Delete
prompt", "Delete this prompt?", "“{title}” is removed from this device.", "The
library is full. Delete a prompt to add another.", "This prompt was deleted.
Close the editor to see your library.", "Give the prompt a title.", "The prompt
is empty.", "The title can be at most {limit} characters.", "The prompt can be
at most {limit} characters.", "Couldn't save this prompt.", "Couldn't delete
this prompt.".

German lives in `app_de.arb`; the count uses a plural ("1 gespeicherter
Prompt", "2 gespeicherte Prompts").

## Accessibility

- The row's merged name is its title, preview and updated time, and it is a
  button (the row inserts). The menu beside it is a separate control named
  "Actions for <title>".
- Targets come from the shared widgets: 44 pt on iOS, 48 dp on Material, 28 pt
  on the Mac.
- Text size is never capped. The editor scrolls; at 320 pt and 2x text the
  title field, body field, time lines and Delete row stack without overflow.
- Status is never colour alone: the error line has its own words and the
  destructive row its icon and red title.
- Prompt text is never truncated in the editor (the body field grows); the
  list preview is cut by the row, which is the point of a preview.

## Decisions

- **One tap inserts, the menu edits.** The primary action named in the spec
  gets the row's tap. A separate Insert button beside an edit chevron would
  split the tap and crowd the row at large text.
- **The editor lives inside the sheet.** One route to close on App Lock, one
  Cancel for the user, and the list is still there when the editor closes.
- **Save current text is a bar action, not a second composer button.** The
  composer gains exactly one control; the draft passage is a library action.
- **No colours of its own.** Everything is the shared grouped list, bar and
  banner kit.
- **Empty state uses the bookmark icon** (`AppIcons.memory`), the app's mark
  for saved things.

## Known limits

- Only the main window's composer offers the library; a conversation window
  and the quick panel have no action in this change.
- Prompts belong to the server and the signed-in account, not the profile or
  the installation: an explicit sign-out or a server/account change deletes
  them, and a session expiry keeps them for the same account.
- A failed write keeps the editor open with "Couldn't save this prompt." and
  the text, and nothing is stored; a failed delete shows "Couldn't delete this
  prompt." and keeps the row.
- A sign-out waits for a save still in flight before it deletes the prompts,
  so a late write cannot put them back; a session expiry keeps them.
