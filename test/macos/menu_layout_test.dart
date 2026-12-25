import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/macos/mac_commands.dart';
import 'package:hermes_app/src/macos/menu_layout.dart';

String _chord(SingleActivator activator) =>
    '${activator.control ? '⌃' : ''}${activator.alt ? '⌥' : ''}'
    '${activator.shift ? '⇧' : ''}${activator.meta ? '⌘' : ''}'
    '${activator.trigger.keyLabel}';

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  const ipad = MenuPlatform.ipad;

  List<String> items(MenuSection section) => [
    for (final (index, group) in section.groupsOn(ipad).indexed) ...[
      if (index > 0) '-',
      for (final entry in group)
        entry.shortcutOn(ipad) == null
            ? entry.label(en)
            : '${entry.label(en)} ${_chord(entry.shortcutOn(ipad)!)}',
    ],
  ];

  test('the iPad layout lists the sections, items and chords of the spec', () {
    final sections = {
      for (final section in menuLayout) section.label(en): items(section),
    };
    expect(sections, {
      'Pocketwing': [
        'About Pocketwing',
        '-',
        'Settings… ⌘,',
        '-',
        'Connection Details',
        'Sign Out…',
      ],
      'File': ['New Chat ⌘N'],
      'Edit': ['Find in Conversation… ⌥⌘F'],
      'View': [
        'Reload ⌘R',
        '-',
        'Back ⌘[',
        'Enclosing Folder',
        '-',
        'Command Palette… ⌘K',
      ],
      'Chat': [
        'Find… ⌘F',
        '-',
        'Pin ⇧⌘P',
        'Rename…',
        'Copy Transcript',
        'Export Chat as JSON…',
        '-',
        'Archive',
        'Delete…',
      ],
      'Help': ['Pocketwing Help'],
    });
  });

  test('no platform repeats a chord or takes one twice', () {
    for (final platform in MenuPlatform.values) {
      final seen = <String, MacCommand>{};
      for (final section in menuLayout) {
        for (final group in section.groupsOn(platform)) {
          for (final entry in group) {
            for (final chord in entry.shortcutsOn(platform)) {
              final text = _chord(chord);
              expect(
                seen.containsKey(text),
                isFalse,
                reason:
                    '$text is declared by ${seen[text]} and ${entry.command} '
                    'on $platform',
              );
              seen[text] = entry.command;
            }
          }
        }
      }
    }
  });

  test('Find in Conversation has its own chord and leaves Command-F alone', () {
    for (final platform in MenuPlatform.values) {
      final entry = menuLayout
          .expand((section) => section.groupsOn(platform))
          .expand((group) => group)
          .firstWhere((e) => e.command == MacCommand.findInConversation);
      final chords = [
        for (final chord in entry.shortcutsOn(platform)) _chord(chord),
      ];
      expect(chords, isNotEmpty);
      expect(chords, isNot(contains('⌘F')));
      expect(chords, isNot(contains('⌃F')));
      expect(chords, isNot(contains('⇧⌘F')));
      expect(chords, isNot(contains('⌃⇧F')));
    }
  });

  test('the iPad layout leaves out the commands of the Mac windows', () {
    final commands = {
      for (final section in menuLayout)
        for (final group in section.groupsOn(ipad))
          for (final entry in group) entry.command,
    };
    expect(
      commands.intersection({
        MacCommand.openInNewWindow,
        MacCommand.closeWindow,
        MacCommand.showMainWindow,
        MacCommand.toggleSidebar,
        MacCommand.toggleInspector,
      }),
      isEmpty,
    );
  });

  test('no iPad chord repeats or takes a text editing key', () {
    final chords = [
      for (final section in menuLayout)
        for (final group in section.groupsOn(ipad))
          for (final entry in group)
            if (entry.shortcutOn(ipad) case final activator?) _chord(activator),
    ];
    expect(chords.toSet(), hasLength(chords.length));
    expect(
      chords.toSet().intersection({
        '⌘C',
        '⌘V',
        '⌘X',
        '⌘A',
        '⌘Z',
        '⇧⌘Z',
        '⌘Backspace',
      }),
      isEmpty,
    );
  });

  test(
    'the Mac lists Reload, Enclosing Folder and the change steps in View',
    () {
      final view = menuLayout.firstWhere((section) => section.id == 'view');
      final entries = {
        for (final group in view.groupsOn(MenuPlatform.mac))
          for (final entry in group) entry.command: entry,
      };
      String chord(MacCommand command) =>
          _chord(entries[command]!.shortcutOn(MenuPlatform.mac)!);
      expect(chord(MacCommand.reload), '⌘R');
      expect(chord(MacCommand.enclosingFolder), '⌘Arrow Up');
      expect(chord(MacCommand.previousChange), '⌥Arrow Up');
      expect(chord(MacCommand.nextChange), '⌥Arrow Down');
      expect(entries[MacCommand.previousChange]!.label(en), 'Previous Change');
      expect(entries[MacCommand.nextChange]!.label(en), 'Next Change');
    },
  );

  test('the iPad keeps the arrow keys for text and has no change steps', () {
    final entries = {
      for (final section in menuLayout)
        for (final group in section.groupsOn(ipad))
          for (final entry in group) entry.command: entry,
    };
    expect(entries[MacCommand.enclosingFolder]!.shortcutOn(ipad), isNull);
    expect(entries.containsKey(MacCommand.previousChange), isFalse);
    expect(entries.containsKey(MacCommand.nextChange), isFalse);
  });

  test('the Mac keeps Delete… on Command-Delete', () {
    final delete = menuLayout
        .expand((section) => section.groupsOn(MenuPlatform.mac))
        .expand((group) => group)
        .firstWhere((entry) => entry.command == MacCommand.deleteThread);
    expect(_chord(delete.shortcutOn(MenuPlatform.mac)!), '⌘Backspace');
  });
}
