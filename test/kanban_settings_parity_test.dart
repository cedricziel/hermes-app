import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/kanban/kanban_models.dart';
import 'package:hermes_app/src/kanban/kanban_repository.dart';
import 'package:hermes_app/src/kanban/kanban_board_settings_dialog.dart';
import 'package:hermes_app/src/kanban/kanban_orchestration_dialog.dart';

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

    test('a reply without the profile list is not an empty roster', () async {
      final server = FakeHermesServer()
        ..on('GET', '/api/plugins/kanban/profiles', {'detail': 'boom'});
      final repository = KanbanRepository(server.client());

      expect(repository.loadProfileRoster(), throwsA(isA<KanbanException>()));
    });

    test('a refused description write is not reported as saved', () async {
      final server = FakeHermesServer()
        ..on('PATCH', '/api/plugins/kanban/profiles/writer', {
          'detail': 'not signed in',
        }, status: 401);
      final repository = KanbanRepository(server.client());

      expect(
        repository.saveProfileDescription('writer', 'Notes'),
        throwsA(isA<KanbanException>()),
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

      await tester.ensureVisible(find.textContaining('writer'));
      await tester.tap(find.textContaining('writer'));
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

    testWidgets(
      'the resolved warning goes away when another profile is picked',
      (tester) async {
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
              {'name': 'previous-lead'},
              {'name': 'default'},
            ],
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
        await tester.tap(find.text('Orchestrator profile'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(CheckedPopupMenuItem<String>, 'default'),
        );
        await tester.pumpAndSettle();

        expect(find.text('Resolves to default'), findsNothing);
      },
    );

    testWidgets('a failed roster leaves the pickers with the assignees', (
      tester,
    ) async {
      final server = FakeHermesServer()
        ..on('GET', '/api/plugins/kanban/orchestration', {
          'orchestrator_profile': 'coder',
          'default_assignee': '',
          'auto_decompose': true,
          'auto_promote_children': true,
          'active_profile': 'default',
        })
        ..on('GET', '/api/plugins/kanban/profiles', {'detail': 'boom'})
        ..on('GET', '/api/plugins/kanban/assignees', {
          'assignees': ['coder', 'writer'],
        });
      await open(
        tester,
        () =>
            () => showKanbanOrchestrationDialog(
              context,
              repository: KanbanRepository(server.client()),
            ),
      );

      expect(find.text('Profile descriptions'), findsNothing);
      await tester.tap(find.text('Default assignee'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'writer'),
        findsOneWidget,
      );
    });

    testWidgets('a profile being generated cannot be edited at the same time', (
      tester,
    ) async {
      final pending = Completer<FakeResponse>();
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
        ..onRequest(
          'POST',
          '/api/plugins/kanban/profiles/writer/describe-auto',
          (_) => pending.future,
        );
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
      await tester.pump();

      expect(find.widgetWithText(TextButton, 'Generate'), findsNothing);
      await tester.tap(find.text('writer'));
      await tester.pump();
      expect(find.text('Describe writer'), findsNothing);

      pending.complete((status: 200, body: {'ok': true}));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextButton, 'Generate'), findsOneWidget);
    });

    testWidgets(
      'a failed refresh after a save offers a reload that sends nothing',
      (tester) async {
        var rosterReads = 0;
        final server = FakeHermesServer()
          ..on('GET', '/api/plugins/kanban/orchestration', {
            'orchestrator_profile': '',
            'default_assignee': '',
            'auto_decompose': true,
            'auto_promote_children': true,
            'active_profile': 'default',
          })
          ..onRequest('GET', '/api/plugins/kanban/profiles', (_) {
            rosterReads++;
            return rosterReads == 1
                ? (
                    status: 200,
                    body: {
                      'profiles': [
                        {'name': 'writer'},
                      ],
                    },
                  )
                : (status: 500, body: {'detail': 'boom'});
          })
          ..on('PATCH', '/api/plugins/kanban/profiles/writer', {'ok': true});
        await open(
          tester,
          () =>
              () => showKanbanOrchestrationDialog(
                context,
                repository: KanbanRepository(server.client()),
              ),
        );

        await tester.ensureVisible(find.textContaining('writer'));
        await tester.tap(find.textContaining('writer'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextField).last,
          'Writes the notes.',
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Save').last);
        await tester.pumpAndSettle();

        expect(find.text('Reload descriptions'), findsOneWidget);
        expect(
          find.text('Saved, but the list could not be read again.'),
          findsOneWidget,
        );
        expect(
          server.requestsTo('PATCH', '/api/plugins/kanban/profiles/writer'),
          hasLength(1),
        );

        await tester.ensureVisible(find.text('Reload descriptions'));
        await tester.tap(find.text('Reload descriptions'));
        await tester.pumpAndSettle();
        expect(
          find.text('The descriptions could not be reloaded'),
          findsOneWidget,
        );
        expect(
          server.requestsTo('PATCH', '/api/plugins/kanban/profiles/writer'),
          hasLength(1),
        );
      },
    );

    testWidgets('board settings leaves untouched text alone', (tester) async {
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
                description: 'Deploys ',
                defaultWorkdir: '/srv/app ',
              ),
            ),
      );

      await tester.tap(find.text('Project'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Hermes'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(
        jsonBody(
          server.requestsTo('PATCH', '/api/plugins/kanban/boards/ops').single,
        ),
        {'project_id': 'p_1'},
      );
    });

    testWidgets('board settings sends one write while it is in flight', (
      tester,
    ) async {
      final pending = Completer<FakeResponse>();
      final server = FakeHermesServer()
        ..on('GET', '/api/plugins/kanban/projects', {'projects': <Object>[]})
        ..onRequest(
          'PATCH',
          '/api/plugins/kanban/boards/ops',
          (_) => pending.future,
        );
      await open(
        tester,
        () =>
            () => showKanbanBoardSettingsDialog(
              context,
              repository: KanbanRepository(server.client()),
              board: const KanbanBoardInfo(slug: 'ops', name: 'Ops'),
            ),
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
            .onPressed,
        isNull,
      );
      expect(
        server.requestsTo('PATCH', '/api/plugins/kanban/boards/ops'),
        hasLength(1),
      );

      pending.complete((status: 200, body: {'board': {}}));
      await tester.pumpAndSettle();
      expect(
        server.requestsTo('PATCH', '/api/plugins/kanban/boards/ops'),
        hasLength(1),
      );
    });

    testWidgets('a save that lands after the dialog closed still refreshes', (
      tester,
    ) async {
      final pending = Completer<FakeResponse>();
      var saved = 0;
      final server = FakeHermesServer()
        ..on('GET', '/api/plugins/kanban/projects', {'projects': <Object>[]})
        ..onRequest(
          'PATCH',
          '/api/plugins/kanban/boards/ops',
          (_) => pending.future,
        );
      await open(
        tester,
        () =>
            () => showKanbanBoardSettingsDialog(
              context,
              repository: KanbanRepository(server.client()),
              board: const KanbanBoardInfo(slug: 'ops', name: 'Ops'),
              onSaved: () => saved++,
            ),
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Board settings'), findsNothing);

      pending.complete((status: 200, body: {'board': {}}));
      await tester.pumpAndSettle();

      expect(saved, 1);
    });

    testWidgets('confirming an unchanged description sends nothing', (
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
            {
              'name': 'writer',
              'description': 'Writes the notes. ',
              'description_auto': true,
            },
          ],
        })
        ..on('PATCH', '/api/plugins/kanban/profiles/writer', {'ok': true});
      await open(
        tester,
        () =>
            () => showKanbanOrchestrationDialog(
              context,
              repository: KanbanRepository(server.client()),
            ),
      );

      Finder generatedTag() => find.byWidgetPredicate((widget) {
        final text = widget is Text
            ? (widget.textSpan?.toPlainText() ?? widget.data ?? '')
            : '';
        return text.contains('writer') && text.contains('Auto');
      });
      expect(generatedTag(), findsOneWidget);
      await tester.ensureVisible(generatedTag());
      await tester.tap(generatedTag());
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save').last);
      await tester.pumpAndSettle();

      expect(
        server.requestsTo('PATCH', '/api/plugins/kanban/profiles/writer'),
        isEmpty,
      );
      expect(generatedTag(), findsOneWidget);
    });

    testWidgets('an older roster read cannot overwrite a newer one', (
      tester,
    ) async {
      final writerPatch = Completer<FakeResponse>();
      final otherPatch = Completer<FakeResponse>();
      final oldRead = Completer<FakeResponse>();
      final newRead = Completer<FakeResponse>();
      var reads = 0;
      final server = FakeHermesServer()
        ..on('GET', '/api/plugins/kanban/orchestration', {
          'orchestrator_profile': '',
          'default_assignee': '',
          'auto_decompose': true,
          'auto_promote_children': true,
          'active_profile': 'default',
        })
        ..onRequest('GET', '/api/plugins/kanban/profiles', (_) {
          reads++;
          return switch (reads) {
            1 => (
              status: 200,
              body: {
                'profiles': [
                  {'name': 'writer', 'description': 'Old writer'},
                  {'name': 'other', 'description': 'Old other'},
                ],
              },
            ),
            2 => oldRead.future,
            _ => newRead.future,
          };
        })
        ..onRequest(
          'PATCH',
          '/api/plugins/kanban/profiles/writer',
          (_) => writerPatch.future,
        )
        ..onRequest(
          'PATCH',
          '/api/plugins/kanban/profiles/other',
          (_) => otherPatch.future,
        );
      await open(
        tester,
        () =>
            () => showKanbanOrchestrationDialog(
              context,
              repository: KanbanRepository(server.client()),
            ),
      );

      Future<void> edit(String name, String text) async {
        await tester.ensureVisible(find.text(name));
        await tester.tap(find.text(name));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.enterText(find.byType(TextField).last, text);
        await tester.tap(find.widgetWithText(FilledButton, 'Save').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 10));
      }

      await edit('writer', 'New writer');
      await edit('other', 'New other');
      expect(
        server.requestsTo('PATCH', '/api/plugins/kanban/profiles/writer'),
        hasLength(1),
      );
      expect(
        server.requestsTo('PATCH', '/api/plugins/kanban/profiles/other'),
        hasLength(1),
      );

      // Each accepted write starts its own roster read.
      writerPatch.complete((status: 200, body: {'ok': true}));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      otherPatch.complete((status: 200, body: {'ok': true}));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(reads, 3);

      // The newer read lands first, then the older one arrives late.
      newRead.complete((
        status: 200,
        body: {
          'profiles': [
            {'name': 'writer', 'description': 'New writer'},
            {'name': 'other', 'description': 'New other'},
          ],
        },
      ));
      await tester.pump();
      oldRead.complete((
        status: 200,
        body: {
          'profiles': [
            {'name': 'writer', 'description': 'Old writer'},
            {'name': 'other', 'description': 'Old other'},
          ],
        },
      ));
      await tester.pumpAndSettle();

      expect(find.text('New writer'), findsOneWidget);
      expect(find.text('New other'), findsOneWidget);
      expect(find.text('Old writer'), findsNothing);
      expect(find.text('Old other'), findsNothing);
    });

    testWidgets('deleting the trailing space still saves the description', (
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
            {
              'name': 'writer',
              'description': 'Writes the notes. ',
              'description_auto': true,
            },
          ],
        })
        ..on('PATCH', '/api/plugins/kanban/profiles/writer', {'ok': true});
      await open(
        tester,
        () =>
            () => showKanbanOrchestrationDialog(
              context,
              repository: KanbanRepository(server.client()),
            ),
      );

      await tester.ensureVisible(find.textContaining('writer'));
      await tester.tap(find.textContaining('writer'));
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
  });
}
