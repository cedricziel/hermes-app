import 'dart:math' as math;

import 'package:gpt_markdown/gpt_markdown.dart' show CodeBlockStyle;
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../theme/hermes_theme.dart';
import '../../widgets/hermes_code_block.dart';
import 'renderer_theme.dart';

/// The direction a parsed Mermaid flowchart runs in.
enum MermaidDirection { topDown, leftRight }

enum MermaidNodeShape { rectangle, rounded, diamond }

@immutable
class MermaidNode {
  const MermaidNode({
    required this.id,
    required this.label,
    required this.shape,
  });

  final String id;
  final String label;
  final MermaidNodeShape shape;
}

@immutable
class MermaidEdge {
  const MermaidEdge({
    required this.from,
    required this.to,
    this.label = '',
    this.dashed = false,
    this.arrow = true,
  });

  final String from;
  final String to;
  final String label;
  final bool dashed;

  /// Whether the edge ends in an arrowhead. `---` is an open link.
  final bool arrow;
}

@immutable
class MermaidDiagram {
  const MermaidDiagram({
    required this.direction,
    required this.nodes,
    required this.edges,
  });

  final MermaidDirection direction;
  final List<MermaidNode> nodes;
  final List<MermaidEdge> edges;
}

/// The most nodes and edges a diagram may hold before the source is shown
/// instead. A larger graph is likely a paste of a whole file, not a diagram.
const int kMermaidMaxNodes = 80;
const int kMermaidMaxEdges = 160;

/// The widest an edge label may be drawn before it is ellipsised. The layout
/// reserves this box, so a long label never sits under a node.
const double kMermaidMaxEdgeLabelWidth = 140;

/// The key of the diagram's plot boundary, so a test can read what the
/// painter actually drew.
const Key chatMermaidPlotBoundaryKey = ValueKey('chat-mermaid-plot');

/// One node's place in a laid-out diagram.
@immutable
class MermaidPlacement {
  const MermaidPlacement({
    required this.node,
    required this.rect,
    required this.rank,
    required this.order,
  });

  final MermaidNode node;
  final Rect rect;
  final int rank;
  final int order;
}

/// A label the layout reserved room for and the painter draws. Edges that
/// skip a layer, and self-loops, keep their label in the summary only.
@immutable
class MermaidEdgeLabel {
  const MermaidEdgeLabel({required this.text, required this.rect});

  final String text;
  final Rect rect;
}

/// A deterministic layout of a parsed diagram.
@immutable
class MermaidLayout {
  const MermaidLayout({
    required this.size,
    required this.nodes,
    required this.direction,
    this.labels = const [],
  });

  final Size size;
  final List<MermaidPlacement> nodes;
  final MermaidDirection direction;
  final List<MermaidEdgeLabel> labels;
}

final _header = RegExp(
  r'^(flowchart|graph)\s+(TD|TB|LR)$',
  caseSensitive: false,
);

final _nodeId = RegExp(r'^[A-Za-z0-9_]+');

/// Parses the supported Mermaid flowchart subset, or returns null.
///
/// Supported: `flowchart`/`graph` with `TD`, `TB` or `LR`; nodes `id`,
/// `id[text]`, `id(text)` and `id{text}`; edges `-->`, `---` and `-.->` with an
/// optional `|label|`; chains such as `A --> B --> C`. Lines for a subgraph,
/// `end`, comments and styling are ignored. Every other form returns null, so
/// the caller shows the source instead of a broken picture.
MermaidDiagram? parseMermaid(String source) {
  MermaidDirection? direction;
  final nodes = <String, _NodeDraft>{};
  final order = <String>[];
  final edges = <MermaidEdge>[];
  var started = false;
  for (final raw in source.split('\n')) {
    var line = raw;
    final comment = line.indexOf('%%');
    if (comment >= 0) line = line.substring(0, comment);
    line = line.trim();
    if (line.isEmpty) continue;
    if (!started) {
      if (line.endsWith(';')) {
        line = line.substring(0, line.length - 1).trim();
      }
      final header = _header.firstMatch(line);
      if (header == null) return null;
      direction = header.group(2)!.toUpperCase() == 'LR'
          ? MermaidDirection.leftRight
          : MermaidDirection.topDown;
      started = true;
      continue;
    }
    final lower = line.toLowerCase();
    if (lower == 'end' ||
        lower == 'subgraph' ||
        lower.startsWith('subgraph ')) {
      continue;
    }
    if (lower.startsWith('direction ')) continue;
    if (_ignored.hasMatch(lower)) continue;
    for (final part in line.split(';')) {
      final statement = part.trim();
      if (statement.isEmpty) continue;
      if (!_parseStatement(statement, nodes, order, edges)) return null;
    }
  }
  if (!started) return null;
  return MermaidDiagram(
    direction: direction!,
    nodes: [
      for (final id in order)
        MermaidNode(id: id, label: nodes[id]!.label, shape: nodes[id]!.shape),
    ],
    edges: List.unmodifiable(edges),
  );
}

