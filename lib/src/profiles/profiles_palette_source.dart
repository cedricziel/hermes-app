import 'package:flutter/foundation.dart';

import '../command_palette/content_palette_source.dart';
import '../command_palette/palette_models.dart';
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
  required List<HermesProfile> Function() profiles,
  required bool Function() loaded,
  required void Function(String name) open,
  required String Function() loadingHint,
  Listenable? changes,
}) => ContentPaletteSource(
  id: 'profiles',
  changes: changes,
  loadingHint: loadingHint,
  loadedRows: () =>
      (loaded: loaded(), rows: profilesPaletteRows(profiles(), open)),
);
