# Spec Delta

## Purpose

Draws a chat's structured result — a numeric series, a set of changed file paths or a Mermaid
flowchart — as a native, readable picture instead of a wall of JSON, diff or Mermaid source. The
renderers are plain widgets over local data and are registered by a later change.

## ADDED Requirements

### Requirement: Chart kinds and data

A chart renderer SHALL draw one or two named series as bars, a line or an area. It SHALL accept
between 0 and 200 points per series, show an empty state at 0 points, draw a single point as a
bar or a dot, and place the zero line so negative values render below it. All-equal values SHALL
produce a flat but visible plot. A series with fewer points than its siblings SHALL draw only what
it has.

#### Scenario: No data

- **WHEN** a chart is built with no series or only empty series
- **THEN** it shows an empty state and draws no axes

#### Scenario: One point

- **WHEN** a bar or line chart has one point
- **THEN** the bar or dot is visible and no line is drawn between two points that do not exist

#### Scenario: Two hundred points

- **WHEN** a chart has 200 points
- **THEN** it draws every point and labels only a subset of the x axis that fits

#### Scenario: Negative and all-equal values

- **WHEN** a series is `[-4, -1, -9]` or every value is `7`
- **THEN** the plot keeps a zero baseline and stays visible, and no value is invented

### Requirement: Chart axes, legend and text scale

A chart SHALL show optional x-axis labels and an optional value-axis label, and an optional legend
naming its series. Text SHALL follow the app's text scale with no cap, and a label that no longer
fits SHALL be omitted rather than clipped to unreadability. A chart SHALL not animate unless the
platform's reduced-motion setting allows it.

#### Scenario: Large text

- **WHEN** the text scale is 2× at 320 pt wide
- **THEN** labels are drawn at that size or dropped, and no layout overflow occurs

#### Scenario: No legend

- **WHEN** the legend is turned off
- **THEN** the series names remain in the chart's accessible summary

### Requirement: Chart accessible summary

A chart SHALL expose one accessible image label naming its series, the real minimum and maximum of
its data and the value-axis unit when one is set. It SHALL not state totals, averages, trends or
any value not present in the input.

#### Scenario: A two-series summary

- **WHEN** a chart holds "Revenue" and "Costs" between 10 and 90
- **THEN** its label names both series and says the values run from 10 to 90

### Requirement: File tree construction

A file tree SHALL be built from a flat list of paths with an added and a removed count. It SHALL
group shared parent folders, aggregate a folder's counts from its files, merge duplicate paths,
and show a summary of files changed and total additions and removals. It SHALL show at most 300
changed paths and 12 path levels (folder rows are additional), and state how many paths it left
out.

#### Scenario: Folders are shared

- **WHEN** the input holds `lib/a.dart` and `lib/src/b.dart`
- **THEN** one `lib` folder holds both, and its counts are their sum

#### Scenario: The caps

- **WHEN** the input holds 320 changed paths or a path deeper than 12 levels
- **THEN** the extra paths are counted in a "not shown" line and the tree stays bounded

#### Scenario: The same path twice

- **WHEN** a path appears in two input rows
- **THEN** one row shows the summed counts

### Requirement: Untrusted file paths

A path that is absolute, starts with `~` or a drive letter, or contains a `..` segment SHALL be
rendered as an untrusted row outside the folder tree, with its original text. It SHALL not create
a folder, escape the tree's root or be joined with another path.

#### Scenario: A path escapes the root

- **WHEN** a change names `../../etc/passwd`
- **THEN** one untrusted row shows that text, and no folder above the root appears

#### Scenario: An absolute path

- **WHEN** a change names `/etc/hosts` or `C:\Windows\system.ini`
- **THEN** it is an untrusted row, not a tree entry

### Requirement: File tree display

Each file row SHALL show its name, its added and removed counts with a `+` and a `-`, and a name
too long for the row SHALL be cut in the middle so its end stays. Status SHALL not be conveyed by
colour alone. The renderer SHALL fetch nothing and open nothing.

#### Scenario: A long name

- **WHEN** a file name does not fit a 320 pt row
- **THEN** its middle is replaced by an ellipsis and its end remains visible

#### Scenario: No churn