final _ignored = RegExp(
  r'^(style|classdef|class|linkstyle|click|accTitle|accDescr)\b',
  caseSensitive: false,
);

bool _parseStatement(
  String statement,
  Map<String, _NodeDraft> nodes,
  List<String> order,
  List<MermaidEdge> edges,
) {
  var rest = statement;
  final first = _readNode(rest);
  if (first == null) return false;
  rest = rest.substring(first.consumed).trimLeft();
  final firstDraft = _register(first, nodes, order);
  if (firstDraft == null) return false;
  var current = firstDraft;
  while (rest.isNotEmpty) {
    final arrow = _readArrow(rest);
    if (arrow == null) return false;
    rest = rest.substring(arrow.consumed).trimLeft();
    var label = '';
    if (rest.startsWith('|')) {
      final close = rest.indexOf('|', 1);
      if (close < 0) return false;
      label = rest.substring(1, close).trim();
      rest = rest.substring(close + 1).trimLeft();
    }
    final next = _readNode(rest);
    if (next == null) return false;
    rest = rest.substring(next.consumed).trimLeft();
    final target = _register(next, nodes, order);
    if (target == null) return false;
    if (edges.length >= kMermaidMaxEdges) return false;
    edges.add(
      MermaidEdge(
        from: current.id,
        to: target.id,
        label: label,
        dashed: arrow.dashed,
        arrow: arrow.arrow,
      ),
    );
    current = target;
  }
  return true;
}

_NodeDraft? _register(
  _NodeRef ref,
  Map<String, _NodeDraft> nodes,
  List<String> order,
) {
  final existing = nodes[ref.id];
  if (existing != null) {
    if (ref.label != null && ref.label!.isNotEmpty) existing.label = ref.label!;
    if (ref.shape != null) existing.shape = ref.shape!;
    return existing;
  }
  if (nodes.length >= kMermaidMaxNodes) return null;
  final draft = _NodeDraft(
    ref.id,
    ref.label == null || ref.label!.isEmpty ? ref.id : ref.label!,
    ref.shape ?? MermaidNodeShape.rectangle,
  );
  nodes[ref.id] = draft;
  order.add(ref.id);
  return draft;
}

_NodeRef? _readNode(String text) {
  final match = _nodeId.matchAsPrefix(text);
  if (match == null) return null;
  final id = match.group(0)!;
  var consumed = id.length;
  if (consumed >= text.length) {
    return _NodeRef(id, consumed);
  }
  final open = text[consumed];
  final close = switch (open) {
    '[' => ']',
    '(' => ')',
    '{' => '}',
    _ => null,
  };
  if (close == null) return _NodeRef(id, consumed);
  final end = text.indexOf(close, consumed + 1);
  if (end < 0) return null;
  var label = text.substring(consumed + 1, end).trim();
  if (label.length >= 2) {
    final first = label[0];
    final last = label[label.length - 1];
    if ((first == '"' && last == '"') || (first == "'" && last == "'")) {
      label = label.substring(1, label.length - 1).trim();
    }
  }
  final shape = switch (open) {
    '[' => MermaidNodeShape.rectangle,
    '(' => MermaidNodeShape.rounded,
    _ => MermaidNodeShape.diamond,
  };
  return _NodeRef(id, end + 1, label: label, shape: shape);
}

