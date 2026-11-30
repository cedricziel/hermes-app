# Spec Delta

## Purpose

Lets a person keep prompts on their device and put one into the chat composer, without sending it or leaving the device.

## ADDED Requirements

### Requirement: Prompt library entry point

The main window's chat composer SHALL offer one action that opens the prompt library: a sheet on phones, a dialog on the Mac and wide windows. Opening it SHALL NOT change, clear or send the composer's draft. A conversation window and the quick panel SHALL offer no such action.

#### Scenario: Opened from the composer

- **WHEN** the user taps the composer's prompt library action with "Review this diff" in the field
- **THEN** the library opens with "Review this diff" still in the field underneath, and nothing is sent

#### Scenario: Composer layout unchanged

- **WHEN** the composer is drawn at 320 logical pixels wide with text at twice its normal size
- **THEN** every control, including the new action, fits without an overflow and the existing controls keep their place

### Requirement: Saved prompt fields

A saved prompt SHALL have a title, a body, a created time and an updated time. The library SHALL keep prompts on the device only, sort them newest-updated first, and never call a server route for them. The store SHALL be scoped to the signed-in server and account and SHALL delete that scope on sign-out or a server or account change.

#### Scenario: A prompt survives a relaunch

- **WHEN** the user saves a prompt and restarts the app signed in to the same server and account
- **THEN** the prompt is listed with its title, preview and updated time, and no request was made for it

#### Scenario: Another account signs in

- **WHEN** a second account signs in on the same device after the first saved a prompt
- **THEN** its library is empty, and signing out the second account leaves the first account's prompt deleted rather than readable

#### Scenario: Signed out

- **WHEN** the user signs out explicitly
- **THEN** the prompts stored for that server and account are deleted from the device, after any save still in flight has settled, and a later save cannot write them back

#### Scenario: The session expires

- **WHEN** the session expires rather than the user signing out
- **THEN** the prompts stay for the same account, and another account still reads an empty library

### Requirement: Prompt limits

The library SHALL hold at most 200 prompts, a body of at most 20,000 characters and a title of at most 120 characters, where a character means one grapheme cluster (an emoji counts once and is never cut).

#### Scenario: Refused beyond a cap

- **WHEN** the user saves a 201st prompt, or a title or body over its limit
- **THEN** nothing is saved, the editor keeps the text, and a localized message says which limit was reached

#### Scenario: A title is required

- **WHEN** the user saves a prompt with an empty title or an empty body
- **THEN** nothing is saved and the editor says what is missing

#### Scenario: The device cannot store it

- **WHEN** the save cannot be written to the device
- **THEN** nothing is kept, the editor keeps the text and says it could not be saved

### Requirement: Prompt list

The list SHALL show each prompt's title, a one-line preview of its body and its updated time. It SHALL show a search field once the library holds more than eight prompts, or while a search is entered, and SHALL filter by title and body without regard to case.

#### Scenario: Search finds a prompt

- **WHEN** the library holds ten prompts and the user types "checklist" into the search
- **THEN** the list shows the prompts whose title or body contains "checklist"

#### Scenario: Empty library

- **WHEN** the library holds no prompt
- **THEN** the sheet shows an empty state with a way to add a prompt, and no search field

#### Scenario: Corrupt stored rows

- **WHEN** the stored value holds a row without a title or body, or is not a list
- **THEN** the library skips the bad rows, shows the readable ones and does not fail

### Requirement: Insert into composer

Tapping a prompt SHALL insert its body into the composer at the selection, separated from text that is already there by a blank line, and close the sheet. The prompt goes in where the user pointed (a selection is replaced, as typing would) and the rest of the draft is kept; it SHALL NOT clear a non-empty draft wholesale, and SHALL NOT send, queue or submit anything.

#### Scenario: Insert into an empty draft

- **WHEN** the user taps a prompt whose body is "Explain this error" with an empty composer
- **THEN** the field holds "Explain this error", the sheet closes, and no prompt was sent

#### Scenario: Insert into a draft at the cursor

- **WHEN** the field holds "First line" with the cursor at its end and the user taps a prompt
- **THEN** the field holds "First line" followed by a blank line and the prompt, the cursor is after the prompt, and no prompt was sent

#### Scenario: Insert over a selection

- **WHEN** the field holds "Head OLD tail" with "OLD" selected and the user taps the prompt "New"
- **THEN** the field holds "Head", a blank line, "New", a blank line and "tail", and no prompt was sent

### Requirement: Save the current composer text

The library SHALL offer saving the composer's current text as a new prompt. The new prompt's title SHALL come from the text's first line, at most 120 characters, and SHALL be editable afterwards.

#### Scenario: Saved from the composer

- **WHEN** the composer holds "Sort these imports\nand group them" and the user saves it from the library
- **THEN** a prompt titled "Sort these imports" with that body is created and listed, and the draft is unchanged

### Requirement: Edit and delete

The library SHALL offer an editor that renames and changes a prompt, and SHALL ask before deleting one, with Cancel as the default answer.

#### Scenario: Edit a prompt

- **WHEN** the user changes a prompt's title in the editor and saves
- **THEN** the list shows the new title, the prompt keeps its created time and its updated time moves

#### Scenario: Delete is confirmed

- **WHEN** the user chooses Delete and then Cancel
- **THEN** the prompt is still in the library; choosing Delete and confirming removes it

### Requirement: App Lock

While App Lock covers the app, the library and its editor SHALL be closed. No prompt title or body SHALL appear in a notification, the surface snapshot or a log.

#### Scenario: Lock while the library is open

- **WHEN** App Lock locks the app while the prompt library or its editor is shown
- **THEN** both are closed before the app can be seen again

### Requirement: Localized text

Every string the library and its editor show SHALL come from the app's ARB files in English and German, with counts written as ICU plurals.

#### Scenario: German

- **WHEN** the app runs in German and the library is opened with one saved prompt
- **THEN** the bar, empty state, rows and editor actions read German and the count sentence uses its singular form
