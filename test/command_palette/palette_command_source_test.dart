import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/command_palette/palette_command_source.dart';
import 'package:hermes_app/src/command_palette/palette_models.dart';
import 'package:hermes_app/src/macos/mac_commands.dart';
import 'package:hermes_app/src/macos/menu_layout.dart';

final _l10n = lookupAppLocalizations(const Locale('en'));

MacCommandRegistry _registry({
  Map<MacCommand, MacCommandHandler> commands = const {
    MacCommand.newChat: MacCommandHandler(_nothing),
    MacCommand.renameThread: MacCommandHandler(
      null,
      disabledReason: 'Select a chat first',
    ),
    MacCommand.commandPalette: MacCommandHandler(_nothing),
    // Offered, so the desktop assertion below tests platform filtering and
    // not a command no scope registered.
    MacCommand.toggleInspector: MacCommandHandler(_nothing),
  },
}) {
  final registry = MacCommandRegistry();
  for (final entry in commands.entries) {
    registry.register({entry.key: entry.value});
  }
  return registry;
}

void _nothing() {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'lists the offered commands in menu order, without the palette itself',
    () {
      final registry = _registry();
      addTearDown(registry.dispose);
      final rows = paletteCommandResults(
        registry: registry,
        l10n: _l10n,
        platform: MenuPlatform.mac,
        notAvailable: 'Not available here',
      );

      final labels = rows.map((row) => row.label).toList();
      expect(labels, contains('New Chat'));
      expect(labels, contains('Rename…'));
      expect(labels, isNot(contains('Command Palette…')));
      expect(labels.indexOf('New Chat'), lessThan(labels.indexOf('Rename…')));
      expect(
        rows.firstWhere((row) => row.label == 'New Chat').chords.first.text,
        '⌘+N',
      );
    },
  );

  test('a command with no visible scope is left out', () {
    final registry = _registry();
    addTearDown(registry.dispose);
    final rows = paletteCommandResults(
      registry: registry,
      l10n: _l10n,
      platform: MenuPlatform.mac,
      notAvailable: 'Not available here',
    );
    expect(rows.map((row) => row.label), isNot(contains('Delete…')));
  });

  test('a disabled command keeps its reason', () {
    final registry = _registry();
    addTearDown(registry.dispose);
    final row = paletteCommandResults(
      registry: registry,
      l10n: _l10n,
      platform: MenuPlatform.mac,
      notAvailable: 'Not available here',
    ).firstWhere((row) => row.label == 'Rename…');

    expect(row.enabled, isFalse);
    expect(row.disabledReason, 'Select a chat first');
    expect(row.onRun, isNull);
  });

  test('the iPad lists its own menus, with the Apple chords', () {
    final registry = _registry(
      commands: {
        MacCommand.newChat: MacCommandHandler(_nothing),
        MacCommand.openInNewWindow: MacCommandHandler(_nothing),
      },
    );
    addTearDown(registry.dispose);
    final rows = paletteCommandResults(
      registry: registry,
      l10n: _l10n,
      platform: MenuPlatform.ipad,
      notAvailable: 'Not available here',
    );

    expect(rows.map((row) => row.label), isNot(contains('Open in New Window')));
    expect(
      rows.firstWhere((row) => row.label == 'New Chat').chords.first.text,
      '⌘+N',
    );
  });

  test('Windows and Linux list the desktop entries with Ctrl chords', () {
    final registry = _registry();
    addTearDown(registry.dispose);
    final rows = paletteCommandResults(
      registry: registry,
      l10n: _l10n,
      platform: MenuPlatform.desktop,
      notAvailable: 'Not available here',
    );

    expect(
      rows.firstWhere((row) => row.label == 'New Chat').chords.first.text,
      'Ctrl+N',
    );
    expect(rows.map((row) => row.label), isNot(contains('Show Inspector')));
  });

  test('every row is a command that can explain itself', () {
    final registry = _registry();
    addTearDown(registry.dispose);
    final rows = paletteCommandResults(
      registry: registry,
      l10n: _l10n,
      platform: MenuPlatform.mac,
      notAvailable: 'Not available here',
    );
    for (final row in rows) {
      expect(row.kind, PaletteKind.command);
      if (!row.enabled) expect(row.disabledReason, isNotNull);
    }
  });

  test('a screen\'s title replaces the menu label, as Pin becomes Unpin', () {
    final registry = _registry(
      commands: {
        MacCommand.pinThread: MacCommandHandler(_nothing, title: 'Unpin'),
      },
    );
    addTearDown(registry.dispose);
    final row = paletteCommandResults(
      registry: registry,
      l10n: _l10n,
      platform: MenuPlatform.mac,
      notAvailable: 'Not available here',
    ).firstWhere((row) => row.label == 'Unpin');
    expect(row.enabled, isTrue);
  });
}
