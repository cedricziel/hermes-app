# Tasks

## 1. Chart

- [x] 1.1 Add `test/chat/renderers/chat_chart_test.dart` first: `ChatChartBounds` across empty,
      0-point, 1-point, 200-point, negative and all-equal series; widget builds at 320 pt and 2×
      text without overflow; the accessible label names both series and the real range.
- [x] 1.2 Add `lib/src/chat/renderers/chat_chart.dart`: `ChatChartKind`, `ChatChartSeries`,
      `ChatChartBounds` and `ChatChart` with bar, line and area painters, optional x labels, value
      axis label and legend, and a no-data state.
- [x] 1.3 Add `chatRenderersChart*` keys to `app_en.arb` and `app_de.arb` (chart summary, no data,
      series name label), with translator descriptions.

## 2. File tree

- [x] 2.1 Add `test/chat/renderers/chat_file_tree_test.dart` first: shared folders and summed
      folder churn, duplicate paths, the 300-path and 12-level caps with the "not shown" count,
      `..`, absolute, `~` and drive-letter paths as untrusted rows, and middle-ellipsised names at
      320 pt and 2× text.
- [x] 2.2 Add `lib/src/chat/renderers/chat_file_tree.dart`: `ChatFileChange`, `ChatFileTreeEntry`,
      `ChatFileTreeModel` (pure parsing, caps, aggregation, untrusted rows) and `ChatFileTree`
      (summary, folder and file rows, churn with signs, empty state).
- [x] 2.3 Add `chatRenderersFiles*` keys to both ARBs.

## 3. Mermaid

- [x] 3.1 Add `test/chat/renderers/chat_mermaid_test.dart` first: `parseMermaid` for `TD`/`TB`/`LR`,
      `graph`, all three node shapes, all three edges, edge labels, chains, `subgraph` ignored and
      comments; `null` for a sequence diagram, an unsupported direction, a dangling edge and an
      over-cap graph; `layoutMermaid` deterministic and cycle-safe; widget fallback shows the
      source as code with the note; wide graphs scroll at 320 pt and 2× text.
- [x] 3.2 Add `lib/src/chat/renderers/chat_mermaid.dart`: the parser, the layout and `ChatMermaid`
      (native painter, horizontal scroll, source fallback through `HermesCodeBlock`).
- [x] 3.3 Add `chatRenderersMermaid*` keys to both ARBs.

## 4. Catalog

- [x] 4.1 Add `widgetbook/chat_renderer_use_cases.dart` with every state of each renderer, and a
      `chatRendererNode()`; list it in `widgetbook/directories.dart`.
- [x] 4.2 Run `flutter test test/widgetbook_test.dart -j 1 --name '^Chat renderers / '`.

## 5. No-network guard and wrap-up

- [x] 5.1 Add a test that scans `lib/src/chat/renderers/` for `WebView`, `Image.network`,
      `NetworkImage`, an `http` URL or `dart:io`, and asserts none is used.
- [x] 5.2 Prove the two behaviours with a reverted fix: remove the `..` rejection and watch the
      untrusted test fail; remove the back-edge guard and watch the cycle test fail (or hang); put
      each back.
- [x] 5.3 Update `docs/architecture/chat.md` with a line naming the renderers and the
      presentational-only rule, and add any new skill knowledge if a workflow repeated.
- [x] 5.4 Verify: `dart format --output=none --set-exit-if-changed .`, `flutter analyze`,
      `flutter test test/chat/renderers test/l10n test/architecture`, and the catalog test for the
      new folder. Do not wire the renderers into the transcript in this change.
