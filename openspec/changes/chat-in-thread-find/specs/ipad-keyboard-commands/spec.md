# Spec Delta

## MODIFIED Requirements

### Requirement: iPad menu bar commands

On iPadOS the system SHALL add these items, in this order: Pocketwing: About Pocketwing, Settings… (⌘,), Connection Details, Sign Out…; File: New Chat (⌘N); Edit: Find in Conversation… (⌥⌘F); View: Back (⌘[); Chat: Find… (⌘F), Pin or Unpin (⇧⌘P), Rename…, Copy Transcript, Archive, Delete…; Help: Pocketwing Help. Each SHALL do what the same macOS item does. The system's Find and Format menus, New Window, Open in New Window, Close Window, Show Sidebar, Show Inspector and the window list SHALL NOT be shown.

#### Scenario: Holding Command

- **WHEN** the user holds ⌘ on an iPad with a keyboard while a chat is selected
- **THEN** the list shows New Chat, Find in Conversation…, Find…, Pin, Rename…, Copy Transcript, Archive and Delete… with their shortcuts

#### Scenario: New chat from the keyboard

- **WHEN** the user presses ⌘N on the chat screen
- **THEN** a new chat starts, once

#### Scenario: Settings from the menu bar

- **WHEN** the user picks Settings… in the Pocketwing menu
- **THEN** the Settings dialog opens

## ADDED Requirements

### Requirement: Find in Conversation on iPad

Pressing ⌥⌘F on an iPad SHALL open Find in Conversation over the open chat, and ⌘F SHALL keep focusing the sidebar's chat search. The surface SHALL search only the messages the chat has loaded and SHALL send nothing.

#### Scenario: Option-Command-F with a chat open

- **WHEN** a chat is open and the user presses ⌥⌘F
- **THEN** Find in Conversation opens over that chat, and the sidebar's search field keeps whatever it held

#### Scenario: Command-F stays chat search

- **WHEN** the iPad shows the sidebar and the user presses ⌘F
- **THEN** the sidebar's search field has focus and Find in Conversation does not open
