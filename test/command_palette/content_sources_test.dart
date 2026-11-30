import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/command_palette/content_palette_source.dart';
import 'package:hermes_app/src/command_palette/palette_models.dart';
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
    expect(rows.single.detail, isNotEmpty);
    rows.single.onRun!();
    expect(opened, ['j1']);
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
}
