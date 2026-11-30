# Settings: Stream reasoning

Design record for the "Stream reasoning" switch added to the app's Settings
(`PR` for chat reasoning). One row in the existing grouped settings chrome, no
new screen.

## Problem

Hermes streams `reasoning.delta` only while its own reasoning display is on
(`display.show_reasoning`, overridable per profile). The chat's folded
Reasoning block was therefore empty for the whole turn on a profile that hides
reasoning, and filled only once, from the `reasoning` string on
`message.complete`.

The pinned standalone dashboard (`tui_gateway`, the `/api/ws` the app talks to)
has no session-only switch for that display: the one call both of its gateways
understand is `config.set key=reasoning` with `show` / `hide`, which is exactly
what Hermes' own `/reasoning show|hide` writes. So a client cannot ask for
reasoning without touching that profile display setting.

## Decision

- One switch, **Settings → Stream reasoning**, in its own `GroupedSection` of
  the existing settings list (title row, switch, footer). No new screen, no new
  widget, no layout change to anything already there.
- On by default, as Hermes' own default is. Kept on the device in preferences.
- The choice is applied to Hermes' display, not to a hidden per-turn flag: a
  send asks `config.set key=reasoning` for `show`/`hide` once per session and
  connection (the switch changing asks again). That one call is Hermes' own
  `/reasoning show|hide`: it sets the profile display and the live session's
  flag together, which the display setting alone does not.
- Never a failed send: a refused or silent `config.set` leaves the reply as it
  is, and the ask is bounded (5 s) so it cannot hold the prompt.
- The footer says what the switch does and what turning it off leaves:
  "Hermes streams the model's reasoning as it works, into a folded Reasoning
  block above the answer. With this off, the reasoning still arrives once the
  reply finishes."

## Alternatives rejected

- A per-chat toggle in the chat chrome: a second place to look for the same
  thing, and the setting is per profile, not per chat.
- A banner in the transcript when reasoning is hidden: noise on every turn, and
  it names a server setting the person cannot see from there.
- Sending `show_reasoning` per session: the pinned dashboard answers `4002
unknown config key`, so it silently did nothing on the server the app talks
  to.

## States to show

- Settings list, switch on and off, phone and desktop width, light and dark.
- Settings in German (`Reasoning streamen`, footer translated).
- The Widgetbook `Settings` use case carries the settings object, so the
  section is visible in the catalog.
