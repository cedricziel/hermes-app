# Chat result visualizations

## Design (done)

- Canvas: none available in this session (no Claude Design artifact tool in the harness). The
  decisions below are the record; a later pass may add a canvas for the wiring screen.
- Artboards: none. The catalog use cases are the visual record: chart (bar/line/area, one/two
  series, empty, one point, 200 points, negative, equal, large text), file tree (folders, churn,
  untrusted, depth cap with churn, empty, large text), Mermaid (TD, LR, shapes, labels, cycle, source
  fallback, wide at 320 pt).
- Decisions:
  - The chart is static. Nothing to animate, nothing that can ignore reduced motion.
  - Two series use `ColorScheme.primary` and `HermesChatColors.link`; the legend names both, so
    colour is never the only difference. Churn uses `+`/`-` before its colour.
  - The chart's accessible label is one sentence: series names, point count, the real minimum
    and maximum and the value-axis unit when one is set. No averages or trends.
  - Axis labels are text drawn by the painter at the app text scale; x labels are sampled and
    dropped when they would collide.
  - A file tree groups only paths that pass the trust check; anything absolute, `~`-led,
    drive-lettered or containing `..` becomes a separate untrusted row with its original text.
  - The Mermaid subset is small on purpose; everything else is source in a code block with a
    one-line note. There is no WebView, no JavaScript, no network.
  - The Mermaid summary names its node and edge labels. An edge label is ellipsised to a bounded
    width and its box is part of the layout, so it never sits under a node; a label on a
    layer-skipping edge or a self-loop is summary-only. A large diagram
    scrolls sideways and vertically in a capped panel; no zoom, pan or export.
- New components: `ChatChart`, `ChatFileTree`, `ChatMermaid` under
  `lib/src/chat/renderers/`. Closest existing pieces: `UsageChart` for painted axes,
  `MiddleEllipsisText` for file names, `HermesCodeBlock` for the Mermaid fallback.

## Brief

Who: a person reading a chat reply that produced a numeric series, a set of changed paths or a
flowchart. They want the shape, not the raw payload. The widgets sit inside a result card in the
transcript, on every platform, phone and desktop.

Accessibility: one summary label per chart and per diagram; signs and words carry status; text
scales with no cap; no motion. A source that cannot be drawn is still readable as text.

The wiring lane owns detection and the card around these widgets.
