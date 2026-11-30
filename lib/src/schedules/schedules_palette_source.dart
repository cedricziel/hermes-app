import 'package:flutter/foundation.dart';

import '../command_palette/content_palette_source.dart';
import '../command_palette/palette_models.dart';
import 'schedule_models.dart';

/// The profile's schedules as palette rows, each naming when it runs.
List<PaletteResult> schedulesPaletteRows(
  List<CronJob> jobs,
  void Function(CronJob job) open,
) => [
  for (final job in jobs)
    PaletteResult(
      kind: PaletteKind.schedule,
      label: job.title,
      detail: job.scheduleWords.isEmpty ? null : job.scheduleWords,
      onRun: () => open(job),
    ),
];

/// The schedules the screen holds, while it is on screen.
ContentPaletteSource schedulesPaletteSource({
  required List<CronJob> Function() jobs,
  required bool Function() loaded,
  required void Function(CronJob job) open,
  required String Function() loadingHint,
  Listenable? changes,
}) => ContentPaletteSource(
  id: 'schedules',
  changes: changes,
  loadingHint: loadingHint,
  loadedRows: () =>
      (loaded: loaded(), rows: schedulesPaletteRows(jobs(), open)),
);
