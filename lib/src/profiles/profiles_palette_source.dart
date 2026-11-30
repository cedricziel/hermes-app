import '../command_palette/content_palette_source.dart';
import '../command_palette/palette_models.dart';
import 'chat_profiles.dart';
import 'hermes_profiles_repository.dart';

/// The server's profiles as palette rows, each opening the profile's page.
List<PaletteResult> profilesPaletteRows(
  List<HermesProfile> profiles,
  void Function(String name) open,
) => [
  for (final profile in profiles)
    PaletteResult(
      kind: PaletteKind.profile,
      label: profile.label,
      onRun: () => open(profile.name),
    ),
];

/// The profiles the page holds, while it is on screen.
ContentPaletteSource profilesPaletteSource({
  required ChatProfiles profiles,
  required void Function(String name) open,
  required String Function() loadingHint,
}) => ContentPaletteSource(
  id: 'profiles',
  changes: profiles,
  loadingHint: loadingHint,
  loadedRows: () => (
    loaded: profiles.profiles.isNotEmpty,
    rows: profilesPaletteRows(profiles.profiles, open),
  ),
);
