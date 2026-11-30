# Spec Delta

## ADDED Requirements

### Requirement: Branch family sheet

The thread menu of a chat whose family the loaded session rows prove SHALL offer Branches, a sheet listing the original when it is loaded and every loaded sibling whose row names the same `_branched_from`, with the open chat marked. Choosing a row SHALL open that chat. The sheet SHALL name only chats the loaded list proves and the app SHALL NOT store a private branch mapping.

#### Scenario: Siblings are listed

- **WHEN** the loaded list holds an original and two chats branched from it
- **THEN** the sheet lists the original and both branches, with the open chat marked

#### Scenario: A row opens its chat

- **WHEN** the user chooses a listed chat
- **THEN** that chat opens and nothing is resent

#### Scenario: An original with branches

- **WHEN** the open chat is the original of a loaded branch
- **THEN** its thread menu offers Branches and the sheet lists that branch

#### Scenario: Nothing to prove

- **WHEN** the chat has no parent and no loaded chat names it as its parent
- **THEN** the thread menu offers no Branches entry

### Requirement: Branch family limit

The app SHALL NOT show a branch's position or the family's size ("Branch N of M"). Session rows expose `_branched_from` and `parent_session_id` but no branch ordinal and no complete family, and the thread list is paged, so a sibling that is not loaded cannot be counted.

#### Scenario: No position is shown

- **WHEN** a branched chat opens
- **THEN** neither its transcript nor the sheet shows a branch number or a total

#### Scenario: An unloaded sibling

- **WHEN** a sibling exists on the server but its row is not in the loaded pages
- **THEN** the sheet does not list or count it

### Requirement: Branch depth backend contract

Branching SHALL use `session.branch_whole` (or `session.branch` on an older gateway) at the session's current head, and editing an earlier prompt SHALL use `session.undo` on an idle session. Hermes offers no branch-at-message, so the app SHALL NOT offer branching from a prompt or from a point inside a turn.

#### Scenario: Branch at the head

- **WHEN** the user branches a chat from a finished reply
- **THEN** the copy is made at the current head and cut back with undo, as before

#### Scenario: No branch-at-message

- **WHEN** the user looks for a way to branch from an earlier prompt
- **THEN** no such action is offered
