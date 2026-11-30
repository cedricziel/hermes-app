import 'package:flutter/foundation.dart';

import 'palette_match.dart';
import 'palette_models.dart';
import 'palette_sources.dart';

/// Holds the palette's query, its grouped rows and the selected row. It reads
/// the command snapshot taken when the palette opened and the sources the
/// screens registered; a change in a source rebuilds the list.
class CommandPaletteController extends ChangeNotifier {
  CommandPaletteController({
    required this.commands,
    required this.sources,
    required this.copy,
    required this.onRun,
    this.commandsCap = 20,
    this.groupCap = 10,
    this.totalCap = 50,
  }) {
    sources.addListener(_onSources);
    for (final source in sources.sources) {
      source.changes?.addListener(_onSourceChanged);
      source.start();
    }
    _rebuild(notify: false);
  }

  final List<PaletteResult> commands;
  final PaletteSources sources;
  final PaletteCopy copy;

  /// Runs the chosen row, after the route closed it.
  final void Function(PaletteResult result) onRun;

  final int commandsCap;
  final int groupCap;
  final int totalCap;

  String _query = '';
  String get query => _query;

  List<PaletteGroup> _groups = const [];
  List<PaletteGroup> get groups => _groups;

  int? _selected;
  int? get selected => _selected;

  bool _loading = false;
  bool get loading => _loading;

  List<Listenable> _watched = const [];
  bool _disposed = false;

  PaletteView get view => PaletteView(
    query: _query,
    groups: _groups,
    selected: _selected,
    loading: _loading,
  );

  PaletteResult? get selectedResult => view.selectedResult;

  void setQuery(String query) {
    if (query == _query) return;
    _query = query;
    for (final source in sources.sources) {
      source.onQueryChanged(query);
    }
    _rebuild(selectFirst: true);
  }

  /// Moves the selection by [delta], wrapping at both ends.
  void move(int delta) {
    final count = view.rows.length;
    if (count == 0) return;
    final from = _selected;
    final next = from == null
        ? (delta < 0 ? count - 1 : 0)
        : (from + delta) % count;
    _selected = next < 0 ? next + count : next;
    notifyListeners();
  }

  /// Selects the row at [index] (counted across groups) without running it.
  void select(int index) {
    if (index < 0 || index >= view.rows.length) return;
    if (_selected == index) return;
    _selected = index;
    notifyListeners();
  }

  /// Runs the row at [index], if it is one that can run.
  void runAt(int index) {
    if (index < 0 || index >= view.rows.length) return;
    final result = view.rows[index];
    if (!result.enabled || result.onRun == null) return;
    onRun(result);
  }

  /// Runs the selected row. A disabled row does nothing and leaves the palette
  /// open.
  void runSelected() {
    final index = _selected;
    if (index == null) return;
    runAt(index);
  }

  void _onSources() {
    _watchSources();
    _rebuild();
  }

  void _onSourceChanged() {
    if (_disposed) return;
    _rebuild();
  }

  void _watchSources() {
    for (final watched in _watched) {
      watched.removeListener(_onSourceChanged);
    }
    _watched = [for (final source in sources.sources) ?source.changes];
    for (final watched in _watched) {
      watched.addListener(_onSourceChanged);
    }
    for (final source in sources.sources) {
      source.start();
    }
  }

  void _rebuild({bool selectFirst = false, bool notify = true}) {
    if (_disposed) return;
    final query = _query;
    final all = <PaletteGroup>[];

    final commandRows = _commandRows(query);
    all.add(
      PaletteGroup(
        label: copy.commands,
        results: commandRows.take(commandsCap).toList(),
        total: commandRows.length,
      ),
    );

    for (final (group, label) in [
      (PaletteGroupKind.destinations, copy.destinations),
      (PaletteGroupKind.chats, copy.chats),
      (PaletteGroupKind.content, copy.content),
    ]) {
      final rows = <PaletteResult>[];
      final hints = <String>[];
      var total = 0;
      var loading = false;
      for (final source in sources.inGroup(group)) {
        if (!source.loaded) {
          final hint = source.notLoadedHint();
          if (hint.isNotEmpty) hints.add(hint);
          continue;
        }
        if (source.loading) loading = true;
        final found = source.search(query);
        final matches = group == PaletteGroupKind.chats
            ? found
            : [
                for (final result in found)
                  if (paletteRowScore(query, result.label, result.detail) >= 0)
                    result,
              ];
        total += matches.length;
        for (final result in matches) {
          if (rows.length >= source.cap) break;
          rows.add(result);
        }
      }
      if (group == PaletteGroupKind.chats) _loading = loading;
      all.add(
        PaletteGroup(
          label: label,
          results: rows,
          total: total,
          hints: query.trim().isEmpty ? const [] : hints,
        ),
      );
    }

    // The overall cap keeps the groups in front: a busy content list never
    // pushes commands out of reach.
    var budget = totalCap;
    final kept = <PaletteGroup>[];
    for (final group in all) {
      if (budget <= 0) break;
      if (group.isEmpty && group.hints.isEmpty) continue;
      final shown = group.results.take(budget).toList();
      budget -= shown.length;
      kept.add(
        PaletteGroup(
          label: group.label,
          results: shown,
          total: group.total,
          hints: group.hints,
        ),
      );
    }
    _groups = kept;
    final count = view.rows.length;
    _selected = count == 0
        ? null
        : (selectFirst ? 0 : (_selected ?? 0).clamp(0, count - 1));
    if (notify) notifyListeners();
  }

  List<PaletteResult> _commandRows(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return [
        for (final result in commands)
          if (result.enabled) result,
      ];
    }
    final scored = <(int, int, PaletteResult)>[];
    for (final (index, result) in commands.indexed) {
      final score = paletteRowScore(query, result.label, result.detail);
      if (score < 0) continue;
      scored.add((score, index, result));
    }
    scored.sort((a, b) {
      final byScore = a.$1.compareTo(b.$1);
      return byScore != 0 ? byScore : a.$2.compareTo(b.$2);
    });
    return [
      for (final (_, _, result) in scored)
        result.enabled
            ? result
            : result.copyWith(
                disabledReason: result.disabledReason ?? copy.notAvailable,
              ),
    ];
  }

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    sources.removeListener(_onSources);
    for (final watched in _watched) {
      watched.removeListener(_onSourceChanged);
    }
    _watched = const [];
    for (final source in sources.sources) {
      source.end();
    }
    super.dispose();
  }
}
