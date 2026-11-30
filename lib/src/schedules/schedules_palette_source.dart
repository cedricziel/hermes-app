import '../command_palette/content_palette_source.dart';
import '../command_palette/palette_models.dart';
import 'schedule_models.dart';
import 'schedules_controller.dart';

/// The profile's schedules as palette rows, each naming when it runs.
List<PaletteResult> schedulesPaletteRows(
  List<CronJob> jobs,
  void Function(CronJob job) open,
) => [
  for (final job in jobs)
    PaletteResult(
      kind: PaletteKind.schedule,
      label: job.name,
      detail: job.scheduleWords.isEmpty ? null : job.scheduleWords,
      onRun: () => open(job),
    ),
];

/// The schedules the screen holds, while it is on screen.
ContentPaletteSource schedulesPaletteSource({
  required SchedulesController controller,
  required void Function(CronJob job) open,
  required String Function() loadingHint,
}) => ContentPaletteSource(
  id: 'schedules',
  changes: controller,
  loadingHint: loadingHint,
  loadedRows: () => (
    loaded: controller.loaded,
    rows: schedulesPaletteRows(controller.jobs, open),
  ),
);
