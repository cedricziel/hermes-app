import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/command_palette/command_palette_controller.dart';
import 'package:hermes_app/src/command_palette/palette_models.dart';
import 'package:hermes_app/src/command_palette/palette_sources.dart';
import 'package:material_ui/material_ui.dart';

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

class _Source extends PaletteSource {
  _Source(this.id);

  @override
  final String id;
  int starts = 0;

  @override
  PaletteGroupKind get group => PaletteGroupKind.content;

  @override
  String notLoadedHint() => '';

  @override
  List<PaletteResult> search(String query) => const [];

  @override
  void start() => starts++;
}

void main() {
  testWidgets('a source registers while mounted and goes when disposed', (
    tester,
  ) async {
    final sources = PaletteSources();
    addTearDown(sources.dispose);
    final source = _Source('one');

    Widget app(Widget child) => Directionality(
      textDirection: TextDirection.ltr,
      child: PaletteSourceScope(sources: sources, child: child),
    );

    await tester.pumpWidget(
      app(ProvidesPaletteSource(source: source, child: const SizedBox())),
    );
    expect(sources.sources, [source]);

    await tester.pumpWidget(app(const SizedBox()));
    expect(sources.sources, isEmpty);
  });

  test('the controller starts each source once, not on every registration', () {
    final sources = PaletteSources();
    addTearDown(sources.dispose);
    final first = _Source('one');
    sources.register(first);
    final controller = CommandPaletteController(
      commands: const [],
      sources: sources,
      copy: _copy,
      onRun: (_) {},
    );
    addTearDown(controller.dispose);

    expect(first.starts, 1);
    sources.register(_Source('two'));
    expect(first.starts, 1);
  });
}
