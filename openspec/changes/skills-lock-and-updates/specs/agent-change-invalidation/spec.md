# Spec Delta

## ADDED Requirements

### Requirement: A skill root change invalidates the skills catalog

The app SHALL decode the gateway's `skills.changed` notification as an invalidation of the installed skills catalog. It SHALL apply only to the connection and profile currently owning the Skills page, SHALL coalesce a burst into at most one follow-up read, and SHALL mark the catalog dirty while the page is not active instead of reading it.

#### Scenario: The frame arrives on the current scope

- **WHEN** `skills.changed` arrives while the Skills page is active on the current connection and profile
- **THEN** one quiet read of the installed skills runs and replaces the list

#### Scenario: A burst arrives during a read

- **WHEN** several `skills.changed` frames arrive while a read is in flight
- **THEN** one follow-up read runs and the last answer belongs to the current profile

#### Scenario: A stale frame

- **WHEN** the frame arrives for a replaced connection, a different profile, or after the page was left
- **THEN** no read is sent and no list changes
