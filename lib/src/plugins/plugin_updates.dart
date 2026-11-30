/// One plugin's outcome in an update-all run.
enum PluginUpdateStatus {
  updated,
  current,
  failed,
  needsReview,

  /// A status the app does not know. The row still counts as answered.
  finished,
}

/// One row of the update-all answer's `results`.
class PluginUpdateResult {
  const PluginUpdateResult({
    required this.name,
    required this.status,
    this.detail = '',
  });

  final String name;
  final PluginUpdateStatus status;

  /// Hermes' own sentence, shown as given and never logged.
  final String detail;
}

/// One row of the update-all answer's `skipped` list.
class PluginUpdateSkip {
  const PluginUpdateSkip({required this.name, this.reason = ''});

  final String name;

  /// Why Hermes did not move it. Shown as given, never logged.
  final String reason;
}

/// What `POST /api/dashboard/agent-plugins/update-all` answered: the plugins it
/// looked at and moved, the ones it left, and how many were already current.
class PluginUpdateAllSummary {
  const PluginUpdateAllSummary({
    this.results = const [],
    this.skipped = const [],
    this.current = 0,
  });

  final List<PluginUpdateResult> results;
  final List<PluginUpdateSkip> skipped;

  /// Plugins Hermes found already up to date without putting them in the plan.
  final int current;

  int get updated => _count(PluginUpdateStatus.updated);
  int get needsReview => _count(PluginUpdateStatus.needsReview);
  int get failed => _count(PluginUpdateStatus.failed);
  int get alreadyCurrent => _count(PluginUpdateStatus.current) + current;
  int get skippedCount => skipped.length;

  int _count(PluginUpdateStatus status) =>
      results.where((result) => result.status == status).length;

  /// True when the answer named a plugin or a count.
  bool get namesAnything =>
      results.isNotEmpty || skipped.isNotEmpty || current > 0;

  /// Reads the answer leniently: a body that is not a map is not a summary
  /// (null); missing lists are empty; a row without a non-empty name is left
  /// out; an unknown status reads as [PluginUpdateStatus.finished].
  static PluginUpdateAllSummary? fromJson(Object? data) {
    if (data is! Map) return null;
    return PluginUpdateAllSummary(
      results: [
        for (final row in _rows(data['results']))
          if (row case {'name': final String name} when name.isNotEmpty)
            PluginUpdateResult(
              name: name,
              status: _status(row['status']),
              detail: _text(row['detail']) ?? '',
            ),
      ],
      skipped: [
        for (final row in _rows(data['skipped']))
          if (row case {'name': final String name} when name.isNotEmpty)
            PluginUpdateSkip(name: name, reason: _text(row['reason']) ?? ''),
      ],
      current: switch (data['current']) {
        final num value when value > 0 => value.round(),
        _ => 0,
      },
    );
  }

  static Iterable<Map<String, dynamic>> _rows(Object? value) =>
      value is List ? value.whereType<Map<String, dynamic>>() : const [];

  static String? _text(Object? value) =>
      value is String && value.isNotEmpty ? value : null;

  static PluginUpdateStatus _status(Object? value) => switch (value) {
    'updated' => PluginUpdateStatus.updated,
    'current' => PluginUpdateStatus.current,
    'failed' => PluginUpdateStatus.failed,
    'needs_review' => PluginUpdateStatus.needsReview,
    _ => PluginUpdateStatus.finished,
  };
}

/// The server's `GET`/`PUT /api/dashboard/plugins/auto-update` answer: whether
/// it applies safe updates by itself, and how often it checks.
class PluginAutoUpdateState {
  const PluginAutoUpdateState({required this.enabled, this.checkHours});

  final bool enabled;

  /// `check_hours` when the server gave a usable number.
  final int? checkHours;

  PluginAutoUpdateState copyWith({bool? enabled}) => PluginAutoUpdateState(
    enabled: enabled ?? this.enabled,
    checkHours: checkHours,
  );

  /// Null when the body carries no boolean `auto_apply`: the app never
  /// assumes a value it did not read.
  static PluginAutoUpdateState? fromJson(Object? data) {
    if (data is! Map) return null;
    final autoApply = data['auto_apply'];
    if (autoApply is! bool) return null;
    final hours = data['check_hours'];
    return PluginAutoUpdateState(
      enabled: autoApply,
      checkHours: switch (hours) {
        final num value when value > 0 => value.round(),
        _ => null,
      },
    );
  }
}

/// What a `PUT /api/dashboard/plugins/auto-update` produced.
sealed class PluginAutoUpdateWrite {
  const PluginAutoUpdateWrite();
}

/// The server applied the change and answered its new state.
class PluginAutoUpdateWritten extends PluginAutoUpdateWrite {
  const PluginAutoUpdateWritten(this.state);

  final PluginAutoUpdateState state;
}

/// The server refused with a 4xx; [message] is its own reason when it gave one.
class PluginAutoUpdateRefused extends PluginAutoUpdateWrite {
  const PluginAutoUpdateRefused(this.message);

  final String? message;
}

/// No answer, a dropped connection, a 5xx, or a body without a boolean: the
/// write may or may not have happened. It is checked by reading, never resent.
class PluginAutoUpdateUnconfirmed extends PluginAutoUpdateWrite {
  const PluginAutoUpdateUnconfirmed();
}

/// What a `POST /api/dashboard/agent-plugins/update-all` produced.
sealed class PluginUpdateAllAnswer {
  const PluginUpdateAllAnswer();
}

/// The run finished and named what it did.
class PluginUpdateAllDone extends PluginUpdateAllAnswer {
  const PluginUpdateAllDone(this.summary);

  final PluginUpdateAllSummary summary;
}

/// The server refused with a 4xx; [message] is its own reason when it gave one.
class PluginUpdateAllRefused extends PluginUpdateAllAnswer {
  const PluginUpdateAllRefused(this.message);

  final String? message;
}

/// No answer, a dropped connection, a 5xx, or a body that is not an object.
class PluginUpdateAllUnconfirmed extends PluginUpdateAllAnswer {
  const PluginUpdateAllUnconfirmed();
}

/// The server has no update-all route (404 or 405).
class PluginUpdateAllUnsupported extends PluginUpdateAllAnswer {
  const PluginUpdateAllUnsupported();
}
