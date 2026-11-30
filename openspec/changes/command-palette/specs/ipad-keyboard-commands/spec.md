# Spec Delta

## ADDED Requirements

### Requirement: Command palette on iPad

On iPadOS the View menu SHALL offer "Command Palette…" with the shortcut ⌘K, and it SHALL appear in the list shown while ⌘ is held. It SHALL open the palette over the screen on view and SHALL be enabled under the same rules as the other iPad items: a command the palette lists runs only while its screen is on view, and no command runs behind a dialog or sheet that covers it.

#### Scenario: Command palette from the keyboard

- **WHEN** the user presses ⌘K on an iPad with a hardware keyboard while a chat is on view
- **THEN** the palette opens over the chat and lists the chat's commands

#### Scenario: Holding Command

- **WHEN** the user holds ⌘ on an iPad with a keyboard while a chat is selected
- **THEN** the list shows Command Palette… with its shortcut, beside the commands it already shows

#### Scenario: An iPhone

- **WHEN** the app runs on an iPhone with a hardware keyboard
- **THEN** no Command Palette item or ⌘K chord is added
