# Design brief: Live progress of a running tool call

Change: `openspec/changes/tool-progress/`. Read its `design.md` for the server
facts (`ToolProgressPayload` at `openrpc/hermes-gateway.openrpc.json`, the
500 ms throttle, why the report lives outside the messages); this brief is the
visual and copy pass for one line inside an existing card.

## Design (canvas pending — owner's step)

Claude Design's canvas is not reachable from this session (no Artifact tool),
so the pass itself was not run. This brief is the record until the repo owner
runs it; the PR body says the canvas is the owner's step.

What the pass has to confirm is small: one progress line under the header of an
existing `ToolCallCard`, in every state below, both themes, phone and desktop,
largest text.

## Who uses it and why

Someone waiting on a long tool call — an index over a large repository, a
download, a batch job — in the main chat, a conversation window or the quick
panel. Today the card shows a spinner and an increasing elapsed time; a call
that has moved from 5% to 80% looks exactly like one that is stuck. The server
already says how far it has got and often what it is doing, and this line puts
that on the card.

## What it is

- **Where:** inside `ToolCallCard`'s disclosure title, directly under the header
  row (name, summary, elapsed time) and above the card's details, so an opened
  card keeps the line under its header. It is part of the card, not a new row of
  the transcript, so the card does not change size class or place.
- **When:** only while the call is running and the app has a report for it.
  A settled card never shows it.
- **Percentage:** a 2 pt `BusyBar` (the shared progress bar) across the card's
  inner width at the server's percentage, and "42%" in 12 pt tabular figures in
  the muted text colour on a line below it. On the surface the card already
  uses: no new colour, no elevation, no radius of its own. The track uses
  `colorScheme.outlineVariant` rather than the theme's default: in the light
  theme the default track is nearly as dark as the fill, and the bar read as a
  full-width divider in the first workflow render. `outlineVariant` is the
  zinc100 hairline token, and the fill stays the theme's primary.
- **Message:** the server's own line, 12 pt, muted, one line with an ellipsis,
  to the right of the percentage (below the bar when there is no percentage).
  Server text goes through `wellFormedText` like the rest of the card.
- **Nothing stated:** a frame with no percentage and no message draws nothing.
  A frame with a message and no percentage draws only the message: no bar, no
  moving shape.
- **Long text and large text:** the message is one line and ends in an
  ellipsis; the line does not wrap the card or push the elapsed time. At the
  largest text size the percentage keeps its role size; nothing is clamped.
- **Rhythm:** the line is laid out inside the tile's title, so the header's own
  10 pt side inset applies to it; 6 pt above the percentage line and 6 pt below
  it. On-scale spacing only.
- **Accessibility:** the bar is decorative (`ExcludeSemantics`); the percentage
  is text a reader can read, and it is not a live region, so a frame every
  500 ms does not interrupt a screen reader. The message is ordinary text and
  is not announced.

## States to show on the canvas

1. Running call, percentage and message (the default).
2. Running call, percentage only.
3. Running call, message only (no percentage).
4. Running call, nothing to show (today's card).
5. The same card after the call finished (no line).
6. Dark theme, and the German copy.
7. Largest text, phone.
8. A grouped run of several calls with one of them reporting progress (the
   group header unchanged; the line only inside the opened card).
9. Phone and desktop widths.

## Copy

| Key                              | English      | German        |
| -------------------------------- | ------------ | ------------- |
| `chatWidgetsToolProgressPercent` | `{percent}%` | `{percent} %` |

The message is server text and is never translated or stored.

## New components needed

- `ToolCallProgress`: the bar, the percentage and the message, plain model
  (`ToolProgress`). Closest existing: `BusyBar` (reused) plus a `Text`; no
  existing card line combines a bar and a label, so it is new in
  `lib/src/chat/widgets/`.

## Looked at locally

The chat workflow renders the running card on phone and desktop (light):
`build/workflow_screenshots/chat-phone/07-tool-progress.png` and
`chat-desktop/07-tool-progress.png`. Both show the 35% fill, its light track
and the line. Not checked: the canvas in the claude.ai viewer (no Artifact tool
in this session), dark theme on a device, the largest Dynamic Type size on
hardware, a real MCP server's frames.

## Not for this change

- A percentage derived from `progress`/`total`, an animated estimate between
  frames, or a count ("3 of 12").
- Progress in the Activity panel, a notification, the Lock Screen, a widget or
  the watch. The message is chat-only.
- Progress for calls read from history or for calls Hermes did not identify.