_Arrow? _readArrow(String text) {
  if (text.startsWith('-.->')) return const _Arrow(4, dashed: true);
  if (text.startsWith('-->')) return const _Arrow(3);
  if (text.startsWith('---')) return const _Arrow(3, arrow: false);
  return null;
}

class _NodeDraft {
  _NodeDraft(this.id, this.label, this.shape);

  final String id;
  String label;
  MermaidNodeShape shape;
}

class _NodeRef {
  const _NodeRef(this.id, this.consumed, {this.label, this.shape});

  final String id;
  final int consumed;
  final String? label;
  final MermaidNodeShape? shape;
}

class _Arrow {
  const _Arrow(this.consumed, {this.dashed = false, this.arrow = true});

  final int consumed;
  final bool dashed;
  final bool arrow;
}

/// Lays [diagram] out in layers, deterministically, and without looping on a
/// cycle: a DFS ranks each node from its predecessors and skips an edge back
/// into the node it is visiting.
MermaidLayout layoutMermaid(
  MermaidDiagram diagram, {
  required TextStyle textStyle,
  required TextScaler textScaler,
  TextStyle? edgeLabelStyle,
  double maxNodeWidth = 180,
  double gap = 32,
  double padding = 12,
}) {
  final count = diagram.nodes.length;
  if (count == 0) {
    return MermaidLayout(
      size: Size(padding * 2, padding * 2),
      nodes: const [],
      direction: diagram.direction,
    );
  }
  final indexOf = <String, int>{
    for (var i = 0; i < count; i++) diagram.nodes[i].id: i,
  };
  final predecessors = List.generate(count, (_) => <int>[]);
  for (final edge in diagram.edges) {
    final from = indexOf[edge.from];
    final to = indexOf[edge.to];
    if (from != null && to != null && from != to) {
      predecessors[to].add(from);
    }
  }
  final rank = List<int>.filled(count, 0);
  final state = List<int>.filled(count, 0);

  int visit(int node) {
    if (state[node] != 0) return rank[node];
    state[node] = 1;
    var deepest = 0;
    for (final predecessor in predecessors[node]) {
      final depth = visit(predecessor);
      if (depth + 1 > deepest) deepest = depth + 1;
    }
    rank[node] = deepest;
    state[node] = 2;
    return deepest;
  }

  for (var i = 0; i < count; i++) {
    visit(i);
  }
  final rankCount = rank.reduce(math.max) + 1;
  final order = List<int>.filled(count, 0);
  final seenPerRank = List<int>.filled(rankCount, 0);
  for (var i = 0; i < count; i++) {
    order[i] = seenPerRank[rank[i]]++;
  }
  final orderCount = order.reduce(math.max) + 1;

  final sizes = [
    for (final node in diagram.nodes)
      _nodeSize(
        node,
        textStyle: textStyle,
        textScaler: textScaler,
        maxNodeWidth: maxNodeWidth,
      ),
  ];

  final labelStyle = edgeLabelStyle ?? textStyle;
  var labelWidth = 0.0;
  var labelHeight = 0.0;
  for (final edge in diagram.edges) {
    if (edge.label.trim().isEmpty) continue;
    final text = _measureText(
      edge.label,
      labelStyle,
      textScaler,
      maxWidth: kMermaidMaxEdgeLabelWidth,
      maxLines: 1,
    );
    labelWidth = math.max(labelWidth, text.width + 12);
    labelHeight = math.max(labelHeight, text.height + 4);
  }
  final rankGap = diagram.direction == MermaidDirection.topDown
      ? math.max(gap, labelHeight + 8)
      : math.max(gap, labelWidth + 8);
  final hasSelfLoop = diagram.edges.any((edge) => edge.from == edge.to);
  final loopPadding = hasSelfLoop ? 32.0 : 0.0;
  final xPadding = diagram.direction == MermaidDirection.topDown
      ? padding + loopPadding + labelWidth / 2
      : padding + loopPadding;
  final yPadding = padding + loopPadding;

  final placements = <MermaidPlacement>[];
  double totalWidth;
  double totalHeight;
  if (diagram.direction == MermaidDirection.topDown) {
    final columnWidth = List<double>.filled(orderCount, 0);
    final rowHeight = List<double>.filled(rankCount, 0);
    for (var i = 0; i < count; i++) {
      columnWidth[order[i]] = math.max(columnWidth[order[i]], sizes[i].width);
      rowHeight[rank[i]] = math.max(rowHeight[rank[i]], sizes[i].height);
    }
    final columnX = _prefixOffsets(columnWidth, gap);
    final rowY = _prefixOffsets(rowHeight, rankGap);
    totalWidth = _span(columnWidth, gap) + xPadding * 2;
    totalHeight = _span(rowHeight, rankGap) + yPadding * 2;
    for (var i = 0; i < count; i++) {
      final size = sizes[i];
      placements.add(
        MermaidPlacement(
          node: diagram.nodes[i],
          rank: rank[i],
          order: order[i],
          rect: Rect.fromLTWH(
            xPadding +
                columnX[order[i]] +
                (columnWidth[order[i]] - size.width) / 2,
            yPadding + rowY[rank[i]] + (rowHeight[rank[i]] - size.height) / 2,
            size.width,
            size.height,
          ),
        ),
      );
    }
  } else {
    final rankWidth = List<double>.filled(rankCount, 0);
    final rowHeight = List<double>.filled(orderCount, 0);
    for (var i = 0; i < count; i++) {
      rankWidth[rank[i]] = math.max(rankWidth[rank[i]], sizes[i].width);
      rowHeight[order[i]] = math.max(rowHeight[order[i]], sizes[i].height);
    }
    final rankX = _prefixOffsets(rankWidth, rankGap);
    final rowY = _prefixOffsets(rowHeight, gap);
    totalWidth = _span(rankWidth, rankGap) + xPadding * 2;
    totalHeight = _span(rowHeight, gap) + yPadding * 2;
    for (var i = 0; i < count; i++) {
      final size = sizes[i];
      placements.add(
        MermaidPlacement(
          node: diagram.nodes[i],
          rank: rank[i],
          order: order[i],
          rect: Rect.fromLTWH(
            xPadding + rankX[rank[i]] + (rankWidth[rank[i]] - size.width) / 2,
            yPadding + rowY[order[i]] + (rowHeight[order[i]] - size.height) / 2,
            size.width,
            size.height,
          ),
        ),
      );
    }
  }
  final byId = {
    for (final placement in placements) placement.node.id: placement,
  };
  final labels = <MermaidEdgeLabel>[];
  for (final edge in diagram.edges) {
    if (edge.label.trim().isEmpty) continue;
    if (edge.from == edge.to) continue;
    final from = byId[edge.from];
    final to = byId[edge.to];
    if (from == null || to == null) continue;
    if ((from.rank - to.rank).abs() != 1) continue;
    final text = _measureText(
      edge.label,
      labelStyle,
      textScaler,
      maxWidth: kMermaidMaxEdgeLabelWidth,
      maxLines: 1,
    );
    final center = diagram.direction == MermaidDirection.topDown
        ? Offset(
            (from.rect.center.dx + to.rect.center.dx) / 2,
            from.rank < to.rank
                ? (from.rect.bottom + to.rect.top) / 2
                : (from.rect.top + to.rect.bottom) / 2,
          )
        : Offset(
            from.rank < to.rank
                ? (from.rect.right + to.rect.left) / 2
                : (from.rect.left + to.rect.right) / 2,
            (from.rect.center.dy + to.rect.center.dy) / 2,
          );
    labels.add(
      MermaidEdgeLabel(
        text: edge.label,
        rect: Rect.fromCenter(
          center: center,
          width: text.width + 12,
          height: text.height + 4,
        ),
      ),
    );
  }
  return MermaidLayout(
    size: Size(totalWidth, totalHeight),
    nodes: List.unmodifiable(placements),
    direction: diagram.direction,
    labels: List.unmodifiable(labels),
  );
}

