import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../theme/hermes_theme.dart';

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
      for (final value in one.values) {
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
      if (axisMin < 0) axisMin -= headroom;
      if (axisMax > 0) axisMax += headroom;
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
  double yFor(double value, double top, double height) =>
      top + (axisMax - value) / (axisMax - axisMin) * height;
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
      (most, one) =>
          math.max(most, one.values.where((value) => value.isFinite).length),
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
    return Semantics(
      label: l10n.chatRenderersChartSemantics(
        names.join(', '),
        pointCount,
        _formatNumber(bounds.min),
        _formatNumber(bounds.max),
      ),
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
                child: CustomPaint(
                  painter: _ChatChartPainter(
                    kind: kind,
                    series: series,
                    palette: palette,
                    bounds: bounds,
                    xLabels: xLabels ?? const [],
                    labelStyle: labelStyle,
                    scaler: MediaQuery.textScalerOf(context),
                    gridColor: scheme.outlineVariant,
                    baselineColor: scheme.outline,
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
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(padding: const EdgeInsets.all(12), child: child),
    );
  }
}

String _formatNumber(double value) {
  if (!value.isFinite) return '—';
  if (value == value.truncateToDouble() && value.abs() < 1e15) {
    return value.toInt().toString();
  }
  return value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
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
    final tickPainters = [
      for (final value in ticks)
        _measure(_formatNumber(value), labelStyle, scaler),
    ];
    final leftGutter =
        tickPainters.fold<double>(
          0,
          (most, next) => math.max(most, next.width),
        ) +
        8;
    final tickHeight = tickPainters.fold<double>(
      0,
      (most, next) => math.max(most, next.height),
    );
    final topGutter = math.max(4.0, tickHeight / 2 + 2);
    final count = series.fold<int>(
      0,
      (most, one) => math.max(most, one.values.length),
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
    final plot = Rect.fromLTRB(
      leftGutter,
      topGutter,
      size.width,
      size.height - (samplePainters.isEmpty ? 4 : xLabelHeight + 6),
    );
    if (plot.width <= 8 || plot.height <= 8) return;

    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var i = 0; i < ticks.length; i++) {
      final y = bounds.yFor(ticks[i], plot.top, plot.height);
      if (i > 0) {
        canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
        final painter = tickPainters[i];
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
    _paintXLabels(canvas, plot, slot, samplePainters);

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
    List<TextPainter> samples,
  ) {
    if (samples.isEmpty) return;
    final widest = samples.fold<double>(
      0,
      (most, next) => math.max(most, next.width),
    );
    final room = math.max(1, (plot.width / (widest + 16)).floor());
    final indices = <int>{};
    if (xLabels.length <= room) {
      for (var i = 0; i < xLabels.length; i++) {
        indices.add(i);
      }
    } else if (room == 1) {
      indices.add(0);
    } else {
      final step = (xLabels.length - 1) / (room - 1);
      for (var i = 0; i < room; i++) {
        indices.add((i * step).round());
      }
    }
    for (final index in indices) {
      final text = xLabels[index].trim();
      if (text.isEmpty) continue;
      final painter = _measure(text, labelStyle, scaler);
      final x = (plot.left + (index + 0.5) * slot - painter.width / 2)
          .clamp(plot.left, math.max(plot.left, plot.right - painter.width))
          .toDouble();
      painter.paint(canvas, Offset(x, plot.bottom + 4));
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
      for (var i = 0; i < values.length; i++) {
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
      for (var i = 0; i < values.length; i++) {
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
