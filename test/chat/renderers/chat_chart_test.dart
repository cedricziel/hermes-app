import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/renderers/chat_chart.dart';

import 'renderer_host.dart';

const _revenue = ChatChartSeries(label: 'Revenue', values: [10, 20, 30]);
const _costs = ChatChartSeries(label: 'Costs', values: [5, 15, 25]);

void main() {
  group('ChatChartBounds', () {
    test('has no data for an empty or non-finite series', () {
      final empty = ChatChartBounds.fromSeries(const []);
      expect(empty.hasData, isFalse);
      final broken = ChatChartBounds.fromSeries(const [
        ChatChartSeries(label: 'x', values: [double.nan, double.infinity]),
      ]);
      expect(broken.hasData, isFalse);
    });

    test('keeps a single point inside a padded axis', () {
      final bounds = ChatChartBounds.fromSeries(const [
        ChatChartSeries(label: 'one', values: [7]),
      ]);
      expect(bounds.hasData, isTrue);
      expect(bounds.min, 7);
      expect(bounds.max, 7);
      expect(bounds.axisMin, 0);
      expect(bounds.axisMax, greaterThan(7));
    });

    test('centres an all-zero series on the baseline', () {
      final bounds = ChatChartBounds.fromSeries(const [
        ChatChartSeries(label: 'flat', values: [0, 0, 0]),
      ]);
      expect(bounds.min, 0);
      expect(bounds.max, 0);
      expect(bounds.axisMin, lessThan(0));
      expect(bounds.axisMax, greaterThan(0));
      expect(bounds.yFor(0, 0, 100), closeTo(50, 0.001));
    });

    test('puts negative values below a zero baseline', () {
      final bounds = ChatChartBounds.fromSeries(const [
        ChatChartSeries(label: 'loss', values: [-4, -1, -9]),
      ]);
      expect(bounds.min, -9);
      expect(bounds.max, -1);
      expect(bounds.axisMax, 0);
      expect(bounds.axisMin, lessThan(-9));
      expect(bounds.yFor(0, 0, 100), lessThan(bounds.yFor(-9, 0, 100)));
    });

    test('caps a series at 200 points', () {
      final values = [for (var i = 0; i < 201; i++) i.toDouble()];
      final bounds = ChatChartBounds.fromSeries([
        ChatChartSeries(label: 'many', values: values),
      ]);
      expect(ChatChartBounds.maxPoints, 200);
      expect(bounds.min, 0);
      expect(bounds.max, 199);
    });

    test('keeps an axis finite at the top of the double range', () {
      final bounds = ChatChartBounds.fromSeries(const [
        ChatChartSeries(label: 'huge', values: [1.7e308, 1.6e308]),
      ]);
      expect(bounds.axisMax.isFinite, isTrue);
      expect(bounds.axisMin.isFinite, isTrue);
      expect(bounds.yFor(1.7e308, 0, 100).isFinite, isTrue);
    });

    test('handles 200 points', () {
      final bounds = ChatChartBounds.fromSeries([
        ChatChartSeries(
          label: 'many',
          values: [for (var i = 0; i < 200; i++) i * 2.5 - 100],
        ),
      ]);
      expect(bounds.hasData, isTrue);
      expect(bounds.min, -100);
      expect(bounds.max, 397.5);
    });
  });

  group('chart labels', () {
    test('keeps significant digits for a small value', () {
      expect(chatChartTickLabel(0.004), '4e-3');
      expect(chatChartTickLabel(0.0065), '6.5e-3');
      expect(chatChartTickLabel(-0.001), '-1e-3');
      expect(chatChartTickLabel(1000), '1000');
    });

    test('keeps an axis tick short for a huge value', () {
      expect(chatChartTickLabel(1234567890123456789.0).length, lessThan(10));
      expect(chatChartTickLabel(1234567890123456789.0), contains('e'));
      expect(chatChartTickLabel(0.00000012), contains('e'));
      expect(chatChartTickLabel(42), '42');
    });

    test('fits or drops every tick label whole', () {
      final layout = chatChartTickLayout(
        width: 320,
        ticks: const [0, 1.6e18, 2.2e18],
        style: const TextStyle(fontSize: 12),
        scaler: TextScaler.linear(3),
      );
      final twoTimes = chatChartTickLayout(
        width: 320,
        ticks: const [0, 1.6e18, 2.2e18],
        style: const TextStyle(fontSize: 12),
        scaler: TextScaler.linear(2),
      );
      expect(twoTimes.texts, contains('2e18'));
      expect(twoTimes.texts, isNot(contains('1.6e18')));
      for (final painter in layout.labels.whereType<TextPainter>()) {
        expect(painter.width, lessThanOrEqualTo(layout.budget));
        expect(painter.didExceedMaxLines, isFalse);
        expect(painter.text!.toPlainText(), isNot(contains('…')));
      }
    });

    test('keeps a plot beside huge tick labels', () {
      final layout = chatChartTickLayout(
        width: 320,
        ticks: const [0, 1e18, 2e18],
        style: const TextStyle(fontSize: 12),
        scaler: TextScaler.linear(3),
      );
      expect(320 - layout.leftGutter, greaterThan(8));
      expect(layout.labels, hasLength(3));
    });

    test('drops an x label wider than the plot', () {
      final plot = Rect.fromLTWH(20, 0, 120, 100);
      final dropped = chatChartXLabelsToPaint(
        labels: const ['September 2026'],
        pointCount: 1,
        plot: plot,
        slot: 120,
        style: const TextStyle(fontSize: 12),
        scaler: TextScaler.linear(3),
        sampleWidth: 228,
      );
      expect(dropped, isEmpty);
      final kept = chatChartXLabelsToPaint(
        labels: const ['Jan'],
        pointCount: 1,
        plot: plot,
        slot: 120,
        style: const TextStyle(fontSize: 12),
        scaler: TextScaler.linear(1),
        sampleWidth: 30,
      );
      expect(kept, hasLength(1));
      expect(kept.single.text, 'Jan');
    });

    test('never samples x labels past the point count', () {
      expect(chatChartXLabelIndices(pointCount: 4, labelCount: 7, room: 10), [
        0,
        1,
        2,
        3,
      ]);
      final sampled = chatChartXLabelIndices(
        pointCount: 4,
        labelCount: 7,
        room: 2,
      );
      expect(sampled, [0, 3]);
      expect(sampled.every((index) => index < 4), isTrue);
    });
  });

  group('ChatChart', () {
    testWidgets('bar, line and area build at 320 pt and 2x text', (
      tester,
    ) async {
      for (final kind in ChatChartKind.values) {
        await tester.pumpWidget(
          rendererHost(
            ChatChart(
              kind: kind,
              series: [_revenue, _costs],
              xLabels: const ['Jan', 'Feb', 'Mar'],
              valueAxisLabel: 'USD',
            ),
            width: 320,
            textScale: 2,
          ),
        );
        expect(tester.takeException(), isNull, reason: '$kind overflowed');
        expect(find.byType(ChatChart), findsOneWidget);
      }
    });

    testWidgets('draws 200 points without overflow', (tester) async {
      await tester.pumpWidget(
        rendererHost(
          ChatChart(
            kind: ChatChartKind.line,
            series: [
              ChatChartSeries(
                label: 'requests',
                values: [for (var i = 0; i < 200; i++) (i % 17) - 8],
              ),
            ],
            xLabels: [for (var i = 0; i < 200; i++) 'p$i'],
          ),
          width: 320,
          textScale: 2,
        ),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('draws values near the double limit', (tester) async {
      for (final kind in ChatChartKind.values) {
        await tester.pumpWidget(
          rendererHost(
            ChatChart(
              kind: kind,
              series: const [
                ChatChartSeries(label: 'Huge', values: [1.7e308, 1.6e308]),
              ],
            ),
            width: 320,
            textScale: 2,
          ),
        );
        expect(tester.takeException(), isNull, reason: '$kind overflowed');
      }
    });

    testWidgets('draws one point and negative values', (tester) async {
      await tester.pumpWidget(
        rendererHost(
          const ChatChart(
            kind: ChatChartKind.area,
            series: [
              ChatChartSeries(label: 'loss', values: [-4]),
            ],
          ),
          width: 320,
          textScale: 2,
        ),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows the empty state with no data', (tester) async {
      await tester.pumpWidget(
        rendererHost(const ChatChart(kind: ChatChartKind.bar, series: [])),
      );
      expect(find.text('No chart data'), findsOneWidget);
    });

    testWidgets('names every series and the real range for a reader', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        rendererHost(
          const ChatChart(
            kind: ChatChartKind.line,
            series: [
              ChatChartSeries(label: 'Revenue', values: [10, 90]),
              ChatChartSeries(label: 'Costs', values: [20, 40]),
            ],
            valueAxisLabel: 'USD',
          ),
        ),
      );
      try {
        final label = tester.getSemantics(find.byType(ChatChart)).label;
        expect(label, contains('Revenue, Costs'));
        expect(label, contains('2 points'));
        expect(label, contains('Values from 10 to 90 USD'));
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('keeps a plot with huge tick labels at 320 pt and 3x text', (
      tester,
    ) async {
      await tester.pumpWidget(
        rendererHost(
          ChatChart(
            kind: ChatChartKind.line,
            series: [
              ChatChartSeries(label: 'Huge', values: const [1e18, 2e18]),
            ],
          ),
          width: 320,
          textScale: 3,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('No chart data'), findsNothing);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(chatChartPlotBoundaryKey),
      );
      final image = await tester.runAsync(
        () => boundary.toImage(pixelRatio: 1),
      );
      expect(image, isNotNull);
      final data = await tester.runAsync(() => image!.toByteData());
      expect(data, isNotNull);
      final bytes = data!.buffer.asUint8List();
      var painted = 0;
      for (var i = 0; i + 3 < bytes.length; i += 4) {
        if (bytes[i + 3] != 0) painted++;
      }
      image?.dispose();
      expect(
        painted,
        greaterThan(0),
        reason: 'the painter returned without drawing a plot',
      );
    });

    testWidgets('draws a narrow plot without the no-data state', (
      tester,
    ) async {
      await tester.pumpWidget(
        rendererHost(
          const ChatChart(
            kind: ChatChartKind.bar,
            series: [
              ChatChartSeries(label: 'Revenue', values: [10, 20]),
            ],
          ),
          width: 100,
          textScale: 2,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('No chart data'), findsNothing);
    });

    testWidgets('the summary counts at most 200 points', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        rendererHost(
          ChatChart(
            kind: ChatChartKind.line,
            series: [
              ChatChartSeries(
                label: 'Many',
                values: [for (var i = 0; i < 201; i++) i.toDouble()],
              ),
            ],
          ),
        ),
      );
      try {
        final label = tester.getSemantics(find.byType(ChatChart)).label;
        expect(label, contains('200 points'));
        expect(label, isNot(contains('201 points')));
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('states a small range without inventing zero', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        rendererHost(
          const ChatChart(
            kind: ChatChartKind.line,
            series: [
              ChatChartSeries(label: 'Small', values: [0.004, 0.0065]),
            ],
          ),
        ),
      );
      try {
        final label = tester.getSemantics(find.byType(ChatChart)).label;
        expect(label, contains('Values from 0.004 to 0.0065'));
        expect(label, isNot(contains('Values from 0 to')));
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('never states a negative zero', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        rendererHost(
          const ChatChart(
            kind: ChatChartKind.line,
            series: [
              ChatChartSeries(label: 'Around zero', values: [-0.001, 0.001]),
            ],
          ),
        ),
      );
      try {
        final label = tester.getSemantics(find.byType(ChatChart)).label;
        expect(label, isNot(contains('-0 ')));
        expect(label, contains('0.001'));
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('keeps the series names when the legend is off', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        rendererHost(
          const ChatChart(
            kind: ChatChartKind.bar,
            series: [
              ChatChartSeries(label: 'Revenue', values: [10, 20]),
            ],
            showLegend: false,
          ),
        ),
      );
      try {
        expect(find.text('Revenue'), findsNothing);
        expect(
          tester.getSemantics(find.byType(ChatChart)).label,
          contains('Revenue'),
        );
      } finally {
        semantics.dispose();
      }
    });
  });
}
