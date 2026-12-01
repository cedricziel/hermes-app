import '../context/context_models.dart' show ContextSource, parseContextSource;

class UsageSnapshot {
  const UsageSnapshot({
    this.model,
    this.input,
    this.output,
    this.reasoning,
    this.total,
    this.calls,
    this.compressions,
    this.contextUsed,
    this.contextMax,
    this.contextPercent,
    this.contextEstimated,
    this.contextSource,
    this.costUsd,
    this.costStatus,
  });

  final String? model;
  final int? input, output, reasoning, total, calls, compressions;
  final int? contextUsed, contextMax, contextPercent;
  final bool? contextEstimated;

  /// Where `context_used` came from; null when the server did not say.
  final ContextSource? contextSource;
  final num? costUsd;
  final String? costStatus;

  /// Preserves reported metrics; missing or invalid values remain unavailable.
  static UsageSnapshot? decode(Object? value) {
    if (value is! Map) return null;
    int? count(String key) => switch (value[key]) {
      final int number when number >= 0 => number,
      _ => null,
    };
    String? text(String key) => switch (value[key]) {
      final String text when text.trim().isNotEmpty => text,
      _ => null,
    };
    final cost = value['cost_usd'];
    final snapshot = UsageSnapshot(
      model: text('model'),
      input: count('input'),
      output: count('output'),
      reasoning: count('reasoning'),
      total: count('total'),
      calls: count('calls'),
      compressions: count('compressions'),
      contextUsed: count('context_used'),
      contextMax: count('context_max'),
      contextPercent: count('context_percent'),
      contextEstimated: value['context_estimated'] is bool
          ? value['context_estimated'] as bool
          : null,
      contextSource: switch (parseContextSource(value['context_source'])) {
        ContextSource.unknown => null,
        final source => source,
      },
      costUsd: cost is num && cost.isFinite && cost >= 0 ? cost : null,
      costStatus: text('cost_status'),
    );
    return snapshot.model != null ||
            snapshot.metrics.values.any((value) => value != null)
        ? snapshot
        : null;
  }

  /// Preserves reported metrics; missing or invalid values remain unavailable.
  Map<UsageMetric, num?> get metrics => {
    UsageMetric.input: input,
    UsageMetric.output: output,
    UsageMetric.reasoning: reasoning,
    UsageMetric.total: total,
    UsageMetric.calls: calls,
    UsageMetric.contextUsed: contextUsed,
    UsageMetric.contextMax: contextMax,
    UsageMetric.contextPercent: contextPercent,
    UsageMetric.compressions: compressions,
    UsageMetric.costUsd: costUsd,
  };
}

/// One number the session usage card lists, in the order it shows them.
enum UsageMetric {
  input,
  output,
  reasoning,
  total,
  calls,
  contextUsed,
  contextMax,
  contextPercent,
  compressions,
  costUsd,
}
