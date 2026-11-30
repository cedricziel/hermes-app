# Design

## Context

The chat transcript already has a tool-body registry and a set of cards (JSON tree, rows table,
diff, images, code), but no renderer for a chart, a changed-path list or a Mermaid flowchart. Tool
results reach those cards as untyped JSON or text; the renderers here take a small, typed model so
the wiring change can map whatever the server sent onto one of them. Nothing on the pinned gateway
contract has to change. See `proposal.md` for why the feature exists.

## Goals / Non-Goals

Goals: three deterministic, testable widgets with plain inputs, readable at 320 pt and 2× text,
with no dependency, no WebView and no network.

Non-goals: detection (deciding that a tool result is a chart, a file tree or a Mermaid diagram),
registration in `chat_builders.dart`, `chat_message_mapper.dart`, `tool_call_bodies.dart` or a
registry, and a data extractor from a particular tool's JSON. The wiring change owns those.

## Decisions

**Plain models, one widget per renderer.** `ChatChart` takes a kind and one or two
`ChatChartSeries`; `ChatFileTree` takes `ChatFileChange`s; `ChatMermaid` takes the source text.
Every model is immutable, every callback-free widget is a `StatelessWidget`, and the only state
is a `ScrollController`-free `SingleChildScrollView` for a wide flowchart. A plain model is what
lets a catalog use case and a widget test build each state without a controller.

**Charts are painted, not composed.** A `CustomPainter` draws the plot, axes and labels into one
canvas; the legend, the empty state and the accessible label are ordinary widgets around it. A
`ChatChartBounds` computes the value range (including negatives and an all-equal range) once per
build, so the painter, the axis labels and the semantics use the same real numbers. There is no
animation at all, which trivially satisfies the reduced-motion rule and keeps a streaming rebuild
cheap. Text is measured with the `MediaQuery` text scaler; x labels are sampled to the count that
fits, never drawn on top of each other.

**File paths are never trusted.** `ChatFileTreeModel.fromChanges` normalises separators, rejects a
path that is absolute, `~`-led, drive-lettered or has a `..` segment, and keeps those as
`untrusted` rows outside the tree. The tree is built from at most 300 changed paths (in input
order) and at most 12 segments; deeper and later entries are counted, not drawn, and folder rows
are additional. Names are rendered through `MiddleEllipsisText`, so the end that tells files
apart stays. The widget reads no path from disk and makes no request.

**Mermaid is a parser, not a runtime.** `parseMermaid` accepts the documented subset line by line
and returns `null` on anything else; `ChatMermaid` then shows the original source in
`HermesCodeBlock` with one note. No HTML, JavaScript or network is involved. `layoutMermaid` ranks
nodes deterministically by a DFS over the edges with a visiting set (a back edge is skipped, so a
cycle cannot loop), lays out layers with measured node boxes, and reserves the bounded box of an
edge label in the gap between layers; a label on an edge that skips a layer, or on a self-loop,
is kept in the summary and not drawn. A self-loop is drawn as an extra curve; a cycle's edges are
laid out like any other edges. A graph over 80 nodes or 160 edges is treated as unsupported and
shows its source. Known limit: an edge that skips a layer is a straight line and may pass under an
intermediate node; its label is summary-only. The result sits in a horizontal scroll view so a wide
graph scrolls at 320 pt instead of overflowing.

**Tokens only.** Colours come from `ColorScheme`, `HermesColors` and `HermesChatColors`; text
styles from the `TextTheme` with no literal `fontSize`; paddings and radii from the style scale.
Each string is a `chatRenderer*` ARB key in English and German. Status (add/remove, untrusted) is
carried by a word or a sign as well as colour.

**Telemetry.** None. The renderers cross no boundary, start no work and record no outcome; a span,
log event or breadcrumb would only carry content that must not be recorded. The wiring change may
add a breadcrumb when a reader opens a renderer, and owns that decision.

**Invariants.** Privacy: input text, paths, node labels and numbers are never logged, stored or
put in a preference; the chart summary contains only the series names, the data's real range and
the value-axis unit, and the flowchart summary only its counts, node labels and edge labels.
Platforms: all five and watchOS; no native entitlement, manifest or Xcode change. API layering
untouched (no call). Dependency rule: no new package. Catalog rule: use cases before any wiring.

## Risks / Trade-offs

- **A parser difference falls back.** The Mermaid subset is deliberately small; unsupported
  syntax shows source rather than a wrong picture.
- **A 300-file tree is tall.** The cap keeps it bounded, and the "not shown" line says what was
  left out. Collapsing folders is a later, stateful decision.
- **Diamond labels are wider than the text.** The layout grows the diamond around its label, so a
  long label makes a wide graph that scrolls rather than a clipped one.
- **No chart animation.** A static chart is less lively but never ignores reduced motion and
  repaints cheaply while a reply streams.

## Migration Plan

Pure rendering, no stored state, no route: it ships and rolls back with the app version.

## Open Questions

None blocking. The wiring change decides which tool result maps to which renderer and what its
fallback is.
