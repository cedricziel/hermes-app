# Spec Delta

## ADDED Requirements

### Requirement: Command palette item in the View menu

On macOS the View menu SHALL offer an item, "Command Palette…", with the shortcut ⌘K, below Show Inspector and above Enter Full Screen. It SHALL be enabled while the main window is key and SHALL do nothing while a conversation window or the quick panel is key, as the other main-window items are routed to the key window.

#### Scenario: From the View menu

- **WHEN** the main window is key and the user picks View > Command Palette…
- **THEN** the palette opens once, as ⌘K opens it

#### Scenario: A conversation window is key

- **WHEN** a conversation window is key
- **THEN** View > Command Palette… is disabled and pressing ⌘K opens no palette

#### Scenario: No route

- **WHEN** the item is used against the oldest supported Hermes
- **THEN** it opens the palette, which depends on no new route for commands and destinations