Size _nodeSize(
  MermaidNode node, {
  required TextStyle textStyle,
  required TextScaler textScaler,
  required double maxNodeWidth,
}) {
  final text = _measureText(
    node.label,
    textStyle,
    textScaler,
    maxWidth: maxNodeWidth - 24,
    maxLines: 3,
  );
  var width = math.max(48.0, text.width + 24);
  var height = math.max(32.0, text.height + 16);
  if (node.shape == MermaidNodeShape.diamond) {
    width = math.max(width * 1.5, text.width * 1.8 + 32);
    height = math.max(height * 1.6, text.height * 2 + 24);
  }
  return Size(width, height);
}

List<double> _prefixOffsets(List<double> sizes, double gap) {
  final offsets = <double>[];
  var position = 0.0;
  for (final size in sizes) {
    offsets.add(position);
    position += size + gap;
  }
  return offsets;
}

double _span(List<double> sizes, double gap) {
  if (sizes.isEmpty) return 0;
  return sizes.fold<double>(0, (sum, size) => sum + size) +
      gap * (sizes.length - 1);
}

TextPainter _measureText(
  String text,
  TextStyle style,
  TextScaler scaler, {
  double? maxWidth,
  int? maxLines,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    maxLines: maxLines,
    ellipsis: maxLines == null ? null : '…',
  );
  if (maxWidth == null) {
    painter.layout();
  } else {
    painter.layout(maxWidth: maxWidth);
  }
  return painter;
}

