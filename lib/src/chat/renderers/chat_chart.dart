import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../theme/hermes_theme.dart';
import 'renderer_theme.dart';

/// The key of the chart's plot boundary, so a test can read what the painter
/// actually drew.
const Key chatChartPlotBoundaryKey = ValueKey('chat-chart-plot');

/// How a [ChatChart] draws its series.
enum ChatChartKind { bar, line, area }

/// One named series of a [ChatChart].
@immutable
class ChatChartSeries {
  const ChatChartSeries({required this.label, required this.values});

  final String label;

  /// The points in x order. Non-finite values are skipped when drawn.
  final List<double> values;
}

/// The real range of a chart's data and the slightly padded axis around it.
///
/// The zero line is always inside the axis, so a negative value draws below it.
/// Both the painter and the accessible summary read this, so they cannot
/// disagree.
@immutable
class ChatChartBounds {
  /// The most points one series contributes; later values are ignored.
  static const int maxPoints = 200;

  const ChatChartBounds._({
    required this.hasData,
    required this.min,
    required this.max,
    required this.axisMin,
    required this.axisMax,
  });

  factory ChatChartBounds.fromSeries(Iterable<ChatChartSeries> series) {
    var hasData = false;
    var min = double.infinity;
    var max = double.negativeInfinity;
    for (final one in series) {
      for (final value in one.values.take(maxPoints)) {
        if (!value.isFinite) continue;
        hasData = true;
        min = math.min(min, value);
        max = math.max(max, value);
      }
    }
    if (!hasData) {
      return const ChatChartBounds._(
        hasData: false,
        min: 0,
        max: 0,
        axisMin: 0,
        axisMax: 1,
      );
    }
    var axisMin = math.min(0.0, min);
    var axisMax = math.max(0.0, max);
    if (axisMin == 0 && axisMax == 0) {
      // A flat line on the baseline is invisible; centre it instead.
      axisMin = -1;
      axisMax = 1;
    } else {
      final headroom = (axisMax - axisMin) * 0.08;
      if (axisMin < 0) {
        axisMin = math.max(axisMin - headroom, -double.maxFinite);
      }
      if (axisMax > 0) {
        axisMax = math.min(axisMax + headroom, double.maxFinite);
      }
    }
    return ChatChartBounds._(
      hasData: true,
      min: min,
      max: max,
      axisMin: axisMin,
      axisMax: axisMax,
    );
  }

  final bool hasData;

  /// The smallest and largest real value; equal to 0 when [hasData] is false.
  final double min;
  final double max;

  /// The padded axis, which always contains 0.
  final double axisMin;
  final double axisMax;

  /// Where [value] sits between [top] and [top] + [height].
  double yFor(double value, double top, double height) {
    final span = axisMax - axisMin;
    if (span.isFinite && span > 0) {
      return top + (axisMax - value) / span * height;
    }
    // Two values near ±double.maxFinite overflow their own subtraction;
    // scale them before dividing so the position stays finite.
    final scale = math.max(axisMax.abs(), axisMin.abs());
    if (scale == 0 || !scale.isFinite) return top + height / 2;
    final upper = axisMax / scale;
    final lower = axisMin / scale;
    return top + (upper - value / scale) / (upper - lower) * height;
  }
}

/// A chart of one or two series, drawn by this app: bars, a line or an area,
/// with optional x labels, a value-axis label and a legend.
///
/// Takes plain values and holds no state. It draws no motion, so it never
/// ignores a reduced-motion setting, and its one accessible label names every
/// series and the real range of the data.
class ChatChart extends StatelessWidget {
  const ChatChart({
    super.key,
    required this.kind,
    required this.series,
    this.xLabels,
    this.valueAxisLabel,
    this.showLegend = true,
    this.height,
  });

  final ChatChartKind kind;

  /// One or two series. More are drawn, but the design is for one or two.
  final List<ChatChartSeries> series;

  /// A label per point, drawn on the x axis when it fits. Points past its end
  /// get none.
  final List<String>? xLabels;

