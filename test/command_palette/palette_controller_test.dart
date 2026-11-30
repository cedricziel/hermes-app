import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/command_palette/command_palette_controller.dart';
import 'package:hermes_app/src/command_palette/palette_models.dart';
import 'package:hermes_app/src/command_palette/palette_sources.dart';

const _copy = PaletteCopy(
  fieldLabel: 'Search commands and content',
  hint: 'Type a command or search',
  commands: 'Commands',
  destinations: 'Destinations',
  chats: 'Chats',
  content: 'Content',
  noResults: 'Nothing matches.',
  noResultsHint: 'Try a command name, a chat or a card.',
  footer: '↑↓ to move',
  count: _count,
  cut: _cut,
  notAvailable: 'Not available here',
);

String _count(int count) => '$count results';
String _cut(int shown) => 'Showing the first $shown';

PaletteResult _result(
  String label, {
  PaletteKind kind = PaletteKind.command,
  bool enabled = true,
  String? detail,
  VoidCallback? onRun,
}) => PaletteResult(
  kind: kind,
  label: label,
  detail: detail,
  enabled: enabled,
  onRun: enabled ? (onRun ?? () {}) : null,
);

class _FakeSource extends PaletteSource {
  _FakeSource(
    this.id,
    this.group, {
    this.rows = const [],
    this.isLoaded = true,
    this.hint = '',
    this.changesOverride,
    this.queryHook,
  });

  @override
  final String id;
  @override
  final PaletteGroupKind group;
  final List<PaletteResult> rows;
  final bool isLoaded;
  final String hint;
  final ValueChanged<String>? queryHook;
  final Listenable? changesOverride;

  @override
  bool get loaded => isLoaded;
  @override
  Listenable? get changes => changesOverride;
  @override
  int get cap => 3;

  @override
  String notLoadedHint() => hint;

  @override
  List<PaletteResult> search(String query) => rows;

  @override
  void onQueryChanged(String query) => queryHook?.call(query);
}

CommandPaletteController _controller({
  List<PaletteResult> commands = const [],
  List<PaletteSource> sources = const [],
  void Function(PaletteResult)? onRun,
}) {
  final registry = PaletteSources();
  for (final source in sources) {
    registry.register(source);
  }
  return CommandPaletteController(
    commands: commands,
    sources: registry,
    copy: _copy,
    onRun: onRun ?? (_) {},
  );
}

void main() {
  test('an empty query lists the enabled commands only, in order', () {
    final controller = _controller(
      commands: [
        _result('New Chat'),
        _result('Delete…', enabled: false),
        _result('Rename…'),
      ],
    );
    addTearDown(controller.dispose);

    expect(controller.view.rows.map((r) => r.label), ['New Chat', 'Rename…']);
    expect(controller.selected, 0);
  });

  test('a query finds disabled commands and says why', () {
    final controller = _controller(
      commands: [_result('New Chat'), _result('Delete…', enabled: false)],
    );
    addTearDown(controller.dispose);

    controller.setQuery('delete');
    final row = controller.view.rows.single;
    expect(row.label, 'Delete…');
    expect(row.enabled, isFalse);
    expect(row.disabledReason, 'Not available here');
  });

  test('exact label matches come first, then word prefixes', () {
    final controller = _controller(
      commands: [_result('New Chat'), _result('Chat'), _result('Open chat')],
    );
    addTearDown(controller.dispose);

    controller.setQuery('chat');
    expect(controller.view.rows.map((r) => r.label), [
      'Chat',
      'New Chat',
      'Open chat',
    ]);
  });

  test('groups keep their fixed order and per-group caps', () {
    final controller = _controller(
      commands: [_result('Archive')],
      sources: [
        _FakeSource(
          'k',
          PaletteGroupKind.content,
          rows: [
            for (var i = 0; i < 10; i++)
              _result('A card $i', kind: PaletteKind.boardCard),
          ],
        ),
        _FakeSource(
          'd',
          PaletteGroupKind.destinations,
          rows: [_result('All boards', kind: PaletteKind.destination)],
        ),
      ],
    );
    addTearDown(controller.dispose);

    controller.setQuery('a');
    expect(controller.groups.map((g) => g.label), [
      'Commands',
      'Destinations',
      'Content',
    ]);
    expect(controller.groups[1].results.single.label, 'All boards');
    // The fake source caps at three rows and reports all ten matched.
    expect(controller.groups[2].results, hasLength(3));
    expect(controller.groups[2].total, 10);
  });

  test('the total cap keeps later groups off the list', () {
    final controller = CommandPaletteController(
      commands: [for (var i = 0; i < 5; i++) _result('Command $i')],
      sources: PaletteSources(),
      copy: _copy,
      onRun: (_) {},
      totalCap: 2,
    );
    addTearDown(controller.dispose);

    expect(controller.view.rows, hasLength(2));
  });

  test('a source that has not loaded adds a hint only while searching', () {
    final controller = _controller(
      commands: [_result('New Chat')],
      sources: [
        _FakeSource(
          'k',
          PaletteGroupKind.content,
          isLoaded: false,
          hint: 'Open Kanban to search its cards.',
        ),
      ],
    );
    addTearDown(controller.dispose);

    expect(controller.view.groups.single.hints, isEmpty);
    controller.setQuery('release');
    expect(controller.view.groups.last.hints, [
      'Open Kanban to search its cards.',
    ]);
  });

  test('a query change resets the selection; move wraps at both ends', () {
    final controller = _controller(
      commands: [_result('New Chat'), _result('Find…')],
    );
    addTearDown(controller.dispose);

    controller.move(1);
    expect(controller.selected, 1);
    controller.move(1);
    expect(controller.selected, 0);
    controller.move(-1);
    expect(controller.selected, 1);

    controller.setQuery('new');
    expect(controller.selected, 0);
  });

  test('running a disabled row does nothing; an enabled one runs once', () {
    var runs = 0;
    final controller = _controller(
      commands: [
        _result('Delete…', enabled: false),
        _result('Rename…', onRun: () => runs++),
      ],
      onRun: (result) => result.onRun?.call(),
    );
    addTearDown(controller.dispose);

    controller.setQuery('delete');
    controller.runSelected();
    expect(runs, 0);

    controller.setQuery('rename');
    controller.runSelected();
    expect(runs, 1);
  });

  test('a source notifying rebuilds the rows', () {
    final changes = ChangeNotifier();
    addTearDown(changes.dispose);
    final rows = <PaletteResult>[];
    final source = _FakeSource(
      'k',
      PaletteGroupKind.content,
      rows: rows,
      changesOverride: changes,
    );
    final controller = _controller(
      commands: [_result('New Chat')],
      sources: [source],
    );
    addTearDown(controller.dispose);

    controller.setQuery('card');
    expect(controller.view.rows, isEmpty);
    rows.add(_result('Card', kind: PaletteKind.boardCard));
    changes.notifyListeners();
    expect(controller.view.rows.single.label, 'Card');
  });

  test('every query reaches a source that searches over the network', () {
    final seen = <String>[];
    final controller = _controller(
      sources: [_FakeSource('c', PaletteGroupKind.chats, queryHook: seen.add)],
    );
    addTearDown(controller.dispose);

    controller.setQuery('rel');
    expect(seen, ['rel']);
  });
}