/// Draws a Mermaid flowchart natively. A source outside the supported subset
/// is shown as its original text in a code block, never as a broken canvas.
///
/// Takes the source text and nothing else: no controller, no WebView, no
/// JavaScript and no network.
class ChatMermaid extends StatelessWidget {
  const ChatMermaid({super.key, required this.source});

  final String source;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = context.hermesColors;
    final l10n = context.l10n;
    final labelStyle = (theme.textTheme.labelSmall ?? const TextStyle())
        .copyWith(color: colors.subtleText);
    final diagram = parseMermaid(source);
    if (diagram == null) {
      return _MermaidFallback(source: source, noteStyle: labelStyle);
    }
    if (diagram.nodes.isEmpty) {
      return _MermaidPanel(
        child: Text(
          l10n.chatRenderersMermaidEmpty,
          style: labelStyle,
          textAlign: TextAlign.center,
        ),
      );
    }
    final textStyle = (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
      color: scheme.onSurface,
    );
    final layout = layoutMermaid(
      diagram,
      textStyle: textStyle,
      edgeLabelStyle: labelStyle,
      textScaler: MediaQuery.textScalerOf(context),
    );
    final nodeLabels = diagram.nodes
        .map((node) => node.label.trim())
        .where((label) => label.isNotEmpty)
        .join(', ');
    final edgeLabels = {
      for (final edge in diagram.edges)
        if (edge.label.trim().isNotEmpty) edge.label.trim(),
    }.join(', ');
    final summary = [
      l10n.chatRenderersMermaidSemantics(
        diagram.nodes.length,
        diagram.edges.length,
      ),
      if (nodeLabels.isNotEmpty) l10n.chatRenderersMermaidNodes(nodeLabels),
      if (edgeLabels.isNotEmpty) l10n.chatRenderersMermaidEdges(edgeLabels),
    ].join(' ');
    return Semantics(
      label: summary,
      image: true,
      container: true,
      excludeSemantics: true,
      child: _MermaidPanel(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 480),
          child: SingleChildScrollView(
            primary: false,
            child: SingleChildScrollView(
              primary: false,
              scrollDirection: Axis.horizontal,
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: SizedBox(
                  width: layout.size.width,
                  height: layout.size.height,
                  child: RepaintBoundary(
                    key: chatMermaidPlotBoundaryKey,
                    child: CustomPaint(
                      painter: _MermaidPainter(
                        layout: layout,
                        edges: diagram.edges,
                        nodeStyle: textStyle,
                        edgeLabelStyle: labelStyle,
                        scaler: MediaQuery.textScalerOf(context),
                        nodeFill: scheme.surfaceContainerHighest,
                        nodeBorder: rendererHairline(scheme),
                        edgeColor: scheme.onSurfaceVariant,
                        labelBackground: scheme.surfaceContainerHighest,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MermaidFallback extends StatelessWidget {
  const _MermaidFallback({required this.source, required this.noteStyle});

  final String source;
  final TextStyle noteStyle;

  @override
  Widget build(BuildContext context) {
    final style = const CodeBlockStyle().resolve(Theme.of(context).colorScheme);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            context.l10n.chatRenderersMermaidFallback,
            style: noteStyle,
          ),
        ),
        HermesCodeBlock(
          name: 'mermaid',
          codes: source,
          style: style,
          highlightCode: false,
          scalesItsOwnText: true,
        ),
      ],
    );
  }
}

class _MermaidPanel extends StatelessWidget {
  const _MermaidPanel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(kHermesRadius),
        border: Border.all(color: rendererHairline(scheme)),
      ),
      child: Padding(padding: const EdgeInsets.all(12), child: child),
    );
  }
}

/// Where a line from [rect]'s centre toward [toward] leaves a node of [shape].
/// A diamond leaves at its own edge, not at the bounding box corner.
@visibleForTesting
Offset mermaidBoundary(Rect rect, Offset toward, MermaidNodeShape shape) {
  final center = rect.center;
  final dx = toward.dx - center.dx;
  final dy = toward.dy - center.dy;
  if (dx == 0 && dy == 0) return center;
  if (shape == MermaidNodeShape.diamond) {
    final halfWidth = rect.width / 2;
    final halfHeight = rect.height / 2;
    if (halfWidth <= 0 || halfHeight <= 0) return center;
    final denominator = dx.abs() / halfWidth + dy.abs() / halfHeight;
    return center + Offset(dx, dy) / denominator;
  }
  final xRatio = dx == 0
      ? double.infinity
      : (dx > 0 ? rect.right - center.dx : rect.left - center.dx) / dx;
  final yRatio = dy == 0
      ? double.infinity
      : (dy > 0 ? rect.bottom - center.dy : rect.top - center.dy) / dy;
  return center + Offset(dx, dy) * math.min(xRatio, yRatio);
}

class _MermaidPainter extends CustomPainter {
  _MermaidPainter({
    required this.layout,
    required this.edges,
    required this.nodeStyle,
    required this.edgeLabelStyle,
    required this.scaler,
    required this.nodeFill,
    required this.nodeBorder,
    required this.edgeColor,
    required this.labelBackground,
  });

