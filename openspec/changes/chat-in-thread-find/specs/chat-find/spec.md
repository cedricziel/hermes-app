# Spec Delta

## Purpose

Lets a reader find text in the messages already loaded in the open conversation, jump to a
matching message in the transcript, and see how many matches there are, without leaving the
chat or sending a request.

## ADDED Requirements

### Requirement: The surface lists matching messages

While the surface is open, typing a query SHALL list the matching messages in transcript
order, each with a short snippet around the hit and the message's author. The surface SHALL
show how many matches there are and SHALL offer next and previous. Choosing a match SHALL
scroll the transcript to that message.

#### Scenario: A query matches two messages

- **WHEN** the user opens Find in Conversation, types a word that appears in two messages, and picks the second match
- **THEN** the surface lists both messages with a snippet and an author, the count says two, and the transcript scrolls to the second message

#### Scenario: Next and previous wrap

- **WHEN** the last match is the chosen one and the user picks next
- **THEN** the first match is chosen, and previous from the first chooses the last

#### Scenario: No match

- **WHEN** the query matches no loaded message
- **THEN** the surface says there are no matches and offers nothing to open

### Requirement: Find reads only what is loaded

The surface SHALL search only the messages already loaded in the open conversation. It SHALL
NOT request history, search the server, or send the query anywhere. Where older messages are
not loaded, it SHALL say so and SHALL NOT offer an action that would silently miss them.

#### Scenario: Older messages are not loaded

- **WHEN** the chat shows its loaded messages and older pages exist on the server
- **THEN** the surface says that only loaded messages are searched, and offers no "search all" action

#### Scenario: A blank query

- **WHEN** the surface is open and the query is empty or only spaces
- **THEN** it lists no matches and states no result count

### Requirement: Matching and snippets are bounded

Matching SHALL be case-insensitive and plain text over the text a message shows. A query
SHALL be trimmed, have each run of whitespace drawn as one space like the text, and be
capped at 200 characters. A snippet SHALL be at most 120 characters, cut around the first
hit, and SHALL be displayed as well-formed text. Tool arguments, tool output, reasoning and
request cards SHALL NOT be searched.

#### Scenario: Case does not matter

- **WHEN** the user types a word in another case than the transcript has it
- **THEN** the message is listed

#### Scenario: A long query is capped

- **WHEN** the pasted query is longer than 200 characters
- **THEN** only the first 200 characters are searched

#### Scenario: Tool output is not searched

- **WHEN** the query matches only text inside a tool call's arguments or output
- **THEN** no match is listed

### Requirement: Entry points keep Command-F for chat search

Find in Conversation SHALL be offered from the menus with a chord that is not ⌘F or
Ctrl+F, and on phones from a header action of the open chat. ⌘F and Ctrl+F SHALL keep
opening the cross-chat search. Each chord SHALL be unique among the app's menu items on its
platform.

#### Scenario: The chord opens the surface

- **WHEN** a chat is open and the user presses the Find in Conversation chord
- **THEN** the surface opens with the cursor in its query field, and the cross-chat search field is untouched

#### Scenario: No two menu items share a chord

- **WHEN** the menu layout is read for macOS, iPad or Windows and Linux
- **THEN** no two items that platform shows carry the same chord

#### Scenario: Phone header action

- **WHEN** a chat is open on a phone
- **THEN** the header offers an action that opens the surface

### Requirement: The surface dismisses without disturbing the composer

Escape and a close button SHALL dismiss the surface. The composer SHALL remain usable while
the surface is open, and dismissing SHALL leave its text and focus as they were.

#### Scenario: Escape closes

- **WHEN** the surface is open and the user presses Escape
- **THEN** the surface closes and the transcript is still where it was

#### Scenario: Sending while the surface is open

- **WHEN** the user types a prompt in the composer and sends it while the surface is open
- **THEN** the prompt is sent as usual and the surface stays open

### Requirement: Surfaces that offer Find

The main chat and each conversation window SHALL offer Find in Conversation. The quick panel
SHALL NOT offer it.

#### Scenario: Find in a conversation window

- **WHEN** a conversation window is key and the user picks Find in Conversation
- **THEN** that window's surface opens, not the main window's

#### Scenario: The quick panel does not offer it

- **WHEN** the quick panel is shown
- **THEN** Find in Conversation is not offered there