  /// A short label above the value axis, such as a unit.
  final String? valueAxisLabel;

  final bool showLegend;

  /// The plot's height. 160 when null; the widget grows with its label and
  /// legend on top of it.
  final double? height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = context.hermesColors;
    final l10n = context.l10n;
    final bounds = ChatChartBounds.fromSeries(series);
    final names = [
      for (var i = 0; i < series.length; i++)
        series[i].label.trim().isEmpty
            ? l10n.chatRenderersChartSeriesName(i + 1)
            : series[i].label.trim(),
    ];
    final pointCount = series.fold<int>(
      0,
      (most, one) => math.max(
        most,
        one.values
            .take(ChatChartBounds.maxPoints)
            .where((value) => value.isFinite)
            .length,
      ),
    );
    final labelStyle = (theme.textTheme.labelSmall ?? const TextStyle())
        .copyWith(color: colors.subtleText);

    if (!bounds.hasData) {
      return _ChartPanel(
        child: SizedBox(
          height: height ?? 120,
          child: Center(
            child: Text(
              l10n.chatRenderersChartNoData,
              style: labelStyle,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final valueLabel = valueAxisLabel?.trim();
    final palette = [
      scheme.primary,
      colors.link,
      colors.warning,
      colors.success,
    ];
    final unit = valueAxisLabel?.trim() ?? '';
    final summary = unit.isEmpty
        ? l10n.chatRenderersChartSemantics(
            names.join(', '),
            pointCount,
            _formatNumber(bounds.min),
            _formatNumber(bounds.max),
          )
        : l10n.chatRenderersChartSemanticsUnit(
            names.join(', '),
            pointCount,
            _formatNumber(bounds.min),
            _formatNumber(bounds.max),
            unit,
          );
    return Semantics(
      label: summary,
      image: true,
      container: true,
      excludeSemantics: true,
      child: _ChartPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (valueLabel != null && valueLabel.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  valueLabel,
                  style: labelStyle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            Directionality(
              textDirection: TextDirection.ltr,
              child: SizedBox(
                height: height ?? 160,
                child: RepaintBoundary(
                  key: chatChartPlotBoundaryKey,
                  child: CustomPaint(
                    painter: _ChatChartPainter(
                      kind: kind,
                      series: series,
                      palette: palette,
                      bounds: bounds,
                      xLabels: xLabels ?? const [],
                      labelStyle: labelStyle,
                      scaler: MediaQuery.textScalerOf(context),
                      gridColor: rendererHairline(scheme)
                          .withValues(alpha: 0.55),
                      baselineColor: rendererHairline(scheme),
                    ),
                  ),
                ),
              ),
            ),
            if (showLegend && series.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < series.length; i++)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: palette[i % palette.length],
                              shape: BoxShape.circle,
                            ),
                            child: const SizedBox(width: 8, height: 8),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              names[i],
                              style: theme.textTheme.bodySmall,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ChartPanel extends StatelessWidget {
  const _ChartPanel({required this.child});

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

/// A compact value for an axis tick, so a huge number cannot eat the plot.
@visibleForTesting
String chatChartTickLabel(double value) {
  if (!value.isFinite) return '—';
  final magnitude = value.abs();
  if (magnitude >= 1e6 || (magnitude > 0 && magnitude < 0.01)) {
    return _exponentialTick(value);
  }
  return _formatNumber(value);
}

String _exponentialTick(double value, {int fractionDigits = 1}) {
  final parts = value.toStringAsExponential(fractionDigits).split('e');
  final mantissa = fractionDigits == 0
      ? parts.first
      : parts.first.replaceFirst(RegExp(r'\.0$'), '');
  final exponent = parts.last.replaceFirst('+', '');
  return '${mantissa}e$exponent';
}

/// The shortest tick text for [value] that fits [budget] whole, or null when
/// even the shortest form does not. A tick is never ellipsised or clipped.
@visibleForTesting
String? chatChartFittingTick(
  double value,
  double budget,
  TextStyle style,
  TextScaler scaler,
) {
  if (!value.isFinite) return null;
  final candidates = <String>{
    chatChartTickLabel(value),
    _exponentialTick(value, fractionDigits: 0),
  };
  for (final candidate in candidates) {
    final painter = _measure(candidate, style, scaler);
    if (painter.width <= budget) return candidate;
  }
  return null;
}

/// The x-label indices a chart draws when [room] labels fit. Labels past the
/// point count are dropped instead of being clamped over the last point.
@visibleForTesting
List<int> chatChartXLabelIndices({
  required int pointCount,
  required int labelCount,
  required int room,
}) {
  final limit = math.min(pointCount, labelCount);
  if (limit <= 0 || room <= 0) return const [];
  if (limit <= room) return [for (var i = 0; i < limit; i++) i];
  if (room == 1) return const [0];
  final step = (limit - 1) / (room - 1);
  return [for (var i = 0; i < room; i++) (i * step).round()];
}

String _formatNumber(double value) {
  if (!value.isFinite) return '—';
  if (value == 0) return '0';
  final text = value.toStringAsPrecision(4);
  if (text.contains('e')) {
    final parts = text.split('e');
    var mantissa = parts.first;
    if (mantissa.contains('.')) {
      mantissa = mantissa.replaceFirst(RegExp(r'0+$'), '');
      if (mantissa.endsWith('.')) {
        mantissa = mantissa.substring(0, mantissa.length - 1);
      }
    }
    return '${mantissa}e${parts.last.replaceFirst('+', '')}';
  }
  var trimmed = text;
  if (trimmed.contains('.')) {
    trimmed = trimmed.replaceFirst(RegExp(r'0+$'), '');
    if (trimmed.endsWith('.')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
  }
  return trimmed == '-0' ? '0' : trimmed;
}

TextPainter _measure(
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

/// The value-axis labels that fit whole and the gutter they need. A value
/// whose shortest form is wider than the budget gets no label (its gridline
/// stays), so the axis never paints an ellipsis or a clipped number.
@visibleForTesting
({
  double leftGutter,
  double budget,
  List<TextPainter?> labels,
  List<String> texts,
})
chatChartTickLayout({
  required double width,
  required List<double> ticks,
  required TextStyle style,
  required TextScaler scaler,
}) {
  final budget = math.min(140.0, math.max(56.0, width * 0.32));
  final labels = <TextPainter?>[];
  final texts = <String>[];
  var widest = 0.0;
  for (final value in ticks) {
    final text = chatChartFittingTick(value, budget, style, scaler);
    if (text == null) {
      labels.add(null);
      continue;
    }
    final painter = _measure(text, style, scaler);
    labels.add(painter);
    texts.add(text);
    widest = math.max(widest, painter.width);
  }
  return (
    leftGutter: widest == 0 ? 4 : widest + 8,
    budget: budget,
    labels: labels,
    texts: texts,
  );
}

/// One x label the painter draws, with the left it was clamped to.
@immutable
class ChatChartXLabelPlacement {
  const ChatChartXLabelPlacement({
    required this.index,
    required this.text,
    required this.left,
    required this.painter,
  });

  final int index;
  final String text;
  final double left;
  final TextPainter painter;
}

/// The x labels that can be drawn whole inside [plot]. A label wider than the
/// plot is dropped, and a label that would overlap the previous one is dropped,
/// so a wide glyph at an unsampled point cannot ink past the chart or over its
/// neighbour.
@visibleForTesting
List<ChatChartXLabelPlacement> chatChartXLabelsToPaint({
  required List<String> labels,
  required int pointCount,
  required Rect plot,
  required double slot,
  required TextStyle style,
  required TextScaler scaler,
  required double sampleWidth,
}) {
  if (sampleWidth <= 0 || plot.width <= 0) return const [];
  final room = math.max(1, (plot.width / (sampleWidth + 16)).floor());
  final indices = chatChartXLabelIndices(
    pointCount: pointCount,
    labelCount: labels.length,
    room: room,
  );
  final placements = <ChatChartXLabelPlacement>[];
  var lastRight = plot.left - 8;
  for (final index in indices) {
    final text = labels[index].trim();
    if (text.isEmpty) continue;
    final painter = _measure(text, style, scaler);
    if (painter.width > plot.width) continue;
    var left = plot.left + (index + 0.5) * slot - painter.width / 2;
    if (left + painter.width > plot.right) left = plot.right - painter.width;
    if (left < plot.left) left = plot.left;
    if (left < lastRight + 8) continue;
    placements.add(
      ChatChartXLabelPlacement(
        index: index,
        text: text,
        left: left,
        painter: painter,
      ),
    );
    lastRight = left + painter.width;
  }
  return placements;
}

class _ChatChartPainter extends CustomPainter {
  _ChatChartPainter({
    required this.kind,
    required this.series,
    required this.palette,
    required this.bounds,
    required this.xLabels,
    required this.labelStyle,
    required this.scaler,
    required this.gridColor,
    required this.baselineColor,
  });

  final ChatChartKind kind;
  final List<ChatChartSeries> series;
  final List<Color> palette;
  final ChatChartBounds bounds;
  final List<String> xLabels;
  final TextStyle labelStyle;
  final TextScaler scaler;
  final Color gridColor;
  final Color baselineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final ticks = [
      bounds.axisMax,
      (bounds.axisMin + bounds.axisMax) / 2,
      bounds.axisMin,
    ];
    final tickLayout = chatChartTickLayout(
      width: size.width,
      ticks: ticks,
      style: labelStyle,
      scaler: scaler,
    );
    final tickPainters = tickLayout.labels;
    final leftGutter = tickLayout.leftGutter;
    final tickHeight = tickPainters.fold<double>(
      0,
      (most, next) => math.max(most, next?.height ?? 0),
    );
    final topGutter = math.max(4.0, tickHeight / 2 + 2);
    final count = series.fold<int>(
      0,
      (most, one) => math.max(
        most,
        math.min(one.values.length, ChatChartBounds.maxPoints),
      ),
    );
    final samples = _sampleLabels(count);
    final samplePainters = [
      for (final label in samples) _measure(label, labelStyle, scaler),
    ];
    final xLabelHeight = samplePainters.isEmpty
        ? 0.0
        : samplePainters.fold<double>(
            0,
            (most, next) => math.max(most, next.height),
          );
    final bottomGutter = math.max(
      samplePainters.isEmpty ? 4.0 : xLabelHeight + 6,
      tickHeight / 2 + 2,
    );
    final plot = Rect.fromLTRB(
      leftGutter,
      topGutter,
      size.width,
      size.height - bottomGutter,
    );
    if (plot.width <= 8 || plot.height <= 8) return;

    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var i = 0; i < ticks.length; i++) {
      final y = bounds.yFor(ticks[i], plot.top, plot.height);
      if (i > 0) {
        canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
      }
      final painter = tickPainters[i];
      if (painter != null) {
        painter.paint(
          canvas,
          Offset(plot.left - 8 - painter.width, y - painter.height / 2),
        );
      }
    }
    final zeroY = bounds.yFor(0, plot.top, plot.height);
    if (zeroY > plot.top && zeroY < plot.bottom) {
      canvas.drawLine(
        Offset(plot.left, zeroY),
        Offset(plot.right, zeroY),
        Paint()
          ..color = baselineColor
          ..strokeWidth = 1,
      );
    }

    if (count == 0) return;
    final slot = plot.width / count;
    _paintXLabels(canvas, plot, slot, count, samplePainters);

    if (kind == ChatChartKind.bar) {
      _paintBars(canvas, plot, slot, count, zeroY);
    } else {
      _paintLines(canvas, plot, slot, zeroY);
    }
  }

  List<String> _sampleLabels(int count) {
    final limit = math.min(count, xLabels.length);
    if (limit <= 0) return const [];
    final samples = <String>{};
    void add(int index) {
      final text = xLabels[index].trim();
      if (text.isNotEmpty) samples.add(text);
    }

    add(0);
    add(limit - 1);
    add(limit ~/ 2);
    var longest = '';
    for (var i = 0; i < limit; i++) {
      final text = xLabels[i].trim();
      if (text.length > longest.length) longest = text;
    }
    if (longest.isNotEmpty) samples.add(longest);
    return samples.toList();
  }

  void _paintXLabels(
    Canvas canvas,
    Rect plot,
    double slot,
    int pointCount,
    List<TextPainter> samples,
  ) {
    if (samples.isEmpty) return;
    final widest = samples.fold<double>(
      0,
      (most, next) => math.max(most, next.width),
    );
    final placements = chatChartXLabelsToPaint(
      labels: xLabels,
      pointCount: pointCount,
      plot: plot,
      slot: slot,
      style: labelStyle,
      scaler: scaler,
      sampleWidth: widest,
    );
    for (final placement in placements) {
      placement.painter.paint(canvas, Offset(placement.left, plot.bottom + 4));
    }
  }

  void _paintBars(
    Canvas canvas,
    Rect plot,
    double slot,
    int count,
    double zeroY,
  ) {
    final groupWidth = slot * 0.62;
    final barWidth = math.max(0.5, groupWidth / series.length);
    for (var s = 0; s < series.length; s++) {
      final values = series[s].values;
      final paint = Paint()..color = palette[s % palette.length];
      final limit = math.min(values.length, ChatChartBounds.maxPoints);
      for (var i = 0; i < limit; i++) {
        final value = values[i];
        if (!value.isFinite) continue;
        final x = plot.left + i * slot + (slot - groupWidth) / 2 + s * barWidth;
        final y = bounds.yFor(value, plot.top, plot.height);
        final top = math.min(y, zeroY);
        final bottom = math.max(y, zeroY);
        final rect = bottom - top < 1
            ? Rect.fromLTWH(x, top, barWidth, 1)
            : Rect.fromLTRB(x, top, x + barWidth, bottom);
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(6)),
          paint,
        );
      }
    }
  }

  void _paintLines(Canvas canvas, Rect plot, double slot, double zeroY) {
    for (var s = 0; s < series.length; s++) {
      final values = series[s].values;
      final color = palette[s % palette.length];
      final points = <Offset>[];
      final limit = math.min(values.length, ChatChartBounds.maxPoints);
      for (var i = 0; i < limit; i++) {
        final value = values[i];
        if (!value.isFinite) continue;
        points.add(
          Offset(
            plot.left + (i + 0.5) * slot,
            bounds.yFor(value, plot.top, plot.height),
          ),
        );
      }
      if (points.isEmpty) continue;
      if (points.length == 1) {
        canvas.drawCircle(points.first, 3, Paint()..color = color);
        continue;
      }
      if (kind == ChatChartKind.area) {
        final fill = Path()..moveTo(points.first.dx, zeroY);
        for (final point in points) {
          fill.lineTo(point.dx, point.dy);
        }
        fill
          ..lineTo(points.last.dx, zeroY)
          ..close();
        canvas.drawPath(fill, Paint()..color = color.withValues(alpha: 0.16));
      }
      final line = Path()..moveTo(points.first.dx, points.first.dy);
      for (final point in points.skip(1)) {
        line.lineTo(point.dx, point.dy);
      }
      canvas.drawPath(
        line,
        Paint()
          ..color = color
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_ChatChartPainter old) =>
      old.kind != kind ||
      !_sameSeries(old.series, series) ||
      !listEquals(old.palette, palette) ||
      old.bounds.min != bounds.min ||
      old.bounds.max != bounds.max ||
      old.bounds.axisMin != bounds.axisMin ||
      old.bounds.axisMax != bounds.axisMax ||
      !listEquals(old.xLabels, xLabels) ||
      old.labelStyle != labelStyle ||
      old.scaler != scaler ||
      old.gridColor != gridColor ||
      old.baselineColor != baselineColor;

  static bool _sameSeries(List<ChatChartSeries> a, List<ChatChartSeries> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].label != b[i].label) return false;
      if (!listEquals(a[i].values, b[i].values)) return false;
    }
    return true;
  }
}