  final MermaidLayout layout;
  final List<MermaidEdge> edges;
  final TextStyle nodeStyle;
  final TextStyle edgeLabelStyle;
  final TextScaler scaler;
  final Color nodeFill;
  final Color nodeBorder;
  final Color edgeColor;
  final Color labelBackground;

  @override
  void paint(Canvas canvas, Size size) {
    final byId = {
      for (final placement in layout.nodes) placement.node.id: placement,
    };
    final edgePaint = Paint()
      ..color = edgeColor
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    for (final edge in edges) {
      final from = byId[edge.from];
      final to = byId[edge.to];
      if (from == null || to == null) continue;
      if (edge.from == edge.to) {
        _paintSelfLoop(canvas, from, edgePaint, edge.arrow);
        continue;
      }
      final start = mermaidBoundary(from.rect, to.rect.center, from.node.shape);
      final end = mermaidBoundary(to.rect, from.rect.center, to.node.shape);
      if (edge.dashed) {
        _dashedLine(canvas, start, end, edgePaint);
      } else {
        canvas.drawLine(start, end, edgePaint);
      }
      if (edge.arrow) {
        _arrowHead(canvas, end, start, edgeColor);
      }
    }
    for (final placement in layout.nodes) {
      _node(canvas, placement);
    }
    for (final label in layout.labels) {
      _paintLabel(canvas, label);
    }
  }

