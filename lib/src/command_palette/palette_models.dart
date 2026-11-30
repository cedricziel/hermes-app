import 'package:flutter/foundation.dart';

import '../navigation/keyboard_shortcut_models.dart';

/// What a palette row opens. Fixed names only: they are what a breadcrumb may
/// record.
enum PaletteKind {
  command,
  destination,
  chat,
  boardCard,
  schedule,
  skill,
  profile,
}

/// Which section of the palette a source feeds.
enum PaletteGroupKind { destinations, chats, content }

/// A stretch of a chat result's text, [match] when the search found it.
typedef PaletteMatch = ({String text, bool match});

/// One row of the palette, as a plain model: a kind, the words to show, the
/// chords of a command, and the callback that runs it.
@immutable
class PaletteResult {
  const PaletteResult({
    required this.kind,
    required this.label,
    this.detail,
    this.match,
    this.chords = const [],
    this.enabled = true,
    this.disabledReason,
    this.onRun,
  });

  final PaletteKind kind;
  final String label;

  /// A profile, a column, a schedule's next run: shown after the label, or
  /// under it when the line is full.
  final String? detail;

  /// The matching text of a chat result, with the matched run marked.
  final List<PaletteMatch>? match;

  /// The chords the platform's menu shows for a command.
  final List<ShortcutChord> chords;

  /// False for an offered command its screen cannot run now; such a row is
  /// shown, never run.
  final bool enabled;

  /// Why a disabled row cannot run, when the screen said.
  final String? disabledReason;

  final VoidCallback? onRun;

  PaletteResult copyWith({
    String? detail,
    List<PaletteMatch>? match,
    bool? enabled,
    String? disabledReason,
    VoidCallback? onRun,
  }) => PaletteResult(
    kind: kind,
    label: label,
    detail: detail ?? this.detail,
    match: match ?? this.match,
    chords: chords,
    enabled: enabled ?? this.enabled,
    disabledReason: disabledReason ?? this.disabledReason,
    onRun: onRun ?? this.onRun,
  );
}

/// A section of the list. [total] is how many rows matched before the cap,
/// and [hints] are the lines for sources that have loaded nothing yet.
@immutable
class PaletteGroup {
  const PaletteGroup({
    required this.label,
    required this.results,
    this.total = 0,
    this.hints = const [],
  });

  final String label;
  final List<PaletteResult> results;
  final int total;
  final List<String> hints;

  bool get isEmpty => results.isEmpty && hints.isEmpty;
}

/// What the overlay draws: the query, the grouped results, the selected flat
/// row, and whether a chat search is still out.
@immutable
class PaletteView {
  const PaletteView({
    required this.query,
    required this.groups,
    required this.selected,
    required this.loading,
  });

  final String query;
  final List<PaletteGroup> groups;

  /// The selected row, counted across groups in display order; null when
  /// nothing is selectable.
  final int? selected;

  /// Whether the chat search is running.
  final bool loading;

  bool get isEmpty => groups.every((group) => group.isEmpty);

  /// Every row in display order, groups flattened.
  List<PaletteResult> get rows => [
    for (final group in groups) ...group.results,
  ];

  PaletteResult? get selectedResult {
    final index = selected;
    final all = rows;
    if (index == null || index < 0 || index >= all.length) return null;
    return all[index];
  }
}

/// The palette's words, resolved from the app's localizations by the route and
/// passed to the plain-model overlay.
@immutable
class PaletteCopy {
  const PaletteCopy({
    required this.fieldLabel,
    required this.hint,
    required this.commands,
    required this.destinations,
    required this.chats,
    required this.content,
    required this.noResults,
    required this.noResultsHint,
    required this.footer,
    required this.count,
    required this.cut,
    required this.notAvailable,
  });

  final String fieldLabel;
  final String hint;
  final String commands;
  final String destinations;
  final String chats;
  final String content;
  final String noResults;
  final String noResultsHint;
  final String footer;
  final String Function(int count) count;
  final String Function(int shown) cut;
  final String notAvailable;
}
