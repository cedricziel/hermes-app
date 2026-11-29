import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hermes_app/src/kanban/kanban_create_screen.dart';
import 'package:hermes_app/src/kanban/kanban_models.dart';
import 'package:hermes_app/src/kanban/kanban_repository.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';

import 'support/fake_hermes_server.dart';

void main() {
  late FakeHermesServer server;

  /// The form is a lazily built list, so a row has to be scrolled to before it
  /// exists.
  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  setUp(() {
    server = FakeHermesServer()
      ..on('GET', '/api/plugins/kanban/assignees', {
        'assignees': ['coder'],
      })
      ..on('POST', '/api/plugins/kanban/tasks', {
        'task': {'id': 't9'},
      });
  });

  Future<void> pump(
    WidgetTester tester, {
    String? initialStatus,
    List<KanbanParentOption> parentOptions = const [],
    String defaultWorkspaceKind = 'scratch',
    String? defaultWorkdir,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHermesLightTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<bool>(
                  builder: (_) => KanbanCreateScreen(
                    repository: KanbanRepository(server.client()),
                    tenant: 'acme',
                    initialStatus: initialStatus,
                    parentOptions: parentOptions,
                    defaultWorkspaceKind: defaultWorkspaceKind,
                    defaultWorkdir: defaultWorkdir,
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('creates a triage task from the title and priority', (
    tester,
  ) async {
    await pump(tester);

    await tester.enterText(
      find.widgetWithText(TextField, 'Title'),
      'Add dark mode',
    );
    await tester.tap(find.text('P2'));
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    final body = jsonBody(
      server.requestsTo('POST', '/api/plugins/kanban/tasks').single,
    ) as Map;
    expect(body['title'], 'Add dark mode');
    expect(body['priority'], 2);
    expect(body['triage'], true);
    expect(body['tenant'], 'acme');
    expect(body['workspace_kind'], 'scratch');
    expect(body['goal_mode'], false);
    expect(find.text('New task'), findsNothing);
  });

  testWidgets('will not create a task without a title', (tester) async {
    await pump(tester);

    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(server.requestsTo('POST', '/api/plugins/kanban/tasks'), isEmpty);
    expect(find.text('New task'), findsOneWidget);
  });

  testWidgets('stays open and says why when the plugin refuses', (
    tester,
  ) async {
    server.on('POST', '/api/plugins/kanban/tasks', {
      'detail': 'title too long',
    }, status: 400);
    await pump(tester);

    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'x');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(find.text('title too long'), findsOneWidget);
    expect(find.text('New task'), findsOneWidget);
  });

  testWidgets('sizes up a draft before it is created', (tester) async {
    server.on('POST', '/api/plugins/kanban/estimate', {
      'ok': true,
      'est_tokens': 4000,
      'complexity': 'S',
    });
    await pump(tester);

    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Fix typo');
    await tester.pump();
    await tester.tap(find.text('Estimate the work'));
    await tester.pumpAndSettle();

    expect(find.text('about 4k tokens · small'), findsOneWidget);
    expect(
      jsonBody(
        server.requestsTo('POST', '/api/plugins/kanban/estimate').single,
      ),
      containsPair('title', 'Fix typo'),
    );
  });

  testWidgets('says in full why there is no estimate', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 640)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const reason =
        'No helper model is configured for estimates on this server; '
        'set one under Helper models and try again';
    server.on('POST', '/api/plugins/kanban/estimate', {
      'ok': false,
      'reason': reason,
    });
    await pump(tester);

    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Fix typo');
    await tester.pump();
    await tester.tap(find.text('Estimate the work'));
    await tester.pumpAndSettle();

    expect(
      tester.renderObject<RenderParagraph>(find.text(reason)).didExceedMaxLines,
      isFalse,
    );
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('on $platform the estimate reads as a disabled button '
        'until there is a title', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHermesLightTheme(platform: platform),
          home: KanbanCreateScreen(
            repository: KanbanRepository(server.client()),
            tenant: 'acme',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(find.text('Estimate the work')),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
      );
      // The title is the first field on every platform.
      await tester.enterText(find.byType(EditableText).first, 'Fix typo');
      await tester.pump();
      expect(
        tester.getSemantics(find.text('Estimate the work')),
        isSemantics(isButton: true, isEnabled: true, hasTapAction: true),
      );
      semantics.dispose();
    });
  }

  testWidgets('will not estimate a draft without a title', (tester) async {
    await pump(tester);

    await tester.tap(find.text('Estimate the work'), warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(server.requestsTo('POST', '/api/plugins/kanban/estimate'), isEmpty);
  });

  group('workspace, skills, parent and goal mode', () {
    Future<void> create(WidgetTester tester) async {
      final title = find.widgetWithText(TextField, 'Title');
      if (title.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          title,
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
      }
      await tester.enterText(title, 'Task');
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
    }

    Map sentBody() =>
        jsonBody(server.requestsTo('POST', '/api/plugins/kanban/tasks').single)
            as Map;

    testWidgets('sends the board workspace, a path, skills, a parent and '
        'goal mode', (tester) async {
      server.on('POST', '/api/plugins/kanban/tasks', {
        'task': {'id': 't9', 'status': 'triage'},
      });
      await pump(
        tester,
        parentOptions: const [
          KanbanParentOption(id: 't0', title: 'Write the spec'),
        ],
        defaultWorkspaceKind: 'worktree',
        defaultWorkdir: '/srv/app',
      );

      await scrollTo(tester, find.text('Workspace'));
      expect(find.text('Git worktree'), findsOneWidget);
      await scrollTo(tester, find.text('The board’s folder is /srv/app.'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Workspace path'),
        '/srv/other',
      );
      await scrollTo(tester, find.text('Skills'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Skills'),
        'docs, release, ',
      );
      await scrollTo(tester, find.text('Parent task'));
      await tester.tap(find.text('Parent task'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Write the spec'),
      );
      await tester.pumpAndSettle();
      final goal = find.byKey(const Key('kanban-create-goal-mode'));
      await scrollTo(tester, goal);
      await tester.tap(
        find.descendant(of: goal, matching: find.byType(Switch)),
      );
      await tester.pumpAndSettle();
      await create(tester);

      final body = sentBody();
      expect(body, containsPair('workspace_kind', 'worktree'));
      expect(body, containsPair('workspace_path', '/srv/other'));
      expect(body, containsPair('skills', ['docs', 'release']));
      expect(body, containsPair('parents', ['t0']));
      expect(body, containsPair('goal_mode', true));
    });

    testWidgets('warns that a temporary workspace is deleted', (tester) async {
      await pump(tester);

      await scrollTo(
        tester,
        find.text(
          'This workspace and any files left in it are deleted when the '
          'task completes.',
        ),
      );
      expect(
        find.text(
          'This workspace and any files left in it are deleted when the '
          'task completes.',
        ),
        findsOneWidget,
      );
      expect(find.text('Workspace path'), findsNothing);
    });

    testWidgets('a lane form hides the start choice and moves the card', (
      tester,
    ) async {
      server
        ..on('POST', '/api/plugins/kanban/tasks', {
          'task': {'id': 't9', 'status': 'ready'},
        })
        ..on('PATCH', '/api/plugins/kanban/tasks/t9', {'ok': true});
      await pump(tester, initialStatus: 'todo');

      expect(find.text('New task in Todo'), findsOneWidget);
      expect(find.text('Start as'), findsNothing);
      await create(tester);

      expect(sentBody(), containsPair('triage', false));
      final patch = jsonBody(
        server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t9').single,
      ) as Map;
      expect(patch, containsPair('status', 'todo'));
      expect(find.text('New task in Todo'), findsNothing);
    });

    testWidgets('a task the plugin already put in the lane is not moved', (
      tester,
    ) async {
      server.on('POST', '/api/plugins/kanban/tasks', {
        'task': {'id': 't9', 'status': 'todo'},
      });
      await pump(tester, initialStatus: 'todo');
      await create(tester);

      expect(
        server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t9'),
        isEmpty,
      );
    });

    testWidgets('a Todo start moves a card the plugin created Ready', (
      tester,
    ) async {
      server
        ..on('POST', '/api/plugins/kanban/tasks', {
          'task': {'id': 't9', 'status': 'ready'},
        })
        ..on('PATCH', '/api/plugins/kanban/tasks/t9', {'ok': true});
      await pump(tester);

      await scrollTo(tester, find.text('Todo'));
      await tester.tap(find.text('Todo'));
      await tester.pumpAndSettle();
      await create(tester);

      expect(sentBody(), containsPair('triage', false));
      expect(
        jsonBody(
          server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t9').single,
        ),
        containsPair('status', 'todo'),
      );
    });

    testWidgets('a retry after an unconfirmed move sends no second create', (
      tester,
    ) async {
      server
        ..on('POST', '/api/plugins/kanban/tasks', {
          'task': {'id': 't9', 'status': 'ready'},
        })
        // A failure that is not the plugin's refusal: the card exists, the
        // move is unconfirmed, so the form stays open for a retry.
        ..on('PATCH', '/api/plugins/kanban/tasks/t9', {
          'error': 'gateway timeout',
        }, status: 500);
      await pump(tester, initialStatus: 'todo');
      await create(tester);
      expect(find.text('New task in Todo'), findsOneWidget);

      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();

      expect(
        server.requestsTo('POST', '/api/plugins/kanban/tasks'),
        hasLength(1),
      );
      expect(
        server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t9'),
        hasLength(2),
      );
    });

    testWidgets('says why a card stayed when the move is refused', (
      tester,
    ) async {
      server
        ..on('POST', '/api/plugins/kanban/tasks', {
          'task': {'id': 't9', 'status': 'todo'},
        })
        ..on('PATCH', '/api/plugins/kanban/tasks/t9', {
          'detail': 'unsatisfied parent dependencies',
        }, status: 409);
      await pump(tester, initialStatus: 'ready');
      await create(tester);

      expect(find.text('New task in Ready'), findsNothing);
      expect(find.text('unsatisfied parent dependencies'), findsOneWidget);
    });
  });

  group('model', () {
    Map<dynamic, dynamic> sentBody() =>
        jsonBody(server.requestsTo('POST', '/api/plugins/kanban/tasks').single)
            as Map;

    setUp(() {
      server.on('GET', '/api/plugins/kanban/model-options', {
        'providers': [
          {
            'slug': 'anthropic',
            'label': 'Anthropic',
            'models': ['claude-opus-4', 'claude-haiku-4-5'],
          },
        ],
      });
    });

    Future<void> openPicker(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Profile default'));
      await tester.tap(find.text('Profile default'));
      await tester.pumpAndSettle();
    }

    Future<void> create(WidgetTester tester) async {
      await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Task');
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
    }

    testWidgets('sends the picked model, provider and effort', (tester) async {
      await pump(tester);

      await openPicker(tester);
      await tester.tap(find.byKey(const Key('model-anthropic-claude-opus-4')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('effort-high')));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await create(tester);

      expect(sentBody(), containsPair('model_override', 'claude-opus-4'));
      expect(sentBody(), containsPair('provider_override', 'anthropic'));
      expect(sentBody(), containsPair('reasoning_effort', 'high'));
    });

    testWidgets('sends no model after going back to the default', (
      tester,
    ) async {
      await pump(tester);

      await openPicker(tester);
      await tester.tap(find.byKey(const Key('model-anthropic-claude-opus-4')));
      await tester.pumpAndSettle();
      // The default entry closes the picker by itself.
      await tester.tap(find.byKey(const Key('model-default')));
      await tester.pumpAndSettle();
      await create(tester);

      for (final key in [
        'model_override',
        'provider_override',
        'reasoning_effort',
      ]) {
        expect(sentBody().containsKey(key), isFalse, reason: key);
      }
    });

    testWidgets('takes a typed model name when none are listed', (
      tester,
    ) async {
      server.on('GET', '/api/plugins/kanban/model-options', {'providers': []});
      await pump(tester);

      expect(find.text('Profile default'), findsNothing);
      await tester.enterText(find.widgetWithText(TextField, 'Model'), 'gpt-5');
      await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Task');
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();

      expect(sentBody(), containsPair('model_override', 'gpt-5'));
      expect(sentBody().containsKey('provider_override'), isFalse);
    });
  });
}
