# Spec Delta

## Purpose

Splits the reaction-identity rule so a live user row can take its canonical id from the receipts the canonical `prompt.submit` actually answers with, keeping the no-guess rule intact. The single requirement is split because `openspec validate --strict` fails a requirement over 500 characters and a MODIFIED block cannot drop clauses.

## ADDED Requirements

### Requirement: Canonical reaction identity

The app SHALL retain only a positive canonical integer transcript `row_id` with an explicit user or assistant role, and match `message.reaction` by both `row_id` and role within the owning physical connection, confirmed runtime, profile and stored-session lineage. It SHALL NOT infer canonical identity from `id`, `_row_id`, text, position or a role hint, and a message without a matching durable id SHALL not receive a guessed reaction.

#### Scenario: No identity, no badge

- **WHEN** a message has no canonical row id
- **THEN** it shows no reaction, and none is inferred from its text, position or id

### Requirement: Receipts that assign a live user row's identity

A live user message SHALL receive canonical identity only from a verified receipt of its exact captured submission under the current protected owner: the `user_row_id` of `prompt.submit` when the answer carries one, else a row id that `prompt.receipt` reports for that admission, else the row that carries the admission's `input_id` once the gateway stores it. Watch and unsolicited receipts SHALL NOT assign identity to another message.

#### Scenario: A canonical receipt without a row id

- **WHEN** the submit answer carries no `user_row_id` and no receipt reports one yet
- **THEN** the live user row has no canonical identity, shows no badge, and nothing is guessed

#### Scenario: Identity arrives later

- **WHEN** `prompt.receipt` or the `input_id`-matched row reports the id
- **THEN** the row takes it, and its reactions attach to it from then on

### Requirement: Reaction display

The app SHALL show the supplied emoji and author in a read-only badge or details view, and an empty reaction list SHALL remove prior badges for that row.

#### Scenario: A badge reads back

- **WHEN** a matching row has two reactions
- **THEN** both are shown read-only with their authors

### Requirement: Pending rows and state lifetime

At most 128 pending unmatched rows SHALL be retained and reconciled when canonical matching history arrives. Physical connection loss, runtime replacement, profile replacement, reclaim and protected activity retirement SHALL clear live and pending state, and getter access SHALL reject an old scope even during earlier ownership notifications. Verified compression that preserves the owning runtime SHALL retain inherited row lineage.

#### Scenario: A reaction arrives before its transcript row

- **WHEN** history later loads the matching row_id
- **THEN** the reaction attaches only to that row

## REMOVED Requirements

### Requirement: Durable reactions attach only by message identity

**Reason**: The canonical `prompt.submit` answers with an `AdmissionStatus` that carries no `user_row_id`, so a live user row takes its id from `prompt.receipt` or the `input_id`-matched row as well. The rule is restated in "Canonical reaction identity", "Receipts that assign a live user row's identity", "Reaction display" and "Pending rows and state lifetime", which keeps every clause.

**Migration**: A live user row can now take a canonical id from `prompt.receipt` or the `input_id`-matched row, and a row no source reports still gets no badge; nothing is stored, and no existing reaction is remapped.
