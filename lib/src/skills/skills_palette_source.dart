import 'package:flutter/foundation.dart';

import '../command_palette/content_palette_source.dart';
import '../command_palette/palette_models.dart';
import 'hermes_skills_repository.dart';

/// The profile's skills as palette rows, each naming its category.
List<PaletteResult> skillsPaletteRows(
  List<HermesSkill> skills,
  void Function(HermesSkill skill) open,
) => [
  for (final skill in skills)
    PaletteResult(
      kind: PaletteKind.skill,
      label: skill.name,
      detail: skill.category.isEmpty ? null : skill.category,
      onRun: () => open(skill),
    ),
];

/// The skills the screen holds, while it is on screen.
ContentPaletteSource skillsPaletteSource({
  required List<HermesSkill> Function() skills,
  required bool Function() loaded,
  required void Function(HermesSkill skill) open,
  required String Function() loadingHint,
  Listenable? changes,
}) => ContentPaletteSource(
  id: 'skills',
  changes: changes,
  loadingHint: loadingHint,
  loadedRows: () => (loaded: loaded(), rows: skillsPaletteRows(skills(), open)),
);
