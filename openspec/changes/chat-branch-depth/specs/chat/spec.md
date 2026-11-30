# Spec Delta

## ADDED Requirements

### Requirement: Editing a prompt

Every prompt of the open chat SHALL offer Edit, which takes that prompt's turn back on the server and puts the prompt's text in the composer without sending it. The action bar of the latest finished reply SHALL keep its Edit for the last prompt. Files and attachments SHALL NOT be restored, and a prompt with no text or one that starts with a slash SHALL NOT be offered Edit.

#### Scenario: The last prompt

- **WHEN** the user edits the last prompt from the latest reply's action bar
- **THEN** one turn is taken back, the prompt's text is in the composer, and nothing is sent

#### Scenario: An earlier prompt

- **WHEN** the user edits a prompt that has replies after it
- **THEN** the composer holds that prompt's text and nothing is sent

#### Scenario: Files are not restored

- **WHEN** the edited prompt carried files
- **THEN** the composer holds the text only, and the confirmation (when there is one) says files are not restored

#### Scenario: A command or an empty prompt

- **WHEN** a prompt's text is empty or starts with a slash
- **THEN** it offers no Edit

### Requirement: Editing a prompt that is not the last

When the chosen prompt is not the last, the app SHALL ask for confirmation first, naming how many later turns are dropped as a count only and saying that files are not restored, and only then take the turns back. It SHALL send one `session.undo` per later turn and one for the chosen prompt's own turn, SHALL NOT undo past the chosen prompt, and SHALL put the chosen prompt's text in the composer only after every turn is gone, or keep it for that chat when another chat is in front.

#### Scenario: Confirmed

- **WHEN** the user confirms editing a prompt with three later turns
- **THEN** three undos drop the later turns and one drops the prompt's own turn, and its text is in the composer with nothing sent

#### Scenario: Cancelled

- **WHEN** the user cancels the confirmation
- **THEN** no undo is sent and the composer and chat are unchanged

#### Scenario: Never past the chosen prompt

- **WHEN** the number of later turns is two
- **THEN** the app sends two undos for them and one for the prompt, and no more, even if the server would accept another

#### Scenario: A refusal in the middle

- **WHEN** an undo in the sequence is refused or cannot be reached
- **THEN** the sequence stops, the existing turn problem is reported, and no prompt text is put in the composer

#### Scenario: A turn added before the edit

- **WHEN** a turn is added after the confirmation and before the undos finish
- **THEN** nothing more is undone, the edit is reported as refused, and no prompt text is put in the composer

### Requirement: Refusing to edit a prompt

Edit SHALL send nothing and undo nothing while the chat is replying, a durable queue holds prompts, a turn action is held because the server may still run a turn, a checkpoint restore or a folder move holds the chat, another turn action runs, or the chat is not a remote chat bound to the gateway. A server that cannot undo SHALL keep the existing "This Hermes server can't edit prompts" wording.

#### Scenario: A reply runs

- **WHEN** the open chat is writing a reply
- **THEN** no prompt offers Edit and a tap sends no undo

#### Scenario: Queued prompts wait

- **WHEN** the chat's durable queue holds a prompt
- **THEN** editing is refused and nothing is undone

#### Scenario: The server may still run the turn

- **WHEN** the last reply ended with the server possibly still running its turn
- **THEN** editing is refused and nothing is undone

#### Scenario: Another client's turn starts mid-way

- **WHEN** the server starts listing the chat as running while the undos are going out
- **THEN** the next undo is not sent, the edit is reported as busy, and no prompt text is put in the composer

#### Scenario: A local chat

- **WHEN** the chat is not a remote chat bound to the gateway
- **THEN** editing is refused and nothing is sent

#### Scenario: A server without undo

- **WHEN** the gateway does not know `session.undo`
- **THEN** the app says it cannot edit prompts and changes nothing

### Requirement: Editing backend contract

Editing SHALL rely only on `session.undo` on an idle session, which drops the last user turn and everything after it, and on `session.resume` to reach the stored chat. Hermes offers no branch-at-message and no undo by index, so the app SHALL reach an earlier prompt by repeated undo, one turn at a time.

#### Scenario: A busy session

- **WHEN** `session.undo` answers 4009 because a turn still runs
- **THEN** the edit is reported as busy, nothing further is undone, and no prompt text is put in the composer

#### Scenario: An older gateway

- **WHEN** `session.undo` answers that the method does not exist
- **THEN** the edit ends with the cannot-edit wording and nothing is changed

#### Scenario: Nothing removed

- **WHEN** `session.undo` answers that it removed no turn
- **THEN** the edit stops as rejected and the chat is not cut
