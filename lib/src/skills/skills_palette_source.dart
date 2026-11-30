import '../command_palette/content_palette_source.dart';
import '../command_palette/palette_models.dart';
import 'hermes_skills_repository.dart';
import 'skills_controller.dart';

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
  required SkillsController controller,
  required void Function(HermesSkill skill) open,
  required String Function() loadingHint,
}) => ContentPaletteSource(
  id: 'skills',
  changes: controller,
  loadingHint: loadingHint,
  loadedRows: () => (
    loaded: controller.status == SkillsStatus.ready,
    rows: skillsPaletteRows([
      for (final group in controller.groups) ...group.skills,
    ], open),
  ),
);
