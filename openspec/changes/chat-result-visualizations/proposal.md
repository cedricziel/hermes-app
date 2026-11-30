# Proposal

## Why

A chat reply can carry a table of numbers, a list of changed files or a Mermaid diagram, but the
app draws every tool and text result as JSON, a diff or a code block. The one thing a person wants
from such a result — the shape of the data — is the hardest to see. The text is already in the
message; no server-side change is needed.

## What Changes

- **Three result renderers**, each a plain widget over a small model and callbacks, with no
  controller and no repository:
  - a **chart** (bar, line or area, one or two series, optional axis labels and legend) that reads
    sensibly at 0, 1 and 200 points, with negative and all-equal values;
  - a **file tree** built from a flat list of changed paths and their add/remove counts, with
    folders, per-file churn, a summary, a path cap, a depth cap and a separate untrusted row for a
    path that escapes the root;
  - a **Mermaid flowchart** renderer for the common subset (`flowchart TD|TB|LR`, `graph TD|LR`,
    `[text]`, `(text)`, `{text}` nodes; `-->`, `---`, `-.->` edges with optional `|labels|`;
    chains; subgraphs ignored), drawn natively, with the original source in a plain code block and
    a short note when the source does not parse.
- **A catalog first**: every state of each renderer is a Widgetbook use case in light and dark,
  at phone and desktop width, and at 2× text.
- **Strings in the ARBs**: new `chatRenderers*` keys in English and German.

Non-goals:

- Registering the renderers in the chat transcript, a tool-body registry or `chat_builders.dart`.
  That wiring is a separate change and owns detection, data extraction and fallbacks.
- A charting, diagram or WebView dependency. The chart and the flowchart are drawn by this app.
- Executing, fetching or rendering any remote content. A file tree path is text; a Mermaid diagram
  is a local parser; a chart is numbers already in the message.
- Pie, scatter, stacked or multi-axis charts, live/streaming chart animation, zooming, panning or
  exporting a renderer's image.
- Any REST route or gateway RPC, and any change to the pinned Hermes revision.

## Capabilities

### New Capabilities

- `chat-result-visualizations`: what the chart, the file tree and the Mermaid flowchart render,
  their data limits, what happens to input they cannot represent, and what they must never do
  (network, WebView, invented data).

### Modified Capabilities

None. The transcript keeps rendering results exactly as today until the separate wiring change.

## Impact

- Code: `lib/src/chat/renderers/` (the three widgets and their pure models), Widgetbook use cases
  in `widgetbook/chat_renderer_use_cases.dart` and one directory entry, strings in
  `lib/l10n/arb/`. No repository, controller, route or gateway call.
- Dependency: none.
- Platforms: all five and watchOS — plain Flutter widgets. No native, entitlement or project
  change.
- Security and privacy: every input is untrusted text or numbers. Nothing is executed, fetched or
  rendered as HTML. A path is displayed as text only and a path that escapes the root is shown as
  an untrusted row, never as a folder hierarchy. No telemetry: nothing here crosses a boundary or
  records an outcome; the widgets hold no state and write nothing.
- Delivery: one PR, `feat(chat): result visualizations`.
