# Spec Delta

## ADDED Requirements

### Requirement: Agent-set theme mode

The system SHALL accept a `theme.apply` bridge for the chat it is showing with a `mode` of `light`, `dark` or `system`, apply it at once through the same Appearance setting the dialog writes, and persist it so the next launch follows the chosen mode. It SHALL refuse an `accent` or a `layout` with `{success: false, error}` because this app has one palette and one layout, and SHALL refuse an unknown mode. A refused request SHALL change nothing.

#### Scenario: Agent switches to dark

- **WHEN** `theme.apply` asks for `mode: dark` while the chat is shown
- **THEN** the app switches to dark at once, the Appearance dialog shows Dark the next time it opens, and a relaunch starts dark

#### Scenario: Agent asks for an accent

- **WHEN** `theme.apply` carries an accent without a mode
- **THEN** the tool receives a failure saying the app has no accent colours, and the appearance is unchanged

#### Scenario: Unknown mode

- **WHEN** `theme.apply` carries a mode the app does not know
- **THEN** the tool receives a failure and the appearance is unchanged

#### Scenario: Chat not shown

- **WHEN** `theme.apply` arrives for a chat this window does not show
- **THEN** the response is the desktop-bridges decline and the appearance is unchanged
