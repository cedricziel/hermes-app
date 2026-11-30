# Spec Delta

## Purpose

Removes the local prompt queue from the stored-thread refresh rules, which described a protected enqueue, preparation, dispatch and review barrier that no longer exists.

## MODIFIED Requirements

### Requirement: Refresh does not overwrite user edits

The app SHALL refresh read models without clearing drafts, filters, selection or pending local mutations. Pairing invalidation SHALL poll only an active known pairing through its existing status API. A failed refresh SHALL retain prior data and show its failure state with retry, and change signals SHALL not produce notifications. A stored-thread refresh SHALL preserve the selected, local, in-flight and followed threads; absence from a page with `hasMore` SHALL NOT establish unavailability.

#### Scenario: External platform status changes while a setup form is edited

- **WHEN** platforms.changed arrives
- **THEN** the platform list refreshes and unsaved setup fields remain intact

#### Scenario: A complete list omits a target while protected preparation is pending

- **WHEN** the omitted thread is no longer selected and its pending admissions are still being read
- **THEN** the same thread object and conversation identity remain retained, and sending stays unavailable until the chat is read from the server again

#### Scenario: Positive list proof restores a retained queue target

- **WHEN** a fresh current-scope repository list contains the original conversation again
- **THEN** its sending becomes available again without submitting any prompt
