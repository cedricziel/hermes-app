import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/kanban/kanban_models.dart';
import 'package:hermes_app/src/kanban/kanban_repository.dart';
import 'package:hermes_app/src/kanban/kanban_board_settings_dialog.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_orchestration_dialog.dart';

import 'support/fake_hermes_server.dart';
import 'support/test_localizations.dart';

void main() {
  group('repository', () {
    test('reads the resolved profiles and the roster', () async {
      final server = FakeHermesServer()
        ..on('GET', '/api/plugins/kanban/orchestration', {
          'orchestrator_profile': 'previous-lead',
          'default_assignee': '',
          'auto_decompose': true,
          'auto_promote_children': true,
          'active_profile': 'default',
          'resolved_orchestrator_profile': 'default',
          'resolved_default_assignee': 'default',
        })
        ..on('GET', '/api/plugins/kanban/profiles', {
          'profiles': [
            {
              'name': 'writer',
              'description': 'Writes the notes.',
              'description_auto': true,
              'is_default': true,
            },
            {'name': 'reviewer'},
          ],
        });
      final repository = KanbanRepository(server.client());

      final settings = await repository.loadOrchestration();
      final roster = await repository.loadProfileRoster();

      expect(settings.orchestratorResolvesElsewhere, isTrue);
      expect(settings.assigneeResolvesElsewhere, isFalse);
      expect(settings.resolvedOrchestratorProfile, 'default');
      expect(roster, hasLength(2));
      expect(roster.first.description, 'Writes the notes.');
      expect(roster.first.descriptionAuto, isTrue);
      expect(roster.last.description, isEmpty);
    });

    test('saves and generates a profile description', () async {
      final server = FakeHermesServer()
        ..on('PATCH', '/api/plugins/kanban/profiles/writer', {
          'ok': true,
          'profile': 'writer',
          'description': 'Release notes',
        })
        ..on('POST', '/api/plugins/kanban/profiles/writer/describe-auto', {
          'ok': false,
          'reason': 'no model configured',
        });
      final repository = KanbanRepository(server.client());

      await repository.saveProfileDescription('writer', 'Release notes');
      final reason = await repository.generateProfileDescription('writer');

      expect(
        jsonBody(
          server
              .requestsTo('PATCH', '/api/plugins/kanban/profiles/writer')
              .single,
        ),
        {'description': 'Release notes'},
      );
      expect(reason, 'no model configured');
    });

    test('reads the projects and sends only the given board fields', () async {
      final server = FakeHermesServer()
        ..on('GET', '/api/plugins/kanban/projects', {
          'projects': [
            {'id': 'p_1', 'slug': 'hermes', 'name': 'Hermes'},
          ],
        })
        ..on('PATCH', '/api/plugins/kanban/boards/ops', {'board': {}});
      final repository = KanbanRepository(server.client());

      final projects = await repository.loadProjects();
      await repository.renameBoard(
        'ops',
        description: '',
        defaultWorkdir: '',
        projectId: 'p_1',
      );

      expect(projects.single.name, 'Hermes');
      expect(
        jsonBody(
          server.requestsTo('PATCH', '/api/plugins/kanban/boards/ops').single,
        ),
        {'description': '', 'default_workdir': '', 'project_id': 'p_1'},
      );
    });

    test('a board carries its project', () {
      final board = KanbanBoardInfo.fromJson({
        'slug': 'ops',
        'name': 'Ops',
        'description': 'Deploys',
        'project_id': 'p_1',
        'project_name': 'Hermes',
      });

      expect(board.description, 'Deploys');
      expect(board.projectId, 'p_1');
      expect(board.projectName, 'Hermes');
    });
  });

  group('dialogs', () {
    late BuildContext context;

    Future<void> open(
      WidgetTester tester,
      Future<void> Function() Function() show,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: kTestLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (c) {
              context = c;
              return const Scaffold(body: SizedBox());
            },
          ),
        ),
      );
      unawaited(show()());
      await tester.pumpAndSettle();
    }

    testWidgets('orchestration shows a stale profile and edits a description', (
      tester,
    ) async {
      final server = FakeHermesServer()
        ..on('GET', '/api/plugins/kanban/orchestration', {
          'orchestrator_profile': 'previous-lead',
          'default_assignee': '',
          'auto_decompose': true,
          'auto_promote_children': true,
          'active_profile': 'default',
          'resolved_orchestrator_profile': 'default',
          'resolved_default_assignee': 'default',
        })
        ..on('GET', '/api/plugins/kanban/profiles', {
          'profiles': [
            {'name': 'previous-lead', 'description': 'Ran the old board.'},
            {'name': 'writer', 'description': ''},
          ],
        })
        ..on('PATCH', '/api/plugins/kanban/profiles/writer', {
          'ok': true,
          'profile': 'writer',
        });
      await open(
        tester,
        () =>
            () => showKanbanOrchestrationDialog(
              context,
              repository: KanbanRepository(server.client()),
            ),
      );

      expect(find.text('Resolves to default'), findsOneWidget);
      expect(find.text('No description yet'), findsOneWidget);

      await tester.ensureVisible(find.text('writer'));
      await tester.tap(find.text('writer'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Writes the notes.');
      await tester.tap(find.widgetWithText(FilledButton, 'Save').last);
      await tester.pumpAndSettle();

      expect(
        jsonBody(
          server
              .requestsTo('PATCH', '/api/plugins/kanban/profiles/writer')
              .single,
        ),
        {'description': 'Writes the notes.'},
      );
    });

    testWidgets('orchestration generates a description per profile', (
      tester,
    ) async {
      final server = FakeHermesServer()
        ..on('GET', '/api/plugins/kanban/orchestration', {
          'orchestrator_profile': '',
          'default_assignee': '',
          'auto_decompose': true,
          'auto_promote_children': true,
          'active_profile': 'default',
        })
        ..on('GET', '/api/plugins/kanban/profiles', {
          'profiles': [
            {'name': 'writer'},
          ],
        })
        ..on('POST', '/api/plugins/kanban/profiles/writer/describe-auto', {
          'ok': false,
          'reason': 'no model configured',
        });
      await open(
        tester,
        () =>
            () => showKanbanOrchestrationDialog(
              context,
              repository: KanbanRepository(server.client()),
            ),
      );

      await tester.ensureVisible(find.widgetWithText(TextButton, 'Generate'));
      await tester.tap(find.widgetWithText(TextButton, 'Generate'));
      await tester.pumpAndSettle();

      expect(
        jsonBody(
          server
              .requestsTo(
                'POST',
                '/api/plugins/kanban/profiles/writer/describe-auto',
              )
              .single,
        ),
        {'overwrite': true},
      );
      expect(
        find.text(
          'The server could not write a description: no model configured',
        ),
        findsOneWidget,
      );
    });

    testWidgets('board settings sends only what changed', (tester) async {
      final server = FakeHermesServer()
        ..on('GET', '/api/plugins/kanban/projects', {
          'projects': [
            {'id': 'p_1', 'slug': 'hermes', 'name': 'Hermes'},
          ],
        })
        ..on('PATCH', '/api/plugins/kanban/boards/ops', {'board': {}});
      await open(
        tester,
        () =>
            () => showKanbanBoardSettingsDialog(
              context,
              repository: KanbanRepository(server.client()),
              board: const KanbanBoardInfo(
                slug: 'ops',
                name: 'Ops',
                description: 'Deploys',
                defaultWorkdir: '/srv/app',
              ),
            ),
      );

      await tester.enterText(find.byType(TextField).at(1), 'Deploys nightly');
      await tester.tap(find.text('Project'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CheckedPopupMenuItem<String>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(
        jsonBody(
          server.requestsTo('PATCH', '/api/plugins/kanban/boards/ops').single,
        ),
        {'description': 'Deploys nightly', 'project_id': 'p_1'},
      );
    });
  });
}