- **WHEN** a file has 0 additions and 0 removals
- **THEN** it shows no churn figures and is still listed

### Requirement: Mermaid subset

A Mermaid renderer SHALL parse and draw `flowchart` or `graph` with direction `TD`, `TB` or `LR`;
nodes written as `id[text]`, `id(text)` or `id{text}` or as a bare id; and edges `-->`, `---` and
`-.->` with an optional `|label|`, including a chain such as `A --> B --> C`. Only `-->` and
`-.->` SHALL end in an arrowhead; `---` is an open link. It SHALL ignore `subgraph`/`end`,
comments and styling lines. It SHALL render node and edge labels as plain text and execute
nothing.

#### Scenario: A top-down flow

- **WHEN** the source is `flowchart TD` with `A[Start] -->|ok| B{Done?}` and `B --> C`
- **THEN** three nodes are drawn top-down with the labelled edge and the diamond shape

#### Scenario: Left to right and dashed

- **WHEN** the source is `graph LR` with `A -.-> B`
- **THEN** the diagram runs left to right and that edge is dashed

#### Scenario: A subgraph is ignored

- **WHEN** the source wraps its nodes in `subgraph one` and `end`
- **THEN** the nodes and edges inside are still drawn, with no group drawn around them

### Requirement: Mermaid drawable limits

A source with more than 80 nodes or more than 160 edges SHALL be shown as its original text in a
code block with the fallback note, as unsupported syntax is, so a caller can tell a supported
source from a drawable graph.

#### Scenario: A graph above the limits

- **WHEN** a supported source declares 81 nodes or 161 edges
- **THEN** the app shows the original source in a code block instead of a diagram

### Requirement: Mermaid edge labels

An edge label SHALL be drawn as plain text at a bounded width, with an ellipsis when it is longer.
The label's box SHALL be part of the layout, so the gap between layers holds it and it never sits
under a node. A label on an edge that skips a layer, or on a self-loop, SHALL NOT be drawn; the
summary SHALL still name it.

#### Scenario: A long label in a left-to-right flow

- **WHEN** an edge label is wider than the gap between its nodes
- **THEN** it is ellipsised to the bounded width and the layout widens the gap to hold its box

#### Scenario: A label on an edge that skips a layer

- **WHEN** an edge runs from the first to the third layer
- **THEN** its label is left off the canvas and the summary still names it

### Requirement: Mermaid fallback

A source the renderer cannot parse SHALL be shown as its original text in a plain code block with
a short note that the diagram could not be drawn. The app SHALL draw no partial or broken canvas
for it.

#### Scenario: Unsupported syntax

- **WHEN** the source is a sequence diagram or an unsupported direction
- **THEN** the original source is shown as code with the note

#### Scenario: An unfinished diagram

- **WHEN** the last edge of a streaming result has no target yet
- **THEN** the source is shown as code until it parses

### Requirement: Mermaid layout

The flowchart layout SHALL be deterministic for one source and cycle-safe: a cycle SHALL not hang
or duplicate a node. Nodes SHALL be placed in layers by their edges, and the diagram SHALL scroll
horizontally when it is wider than its 320 pt container. Node and edge text SHALL follow the app's
text scale. An edge that skips a layer SHALL be drawn as a straight line and MAY pass under an
intermediate node; its label is not drawn.

#### Scenario: The same source twice

- **WHEN** one source is laid out twice
- **THEN** both layouts have the same node positions

#### Scenario: A cycle

- **WHEN** the source is `flowchart TD` with `A --> B` and `B --> A`
- **THEN** both nodes are drawn once and the layout finishes

#### Scenario: Too wide for a phone

- **WHEN** a wide diagram is shown at 320 pt
- **THEN** it stays readable and scrolls sideways instead of overflowing

### Requirement: Renderers are presentational only

Each renderer SHALL take plain immutable data and SHALL use no controller, repository, route,
gateway call, WebView, JavaScript or network image. The renderers SHALL add no telemetry, store
nothing and register themselves nowhere; a later change decides where they appear.

#### Scenario: No network

- **WHEN** a renderer is built
- **THEN** no request is made and no web view is created

#### Scenario: Nothing is stored

- **WHEN** a renderer is disposed
- **THEN** nothing of its input was written to a preference, breadcrumb, log or disk
