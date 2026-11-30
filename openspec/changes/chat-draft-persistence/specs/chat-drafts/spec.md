# Spec Delta

## Purpose

Lets an unsent composer draft survive leaving a chat and relaunching the app, kept per chat and encrypted on the device, so an interrupted prompt is still in the box when the user comes back.

## ADDED Requirements

### Requirement: A draft belongs to one chat and survives a relaunch

The system SHALL keep the composer's text as a draft for the chat it was typed in, scoped by server, account, profile and chat id, and SHALL show it in the composer again when that chat is next opened, including after the app was closed and started again. A chat with no stored draft SHALL open with an empty composer.

#### Scenario: A draft comes back after a relaunch

- **WHEN** the user types "summarise the migration notes" into a stored chat, leaves it, and the app is closed and started again
- **THEN** opening that chat shows the text in the composer

#### Scenario: Another chat opens empty

- **WHEN** a chat holds a stored draft and the user opens a different chat with none
- **THEN** that chat's composer is empty

#### Scenario: Another account or server sees nothing

- **WHEN** the app is signed in to another account, or points at another server
- **THEN** no draft typed under the earlier one appears

### Requirement: Restoring a draft never overwrites typed text

The system SHALL apply a restored draft only while the composer is empty and the chat it belongs to is still the open one, and SHALL discard the restore otherwise. It SHALL set the text only, leaving attachments as they are, and SHALL NOT send, queue or submit anything.

#### Scenario: The user typed before the read landed

- **WHEN** the draft is still being read and the user starts typing in that chat
- **THEN** the composer keeps what the user typed and the stored draft is not applied

#### Scenario: A restore sends nothing

- **WHEN** a draft is restored into the open chat
- **THEN** no prompt is sent or queued, and the stored draft stays until it changes or is cleared

### Requirement: A draft is saved as it changes

The system SHALL write a draft after a short debounce while the user types, and immediately when the app goes to the background or the user leaves the chat, so at most the text typed since the last write waits for the next one. Writes SHALL run one after another.

#### Scenario: Leaving a chat saves it

- **WHEN** the user types a line and selects another chat at once
- **THEN** the first chat's draft holds that line when it is opened again

#### Scenario: Backgrounding saves it

- **WHEN** the app is paused while the composer holds text
- **THEN** that text is stored before the next read of that chat

### Requirement: Draft size and count are bounded

The system SHALL store at most 20,000 characters per draft and at most 50 chats per account. When a 51st chat gets a draft, the least recently written draft SHALL be removed. Text beyond 20,000 characters SHALL NOT be stored, and the composer SHALL keep working with it.

#### Scenario: The oldest draft is evicted

- **WHEN** 50 chats hold drafts and the user types in a 51st
- **THEN** the 51st is stored and the least recently written one is gone

#### Scenario: A very long draft is not stored

- **WHEN** the composer holds more than 20,000 characters
- **THEN** the composer keeps them and no larger draft is stored

### Requirement: A stored draft is cleared when it no longer applies

The system SHALL clear a chat's stored draft when its prompt is accepted (the composer is cleared locally on send), when the chat is deleted, on an explicit sign-out, and on a change of server or account. Clearing SHALL happen after any write already in flight, so a late write cannot restore the draft. A session expiry SHALL keep the draft, since it stays scoped to its owner.

#### Scenario: Send clears the stored draft

- **WHEN** the user sends the prompt the draft held and the chat accepts it
- **THEN** the composer is cleared and a relaunch shows no draft for that chat

#### Scenario: Delete clears it

- **WHEN** the user deletes a chat that holds a stored draft
- **THEN** no draft for it remains

#### Scenario: Sign-out clears it

- **WHEN** the user signs out and signs in again
- **THEN** the composer is empty and no earlier draft is restored

#### Scenario: A session expiry keeps it

- **WHEN** the session expires and the same account signs in again
- **THEN** its stored draft is still there

### Requirement: Drafts are protected at rest

The system SHALL encrypt every stored draft with an authenticated cipher before it reaches the device's storage, under a per-account key kept in secure storage, and SHALL bind the ciphertext to the server, account, profile and chat it belongs to. Stored names and paths SHALL NOT reveal a server address, account, profile or chat id, and a row SHALL NOT decrypt under another scope. A plaintext or device-wide key SHALL NOT be used.

#### Scenario: Ciphertext does not hold the text

- **WHEN** a draft has been stored
- **THEN** the bytes on disk hold no readable copy of the text

#### Scenario: A moved row does not decrypt

- **WHEN** a stored row for one chat is placed under another chat's scope
- **THEN** reading that chat treats it as no draft

### Requirement: A broken store never breaks the composer

A corrupt, partial or undecryptable row SHALL read as no draft and SHALL NOT fail a read or a screen. A failed write SHALL leave the composer and its text unaffected and SHALL be reported as an outcome, not silently dropped.

#### Scenario: A corrupt row is skipped

- **WHEN** a stored row cannot be decrypted or parsed
- **THEN** the chat opens with an empty composer and the app does not crash

#### Scenario: A failed write keeps the text

- **WHEN** storing a draft fails
- **THEN** the composer still shows the text and the failure is reported

### Requirement: App Lock keeps drafts out of sight

While App Lock covers the app, the system SHALL NOT read or apply stored drafts, and no surface shown while locked SHALL read them. The composer SHALL be covered as it is now, and the stored draft SHALL NOT appear in a notification, the surface snapshot, the Lock Screen, Siri or a complication.

#### Scenario: A locked app reads nothing

- **WHEN** the app is locked and the user unlocks it on the same chat
- **THEN** the draft is applied only after it is unlocked, and the composer was covered while locked
