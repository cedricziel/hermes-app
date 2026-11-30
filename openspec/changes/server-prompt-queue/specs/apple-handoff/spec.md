# Spec Delta

## Purpose

Stops the dashboard-change prompt from promising to clear local queued messages, which no longer exist: queued prompts stay on the server of the dashboard they were sent to.

## MODIFIED Requirements

### Requirement: Explicit dashboard connection choice

Two dashboard addresses are the same only after canonicalizing scheme, host, default ports and trailing slashes. With no dashboard configured or a different target, the unlocked app SHALL show the address and offer Connect or Cancel, and say that changing dashboards ends the current chat and leaves its queued prompts behind. Connect SHALL run the existing setup and sign-in with the address prefilled and keep that target; Cancel SHALL change nothing; a development override SHALL not be replaced.

#### Scenario: Same dashboard with a trailing slash

- **WHEN** the incoming URL differs from the configured URL only by canonical formatting
- **THEN** the app continues through the existing connection without asking to switch servers

#### Scenario: Different dashboard

- **WHEN** an incoming target identifies a different dashboard
- **THEN** the app asks before any request to that dashboard
- **AND** cancellation leaves the configured server and session unchanged

#### Scenario: Accept another dashboard

- **WHEN** the user selects Connect for a different dashboard
- **THEN** existing setup and sign-in establish the target connection before its chat opens
- **AND** no source-device token is transferred or reused

#### Scenario: Fixed development server

- **WHEN** an incoming target differs from `HERMES_SERVER_URL`
- **THEN** the app explains the mismatch and does not change the override or contact the incoming dashboard
