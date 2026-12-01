# Design brief: the queue header in the chat localization pass

Change: `feat(l10n): localize the chat widget layer` (#1466). This brief
records the one layout change in a pass that is otherwise text only: every
other string keeps its English wording, its wraps and its ellipses.

Component: `QueuedPrompts` in `lib/src/chat/widgets/queued_prompts.dart`,
the header row of the expanded card (the state line on the left, the send
button on the right).

## Why

The German labels are longer than the English ones. The header was a `Row`
with an `Expanded` label and a fixed `TextButton.icon`, and the button could
not shrink, so the label took the loss:

- at 320 pt and 1x the label was squeezed to 19.5 pt for the longest wording
  (“Wiederhergestellte Warteschlange. Vor dem Senden prüfen.”) — 1071 pt tall,
  one word per line;
- at 2x the row overflowed: 119 px for the paused wording, 183 px for the
  recovered one on the same 320 pt card. The review measured 71 px at 320 pt,
  31 px at 360 and 1.2 px at 390 for its case, with English fitting all three.

English was already at the edge: the same `Row` had no room to give, so any
longer status sentence would have squeezed its label the same way.

## Decision

The header is a `Wrap` (`spacing: 8`, `runSpacing: 4`,
`alignment: WrapAlignment.spaceBetween`, `crossAxisAlignment: center`). The
label keeps the card's full width and wraps its own text; the button drops
under it when the two do not share a line, and keeps its label, icon and tap
target. No German wording was shortened and no string changed.

The card is a disclosure: its details already scroll inside a capped box, so
a taller header moves the button into view instead of clipping it.

## Measured

Widget tests (`test/l10n/chat_widgets_german_test.dart`), the test font, a
320 pt card, German, longest wordings:

| State         | Before (Row)                           | After (Wrap)                        |
| ------------- | -------------------------------------- | ----------------------------------- |
| 1x, paused    | label 51.7 × 168 pt, button beside it  | label 296 × 42 pt, button under it  |
| 1x, recovered | label 19.5 × 1071 pt, button beside it | label 296 × 63 pt, button under it  |
| 2x, paused    | `RenderFlex overflowed by 119 px`      | label 296 × 129 pt, button under it |
| 2x, recovered | `RenderFlex overflowed by 183 px`      | label 296 × 301 pt, button under it |

The test font draws every glyph as a square, so it is wider than a real one
and wraps earlier; the before numbers are what the review found, not a
device rendering.

## Accepted

- At large text the button takes a second line under the label. The label is
  the sentence that explains the queue; the action keeps its full 44 pt
  target rather than shrinking to an ellipsis.
- The card grows with the header. At 2x the details scroll within their
  clamp, as they already did for a long prompt list.
- The English header keeps its one-line look.

## What could not be checked

- Real device rendering and proportional fonts: only the widget-test font was
  measured. At 1x with a proportional font the label and button share one
  line, as before; the change only removes the squeeze.
- Widths other than 320 pt (the review measured 360 and 390 before the fix).
- Dark mode and the Android/iOS platform chrome: the header uses no colour of
  its own, only the card's inherited text style.
