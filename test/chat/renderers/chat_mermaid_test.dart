import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/renderers/chat_mermaid.dart';
import 'package:hermes_app/src/widgets/hermes_code_block.dart';
import 'package:material_ui/material_ui.dart';

import 'renderer_host.dart';

const _style = TextStyle(fontSize: 13);

MermaidLayout _layout(MermaidDiagram diagram, {double scale = 1}) =>
    layoutMermaid(
      diagram,
      textStyle: _style,
      textScaler: TextScaler.linear(scale),
    );

void main() {
  group('parseMermaid', () {
    test('parses a top-down flow with shapes and a labelled edge', () {
      final diagram = parseMermaid(
        'flowchart TD\n'
        'A[Start] -->|ok| B{Done?}\n'
        'B --> C[End]\n',
      );
      expect(diagram, isNotNull);
      expect(diagram!.direction, MermaidDirection.topDown);
      expect(diagram.nodes.map((node) => node.id), ['A', 'B', 'C']);
      expect(diagram.nodes.map((node) => node.label), [
        'Start',
        'Done?',
        'End',
      ]);
      expect(diagram.nodes.map((node) => node.shape), [
        MermaidNodeShape.rectangle,
        MermaidNodeShape.diamond,
        MermaidNodeShape.rectangle,
      ]);
      expect(diagram.edges, hasLength(2));
      expect(diagram.edges.first.label, 'ok');
    });

    test('parses left to right, rounded and dashed forms', () {
      final diagram = parseMermaid(
        'graph LR\n'
        'A(Yes) -.-> B\n'
        'B --- C\n',
      );
      expect(diagram, isNotNull);
      expect(diagram!.direction, MermaidDirection.leftRight);
      expect(diagram.nodes.first.shape, MermaidNodeShape.rounded);
      expect(diagram.edges.first.dashed, isTrue);
      expect(diagram.edges.last.dashed, isFalse);
    });

    test('marks an open link as having no arrowhead', () {
      final open = parseMermaid('flowchart TD\nA --- B')!;
      expect(open.edges.single.arrow, isFalse);
      final arrow = parseMermaid('flowchart TD\nA --> B')!;
      expect(arrow.edges.single.arrow, isTrue);
      final dashed = parseMermaid('flowchart TD\nA -.-> B')!;
      expect(dashed.edges.single.arrow, isTrue);
    });

    test('parses a chain into one edge per hop', () {
      final diagram = parseMermaid('flowchart TB\nA --> B --> C');
      expect(diagram, isNotNull);
      expect(diagram!.nodes, hasLength(3));
      expect(diagram.edges, hasLength(2));
      expect(diagram.edges.first.from, 'A');
      expect(diagram.edges.first.to, 'B');
      expect(diagram.edges.last.from, 'B');
      expect(diagram.edges.last.to, 'C');
    });

    test('ignores subgraphs, comments and styling', () {
      final diagram = parseMermaid(
        'flowchart TD\n'
        '%% a comment\n'
        'subgraph one\n'
        'A --> B\n'
        'end\n'
        'style A fill:#fff\n'
        'classDef big font-size:20px\n',
      );
      expect(diagram, isNotNull);
      expect(diagram!.nodes, hasLength(2));
      expect(diagram.edges, hasLength(1));
    });

    test('a bare node keeps its id as the label', () {
      final diagram = parseMermaid('flowchart TD\nA');
      expect(diagram, isNotNull);
      expect(diagram!.nodes.single.id, 'A');
      expect(diagram.nodes.single.label, 'A');
    });

    test('an empty header is a diagram with no nodes', () {
      final diagram = parseMermaid('flowchart TD');
      expect(diagram, isNotNull);
      expect(diagram!.nodes, isEmpty);
    });

    test('refuses what it cannot draw', () {
      expect(parseMermaid(''), isNull);
      expect(parseMermaid('flowchart RL\nA --> B'), isNull);
      expect(parseMermaid('sequenceDiagram\nA->>B: hi'), isNull);
      expect(parseMermaid('flowchart TD\nA -->'), isNull);
      expect(parseMermaid('flowchart TD\nA -- text --> B'), isNull);
      expect(parseMermaid('flowchart TD\nA[[circle]]'), isNull);
    });

    test('caps a graph that is too large', () {
      expect(kMermaidMaxNodes, 80);
      expect(kMermaidMaxEdges, 160);
      final tooManyNodes = [
        'flowchart TD',
        for (var i = 0; i < kMermaidMaxNodes; i++) 'N$i --> N${i + 1}',
      ].join('\n');
      expect(parseMermaid(tooManyNodes), isNull);
      final tooManyEdges = [
        'flowchart TD',
        for (var i = 0; i <= kMermaidMaxEdges; i++) 'A --> B',
      ].join('\n');
      expect(parseMermaid(tooManyEdges), isNull);
    });
  });

  group('layoutMermaid', () {
    test('is deterministic for one source', () {
      final diagram = parseMermaid(
        'flowchart TD\nA --> B\nA --> C\nB --> D\nC --> D',
      )!;
      final first = _layout(diagram);
      final second = _layout(diagram);
      expect(first.size, second.size);
      for (var i = 0; i < first.nodes.length; i++) {
        expect(first.nodes[i].rect, second.nodes[i].rect);
        expect(first.nodes[i].rank, second.nodes[i].rank);
      }
    });

    test('lays a top-down flow out downwards and a left-right one across', () {
      final down = _layout(parseMermaid('flowchart TD\nA --> B')!);
      final across = _layout(parseMermaid('graph LR\nA --> B')!);
      final downById = {for (final p in down.nodes) p.node.id: p.rect};
      final acrossById = {for (final p in across.nodes) p.node.id: p.rect};
      expect(downById['A']!.center.dy, lessThan(downById['B']!.center.dy));
      expect(acrossById['A']!.center.dx, lessThan(acrossById['B']!.center.dx));
    });

    test('finishes on a cycle with each node once', () {
      final layout = _layout(parseMermaid('flowchart TD\nA --> B\nB --> A')!);
      expect(layout.nodes, hasLength(2));
      expect(layout.size.width, greaterThan(0));
      expect(layout.size.height, greaterThan(0));
      expect(
        layout.nodes.map((placement) => placement.rect).toSet(),
        hasLength(2),
      );
    });

    test('reserves the box of a long edge label in a left-right flow', () {
      final diagram = parseMermaid(
        'flowchart LR\n'
        'A[Start] -->|a label that is much longer than yes| B[End]',
      )!;
      final layout = layoutMermaid(
        diagram,
        textStyle: _style,
        edgeLabelStyle: _style,
        textScaler: TextScaler.linear(2),
      );
      final a = layout.nodes.firstWhere((p) => p.node.id == 'A').rect;
      final b = layout.nodes.firstWhere((p) => p.node.id == 'B').rect;
      expect(b.left - a.right, greaterThanOrEqualTo(kMermaidMaxEdgeLabelWidth));
      final label = layout.labels.single;
      expect(label.rect.left, greaterThanOrEqualTo(0));
      expect(label.rect.right, lessThanOrEqualTo(layout.size.width));
      for (final node in layout.nodes) {
        expect(label.rect.overlaps(node.rect), isFalse);
      }
    });

    test('reserves a long top-down edge label in the layout', () {
      final diagram = parseMermaid(
        'flowchart TD\n'
        'A -->|deploys to production after the review passes| B',
      )!;
      final layout = layoutMermaid(
        diagram,
        textStyle: _style,
        edgeLabelStyle: _style,
        textScaler: TextScaler.linear(2),
      );
      final label = layout.labels.single;
      expect(label.rect.left, greaterThanOrEqualTo(0));
      expect(label.rect.right, lessThanOrEqualTo(layout.size.width));
      expect(label.rect.top, greaterThanOrEqualTo(0));
      expect(label.rect.bottom, lessThanOrEqualTo(layout.size.height));
      for (final node in layout.nodes) {
        expect(label.rect.overlaps(node.rect), isFalse);
      }
    });

    test('drops a rank-skipping edge label from the canvas', () {
      final diagram = parseMermaid(
        'flowchart TD\n'
        'A --> B\n'
        'B --> C\n'
        'A -->|skip this layer| C',
      )!;
      final layout = layoutMermaid(
        diagram,
        textStyle: _style,
        textScaler: TextScaler.linear(1),
      );
      expect(
        layout.labels.where((label) => label.text.contains('skip')),
        isEmpty,
      );
    });

    test('reserves the box of a self-loop', () {
      final diagram = parseMermaid('flowchart TD\nA --> A')!;
      final layout = layoutMermaid(
        diagram,
        textStyle: _style,
        textScaler: TextScaler.linear(2),
      );
      final node = layout.nodes.single.rect;
      expect(node.right + 28, lessThanOrEqualTo(layout.size.width));
      expect(node.top - 28, greaterThanOrEqualTo(0));
    });

    test('a diamond edge leaves at the diamond edge', () {
      final rect = Rect.fromLTWH(0, 0, 100, 60);
      final right = mermaidBoundary(
        rect,
        const Offset(150, 30),
        MermaidNodeShape.diamond,
      );
      expect(right.dx, closeTo(100, 0.001));
      expect(right.dy, closeTo(30, 0.001));
      final diagonal = mermaidBoundary(
        rect,
        const Offset(150, 90),
        MermaidNodeShape.diamond,
      );
      final ratio =
          (diagonal.dx - 50).abs() / 50 + (diagonal.dy - 30).abs() / 30;
      expect(ratio, closeTo(1, 0.001));
    });

    test('grows with a larger text scale', () {
      final diagram = parseMermaid('flowchart LR\nA --> B')!;
      final normal = _layout(diagram);
      final doubled = _layout(diagram, scale: 2);
      expect(doubled.size.width, greaterThan(normal.size.width));
      expect(doubled.size.height, greaterThan(normal.size.height));
    });
  });

  group('ChatMermaid', () {
    testWidgets('draws a valid diagram and names it for a reader', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        rendererHost(
          const ChatMermaid(
            source: 'flowchart TD\nA[Start] -->|ok| B{Done?}\nB --> C',
          ),
          width: 320,
          textScale: 2,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        find.descendant(
          of: find.byType(ChatMermaid),
          matching: find.byType(CustomPaint),
        ),
        findsWidgets,
      );
      try {
        final label = tester.getSemantics(find.byType(ChatMermaid)).label;
        expect(label, contains('Flowchart:'));
        expect(label, contains('3 nodes'));
        expect(label, contains('2 edges'));
        expect(label, contains('Start'));
        expect(label, contains('Done?'));
        expect(label, contains('ok'));
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('falls back to the source with a note', (tester) async {
      await tester.pumpWidget(
        rendererHost(
          const ChatMermaid(source: 'sequenceDiagram\nA->>B: hi'),
          width: 320,
          textScale: 2,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        find.text(
          "This diagram couldn't be drawn. Showing the Mermaid source.",
        ),
        findsOneWidget,
      );
      expect(find.byType(HermesCodeBlock), findsOneWidget);
    });

    testWidgets('shows an empty state for a header with no nodes', (
      tester,
    ) async {
      await tester.pumpWidget(
        rendererHost(const ChatMermaid(source: 'flowchart TD')),
      );
      expect(find.text('This diagram is empty'), findsOneWidget);
    });

    testWidgets('scrolls a wide diagram at 320 pt and 2x text', (tester) async {
      final source = [
        'graph LR',
        for (var i = 0; i < 8; i++) 'N$i --> N${i + 1}',
      ].join('\n');
      await tester.pumpWidget(
        rendererHost(ChatMermaid(source: source), width: 320, textScale: 2),
      );
      expect(tester.takeException(), isNull);
      final scrolls = tester
          .widgetList<SingleChildScrollView>(
            find.descendant(
              of: find.byType(ChatMermaid),
              matching: find.byType(SingleChildScrollView),
            ),
          )
          .toList();
      expect(
        scrolls.any((scroll) => scroll.scrollDirection == Axis.horizontal),
        isTrue,
      );
    });

    testWidgets('bounds a tall diagram and scrolls it vertically', (
      tester,
    ) async {
      final source = [
        'flowchart TD',
        for (var i = 0; i < 40; i++) 'N$i --> N${i + 1}',
      ].join('\n');
      await tester.pumpWidget(
        rendererHost(ChatMermaid(source: source), width: 320, textScale: 3),
      );
      expect(tester.takeException(), isNull);
      final scrolls = tester
          .widgetList<SingleChildScrollView>(
            find.descendant(
              of: find.byType(ChatMermaid),
              matching: find.byType(SingleChildScrollView),
            ),
          )
          .toList();
      expect(
        scrolls.any((scroll) => scroll.scrollDirection == Axis.vertical),
        isTrue,
      );
      expect(tester.getSize(find.byType(ChatMermaid)).height, lessThan(600));
    });

    testWidgets('names a skipped edge label in the summary', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        rendererHost(
          const ChatMermaid(
            source: 'flowchart TD\nA --> B\nB --> C\nA -->|skip this layer| C',
          ),
          width: 320,
          textScale: 2,
        ),
      );
      try {
        final label = tester.getSemantics(find.byType(ChatMermaid)).label;
        expect(label, contains('skip this layer'));
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('an open link paints no arrowhead', (tester) async {
      final arrow = await _paintedPixels(tester, 'flowchart TD\nA --> B');
      final open = await _paintedPixels(tester, 'flowchart TD\nA --- B');
      expect(open, lessThan(arrow));
    });

    testWidgets('draws a cycle without failing', (tester) async {
      await tester.pumpWidget(
        rendererHost(
          const ChatMermaid(source: 'flowchart TD\nA --> B\nB --> A'),
          width: 320,
          textScale: 2,
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });
}

Future<int> _paintedPixels(WidgetTester tester, String source) async {
  await tester.pumpWidget(
    rendererHost(ChatMermaid(source: source), width: 320, textScale: 2),
  );
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(chatMermaidPlotBoundaryKey),
  );
  final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 1));
  final data = await tester.runAsync(() => image!.toByteData());
  final bytes = data!.buffer.asUint8List();
  var painted = 0;
  for (var i = 0; i + 3 < bytes.length; i += 4) {
    if (bytes[i + 3] != 0) painted++;
  }
  image?.dispose();
  return painted;
}
