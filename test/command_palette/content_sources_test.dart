import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/command_palette/content_palette_source.dart';
import 'package:hermes_app/src/command_palette/palette_models.dart';
import 'package:hermes_app/src/command_palette/palette_sources.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hermes_app/src/kanban/kanban_models.dart';
import 'package:hermes_app/src/kanban/kanban_palette_source.dart';
import 'package:hermes_app/src/profiles/hermes_profiles_repository.dart';
import 'package:hermes_app/src/profiles/profiles_palette_source.dart';
import 'package:hermes_app/src/schedules/schedule_models.dart';
import 'package:hermes_app/src/schedules/schedules_palette_source.dart';
import 'package:hermes_app/src/skills/hermes_skills_repository.dart';
import 'package:hermes_app/src/skills/skills_palette_source.dart';

void main() {
  test('board tasks name their column and open their card', () {
    final opened = <String>[];
    final board = KanbanBoard(
      columns: [
        KanbanColumn(
          name: 'Doing',
          tasks: [
            KanbanTask.fromJson({'id': 't1', 'title': 'Fix the release'}),
          ],
        ),
      ],
    );

    final rows = kanbanPaletteRows(board, (task) => opened.add(task.id));
    expect(rows.single.kind, PaletteKind.boardCard);
    expect(rows.single.label, 'Fix the release');
    expect(rows.single.detail, 'Doing');
    rows.single.onRun!();
    expect(opened, ['t1']);
  });

  test('schedules name when they run and open their detail', () {
    final opened = <String>[];
    final job = CronJob(
      id: 'j1',
      name: 'Morning brief',
      scheduleDisplay: 'Daily 07:00',
    );

    final rows = schedulesPaletteRows([job], (job) => opened.add(job.id));
    expect(rows.single.kind, PaletteKind.schedule);
    expect(rows.single.label, 'Morning brief');
    expect(rows.single.detail, 'Daily 07:00');
    rows.single.onRun!();
    expect(opened, ['j1']);
  });

  test('a schedule without a name is named by its prompt', () {
    final rows = schedulesPaletteRows(const [
      CronJob(id: 'j2', name: '', prompt: 'Check the price of the GPU'),
    ], (_) {});
    expect(rows.single.label, 'Check the price of the GPU');
  });

  test('skills name their category and open the skill', () {
    final opened = <String>[];
    final rows = skillsPaletteRows(const [
      HermesSkill(name: 'deploy', category: 'Ops'),
    ], (skill) => opened.add(skill.name));
    expect(rows.single.kind, PaletteKind.skill);
    expect(rows.single.label, 'deploy');
    expect(rows.single.detail, 'Ops');
    rows.single.onRun!();
    expect(opened, ['deploy']);
  });

  test('profiles use their label and open their page', () {
    final opened = <String>[];
    final rows = profilesPaletteRows(const [
      HermesProfile(name: 'work', displayName: 'Work'),
    ], opened.add);
    expect(rows.single.kind, PaletteKind.profile);
    expect(rows.single.label, 'Work');
    rows.single.onRun!();
    expect(opened, ['work']);
  });

  test('a source that has not loaded reports its hint and no rows', () {
    var loaded = false;
    final source = ContentPaletteSource(
      id: 'test',
      loadingHint: () => 'Still loading…',
      loadedRows: () => (
        loaded: loaded,
        rows: loaded
            ? const [PaletteResult(kind: PaletteKind.skill, label: 'deploy')]
            : const <PaletteResult>[],
      ),
    );

    expect(source.loaded, isFalse);
    expect(source.notLoadedHint(), 'Still loading…');
    expect(source.search('deploy'), isEmpty);

    loaded = true;
    expect(source.loaded, isTrue);
    expect(source.notLoadedHint(), isEmpty);
    expect(source.search('deploy').single.label, 'deploy');
  });

  test('a source listens to what its screen reports', () {
    final changes = ChangeNotifier();
    addTearDown(changes.dispose);
    final source = ContentPaletteSource(
      id: 'test',
      changes: changes,
      loadingHint: () => '',
      loadedRows: () => (loaded: true, rows: const <PaletteResult>[]),
    );
    expect(source.changes, same(changes));
  });

  testWidgets('a screen source registers while mounted and goes on dispose', (
    tester,
  ) async {
    final sources = PaletteSources();
    addTearDown(sources.dispose);
    final source = ContentPaletteSource(
      id: 'test',
      loadingHint: () => 'Still loading…',
      loadedRows: () => (loaded: true, rows: const <PaletteResult>[]),
    );

    await tester.pumpWidget(
      PaletteSourceScope(
        sources: sources,
        child: ProvidesPaletteSource(source: source, child: const SizedBox()),
      ),
    );
    expect(sources.sources, [source]);

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: PaletteSourceScope(sources: sources, child: const SizedBox()),
      ),
    );
    expect(sources.sources, isEmpty);
  });

  test('a source that settles without data is loaded, not still loading', () {
    var boardSettled = false;
    final kanban = kanbanPaletteSource(
      board: () => null,
      loaded: () => boardSettled,
      open: (_) {},
      loadingHint: () => 'Still loading…',
    );
    expect(kanban.loaded, isFalse);
    expect(kanban.notLoadedHint(), 'Still loading…');
    // A failed first read is settled: no "still loading" line.
    boardSettled = true;
    expect(kanban.loaded, isTrue);
    expect(kanban.notLoadedHint(), isEmpty);

    var jobsLoaded = false;
    final schedules = schedulesPaletteSource(
      jobs: () => const [],
      loaded: () => jobsLoaded,
      open: (_) {},
      loadingHint: () => 'Still loading…',
    );
    expect(schedules.loaded, isFalse);
    jobsLoaded = true;
    expect(schedules.loaded, isTrue);
    expect(schedules.notLoadedHint(), isEmpty);

    final skills = skillsPaletteSource(
      skills: () => const [],
      loaded: () => true,
      open: (_) {},
      loadingHint: () => 'Still loading…',
    );
    expect(skills.loaded, isTrue);

    final profiles = profilesPaletteSource(
      profiles: () => const [],
      loaded: () => true,
      open: (_) {},
      loadingHint: () => 'Still loading…',
    );
    expect(profiles.loaded, isTrue);
  });
}