  void _paintSelfLoop(
    Canvas canvas,
    MermaidPlacement placement,
    Paint paint,
    bool arrow,
  ) {
    final rect = placement.rect;
    final path = Path()
      ..moveTo(rect.right, rect.center.dy)
      ..cubicTo(
        rect.right + 28,
        rect.center.dy - 8,
        rect.right + 20,
        rect.top - 28,
        rect.center.dx + 8,
        rect.top,
      );
    canvas.drawPath(path, paint);
    if (arrow) {
      _arrowHead(
        canvas,
        Offset(rect.center.dx + 8, rect.top),
        Offset(rect.center.dx + 20, rect.top - 12),
        edgeColor,
      );
    }
  }

  void _node(Canvas canvas, MermaidPlacement placement) {
    final rect = placement.rect;
    final fill = Paint()..color = nodeFill;
    final border = Paint()
      ..color = nodeBorder
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    switch (placement.node.shape) {
      case MermaidNodeShape.rectangle:
        final shape = RRect.fromRectAndRadius(rect, const Radius.circular(6));
        canvas.drawRRect(shape, fill);
        canvas.drawRRect(shape, border);
      case MermaidNodeShape.rounded:
        final shape = RRect.fromRectAndRadius(
          rect,
          Radius.circular(rect.height / 2),
        );
        canvas.drawRRect(shape, fill);
        canvas.drawRRect(shape, border);
      case MermaidNodeShape.diamond:
        final shape = Path()
          ..moveTo(rect.center.dx, rect.top)
          ..lineTo(rect.right, rect.center.dy)
          ..lineTo(rect.center.dx, rect.bottom)
          ..lineTo(rect.left, rect.center.dy)
          ..close();
        canvas.drawPath(shape, fill);
        canvas.drawPath(shape, border);
    }
    final text = _measureText(
      placement.node.label,
      nodeStyle,
      scaler,
      maxWidth: placement.node.shape == MermaidNodeShape.diamond
          ? rect.width * 0.62
          : rect.width - 24,
      maxLines: 3,
    );
    text.paint(
      canvas,
      Offset(rect.center.dx - text.width / 2, rect.center.dy - text.height / 2),
    );
  }

  void _paintLabel(Canvas canvas, MermaidEdgeLabel label) {
    final text = _measureText(
      label.text,
      edgeLabelStyle,
      scaler,
      maxWidth: kMermaidMaxEdgeLabelWidth,
      maxLines: 1,
    );
    final rect = label.rect;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(6)),
      Paint()..color = labelBackground,
    );
    // The layout measured this text with the same bounded width, so it cannot
    // overhang the reserved box; a clip would not change the output.
    text.paint(
      canvas,
      Offset(rect.center.dx - text.width / 2, rect.center.dy - text.height / 2),
    );
  }

  void _arrowHead(Canvas canvas, Offset tip, Offset from, Color color) {
    final direction = tip - from;
    final length = direction.distance;
    if (length < 0.5) return;
    final unit = direction / length;
    final normal = Offset(-unit.dy, unit.dx);
    final back = tip - unit * 8;
    final head = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(back.dx + normal.dx * 4, back.dy + normal.dy * 4)
      ..lineTo(back.dx - normal.dx * 4, back.dy - normal.dy * 4)
      ..close();
    canvas.drawPath(head, Paint()..color = color);
  }

  void _dashedLine(Canvas canvas, Offset from, Offset to, Paint paint) {
    final length = (to - from).distance;
    if (length <= 0) return;
    final unit = (to - from) / length;
    const dash = 5.0;
    const gap = 4.0;
    var travelled = 0.0;
    while (travelled < length) {
      final end = math.min(travelled + dash, length);
      canvas.drawLine(from + unit * travelled, from + unit * end, paint);
      travelled += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_MermaidPainter old) =>
      old.layout != layout ||
      old.edges != edges ||
      old.nodeStyle != nodeStyle ||
      old.edgeLabelStyle != edgeLabelStyle ||
      old.scaler != scaler ||
      old.nodeFill != nodeFill ||
      old.nodeBorder != nodeBorder ||
      old.edgeColor != edgeColor ||
      old.labelBackground != labelBackground;
}
