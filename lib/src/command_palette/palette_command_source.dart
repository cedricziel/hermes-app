import '../../l10n/l10n.dart';
import '../macos/mac_commands.dart';
import '../macos/menu_layout.dart';
import '../navigation/keyboard_shortcuts.dart';
import '../navigation/keyboard_shortcut_models.dart';
import 'palette_models.dart';

/// The command rows of the palette: every entry of the menus the screen in
/// front offers, in menu order, with the label and chord the menu shows.
///
/// A command no menu lists is left out, as is one no visible screen offers.
/// The iPad's rows follow the iPad's menus (no Open in New Window, no Show
/// Inspector), while their chords are written the Apple way.
List<PaletteResult> paletteCommandResults({
  required MacCommandRegistry registry,
  required AppLocalizations l10n,
  required MenuPlatform platform,
  required String notAvailable,
}) {
  final offers = {for (final offer in registry.offers) offer.command: offer};
  final seen = <MacCommand>{};
  return [
    for (final section in menuLayout)
      for (final group in section.groupsOn(platform))
        for (final entry in group)
          if (seen.add(entry.command) &&
              entry.command != MacCommand.commandPalette)
            if (offers[entry.command] case final offer?)
              PaletteResult(
                kind: PaletteKind.command,
                // A screen's title replaces the menu's, as Pin becomes Unpin.
                label: offer.title ?? entry.label(l10n),
                chords: _chordsOf(entry, platform, l10n),
                enabled: offer.enabled,
                disabledReason: offer.enabled
                    ? null
                    : (offer.disabledReason ?? notAvailable),
                onRun: offer.onInvoke,
              ),
  ];
}

List<ShortcutChord> _chordsOf(
  MenuEntry entry,
  MenuPlatform platform,
  AppLocalizations l10n,
) {
  if (platform == MenuPlatform.ipad) {
    return [
      for (final chord in entry.shortcutsOn(MenuPlatform.ipad))
        macChordOf(chord),
    ];
  }
  return chordsOf(entry, platform, l10n);
}
