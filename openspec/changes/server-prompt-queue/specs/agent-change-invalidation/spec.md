# Spec Delta

## Purpose

Removes the local prompt queue from the stored-thread refresh rules, which described a protected enqueue, preparation, dispatch and review barrier that no longer exists.

The retained scenario "A complete list omits a target while protected preparation is pending" keeps its current title: a MODIFIED requirement replaces the whole block, and `openspec validate` refuses a block that renames a scenario the current spec has ("omits scenario(s) the current spec still has"). Its body is the authority and reads the pending admissions; the title is renamed with the requirement the next time this capability is rewritten.

## MODIFIED Requirements

### Requirement: Refresh does not overwrite user edits

The app SHALL refresh read models without clearing drafts, filters, selection or pending local mutations. Pairing invalidation SHALL poll only an active known pairing through its existing status API. A failed refresh SHALL retain prior data and show its failure state with retry, and change signals SHALL not produce notifications. A stored-thread refresh SHALL preserve the selected, local, in-flight and followed threads.

#### Scenario: External platform status changes while a setup form is edited

- **WHEN** platforms.changed arrives
- **THEN** the platform list refreshes and unsaved setup fields remain intact

#### Scenario: A complete list omits a target while protected preparation is pending

- **WHEN** the omitted thread is no longer selected and its pending admissions are still being read
- **THEN** the same thread object and conversation identity remain retained, and no prompt is sent by itself

#### Scenario: Positive list proof restores a retained queue target

- **WHEN** a fresh current-scope repository list contains the original conversation again
- **THEN** the same thread object and identity are used, nothing is submitted, and its queue is read again only when the chat is opened
