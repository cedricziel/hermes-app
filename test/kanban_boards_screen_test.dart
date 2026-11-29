import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/widgets/grouped_dialog.dart';
import 'package:hermes_app/src/widgets/row_actions.dart';
import 'package:hermes_app/src/kanban/kanban_board_controller.dart';
import 'package:hermes_app/src/kanban/kanban_boards_screen.dart';
import 'package:hermes_app/src/kanban/kanban_repository.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:stream_channel/stream_channel.dart';

import 'support/accessibility.dart';
import 'support/fake_hermes_server.dart';
import 'support/kanban_fixtures.dart';
import 'support/tooltip_finder.dart';

void main() {
  late FakeHermesServer server;
  late KanbanBoardController controller;
  var platform = TargetPlatform.android;

  setUp(() async {
    platform = TargetPlatform.android;
    server = FakeHermesServer()
      ..on(
        'GET',
        '/api/plugins/kanban/boards',
        kanbanBoardsBody([
          (slug: 'default', name: 'Default', total: 3, current: true),
          (slug: 'ops', name: 'Ops', total: 1, current: false),
        ]),
      )
      ..on('GET', '/api/plugins/kanban/board', kanbanBoardBody([]));
    controller = KanbanBoardController(
      repository: KanbanRepository(server.client()),
      connect: ({required since, board}) async =>
          StreamChannelController<String>().foreign,
    );
    await controller.start();
  });

  tearDown(() => controller.dispose());

  /// The boards list opened from another page, as in the app, so leaving it
  /// has somewhere to go.
  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHermesLightTheme(platform: platform),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => KanbanBoardsScreen(
                    controller: controller,
                    repository: KanbanRepository(server.client()),
                  ),
                ),
              ),
              child: const Text('open boards'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open boards'));
    await tester.pumpAndSettle();
  }

  /// Opening a board fetches it through Dio, whose zero-duration timer runs
  /// outside the fake clock. Let that request finish, so no timer outlives
  /// the test, and fail if it has not: the fetch for [slug] was made, and the
  /// controller is done loading with no error.
  Future<void> boardLoaded(WidgetTester tester, String slug) async {
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    expect(
      server
          .requestsTo('GET', '/api/plugins/kanban/board')
          .last
          .queryParameters['board'],
      slug,
    );
    expect(controller.loading, isFalse);
    expect(controller.error, isNull);
  }

  test('derives a slug the plugin accepts from a name', () {
    expect(KanbanBoardsScreen.slugFor('  Ops team! '), 'ops-team');
    expect(KanbanBoardsScreen.slugFor('Q3 / Launch'), 'q3-launch');
  });

  testWidgets('lists the boards with their task counts', (tester) async {
    await pump(tester);

    expect(find.text('Default'), findsOneWidget);
    expect(find.text('default · 3 tasks'), findsOneWidget);
    expect(find.text('ops · 1 task'), findsOneWidget);
  });

  testWidgets('creates a board from its name', (tester) async {
    server.on('POST', '/api/plugins/kanban/boards', {
      'board': {'slug': 'q3-launch'},
    });
    await pump(tester);

    await tester.tap(find.tooltip('New board'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Q3 Launch');
    await tester.pumpAndSettle();
    // The form says what the plugin will call the board.
    expect(find.text('slug: q3-launch'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();

    final body = jsonBody(
      server.requestsTo('POST', '/api/plugins/kanban/boards').single,
    ) as Map;
    expect(body['slug'], 'q3-launch');
    expect(body['name'], 'Q3 Launch');
  });

  testWidgets(
    'Enter creates a valid name and sends nothing for an invalid one',
    (tester) async {
      server.on('POST', '/api/plugins/kanban/boards', {
        'board': {'slug': 'q3-launch'},
      });
      await pump(tester);

      await tester.tap(find.tooltip('New board'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Q3 Launch');
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(
        jsonBody(
          server.requestsTo('POST', '/api/plugins/kanban/boards').single,
        ),
        containsPair('slug', 'q3-launch'),
      );

      await tester.tap(find.tooltip('New board'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '日本語');
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(
        server.requestsTo('POST', '/api/plugins/kanban/boards'),
        hasLength(1),
      );
      expect(find.byType(GroupedDialog), findsOneWidget);
    },
  );

  testWidgets(
    'refuses a name taken by a board that arrived while the form was open',
    (tester) async {
      await pump(tester);

      await tester.tap(find.tooltip('New board'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Launch');
      await tester.pumpAndSettle();

      // The manager's list read lands an existing "Launch" board while the form
      // is still open; the snapshot the form opened with would miss it.
      server.on(
        'GET',
        '/api/plugins/kanban/boards',
        kanbanBoardsBody([
          (slug: 'default', name: 'Default', total: 3, current: true),
          (slug: 'ops', name: 'Ops', total: 1, current: false),
          (slug: 'launch', name: 'Launch', total: 0, current: false),
        ]),
      );
      await tester.runAsync(controller.loadBoards);
      await tester.pumpAndSettle();

      // The open form revalidates itself instead of offering Create.
      expect(
        find.text('A board with this name already exists.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Create'))
            .onPressed,
        isNull,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Create'));
      await tester.pumpAndSettle();

      expect(find.byType(GroupedDialog), findsOneWidget);
      expect(server.requestsTo('POST', '/api/plugins/kanban/boards'), isEmpty);
    },
  );

  testWidgets('refuses a name whose short name a board already uses', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(find.tooltip('New board'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'DeFaUlt!');
    await tester.pumpAndSettle();

    expect(find.text('A board with this name already exists.'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Create'))
          .onPressed,
      isNull,
    );
    expect(server.requestsTo('POST', '/api/plugins/kanban/boards'), isEmpty);
  });

  testWidgets(
    'refuses a name whose short name is longer than the plugin allows',
    (tester) async {
      await pump(tester);

      await tester.tap(find.tooltip('New board'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'a' * 65);
      await tester.pumpAndSettle();

      expect(
        find.text(
          "Use a shorter name: the board's short name can be at most "
          '64 characters.',
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Create'))
            .onPressed,
        isNull,
      );
      expect(server.requestsTo('POST', '/api/plugins/kanban/boards'), isEmpty);
    },
  );

  testWidgets('the manager reads the list before it can name a board', (
    tester,
  ) async {
    var reads = 0;
    server.onRequest('GET', '/api/plugins/kanban/boards', (_) {
      reads++;
      if (reads <= 2) {
        return (status: 500, body: {'detail': 'the board list failed'});
      }
      return (
        status: 200,
        body: kanbanBoardsBody([
          (slug: 'default', name: 'Default', total: 3, current: true),
          (slug: 'ops', name: 'Ops', total: 1, current: false),
        ]),
      );
    });
    final local = KanbanBoardController(
      repository: KanbanRepository(server.client()),
      connect: ({required since, board}) async =>
          StreamChannelController<String>().foreign,
    );
    addTearDown(local.dispose);
    // The first list read fails; run it in real time so Dio's timers run.
    await tester.runAsync(local.start);
    expect(reads, 1);

    Future<void> settle() async {
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: buildHermesLightTheme(platform: platform),
        home: KanbanBoardsScreen(
          controller: local,
          repository: KanbanRepository(server.client()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The list never loaded and the first retry fails: no form.
    await tester.tap(find.tooltip('New board'));
    await settle();
    expect(find.text('Board name'), findsNothing);
    expect(
      find.text("Couldn't check the board names. Try again."),
      findsOneWidget,
    );
    expect(server.requestsTo('POST', '/api/plugins/kanban/boards'), isEmpty);

    // The second retry succeeds; the form now knows which names are taken.
    await tester.tap(find.tooltip('New board'));
    await settle();
    await tester.enterText(find.byType(TextField), 'Default!');
    await tester.pumpAndSettle();
    expect(find.text('A board with this name already exists.'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Create'))
          .onPressed,
      isNull,
    );
    expect(server.requestsTo('POST', '/api/plugins/kanban/boards'), isEmpty);
    expect(reads, 3);
  });

  testWidgets('the manager reserves a submitted name until the list shows it', (
    tester,
  ) async {
    final post = Completer<FakeResponse>();
    var created = false;
    var failLists = false;
    server
      ..onRequest(
        'GET',
        '/api/plugins/kanban/boards',
        (_) => failLists
            ? (status: 500, body: {'detail': 'the board list failed'})
            : (
                status: 200,
                body: kanbanBoardsBody([
                  (slug: 'default', name: 'Default', total: 3, current: true),
                  (slug: 'ops', name: 'Ops', total: 1, current: false),
                  if (created)
                    (slug: 'alpha', name: 'Alpha', total: 0, current: false),
                ]),
              ),
      )
      ..onRequest('POST', '/api/plugins/kanban/boards', (_) => post.future);
    await pump(tester);

    Future<void> settle() async {
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
    }

    Future<void> openForm(String name) async {
      await tester.tap(find.tooltip('New board'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), name);
      await tester.pumpAndSettle();
    }

    await openForm('Alpha');
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();
    expect(
      server.requestsTo('POST', '/api/plugins/kanban/boards'),
      hasLength(1),
    );

    await openForm('Alpha!');
    expect(find.text('A board with this name already exists.'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(
      server.requestsTo('POST', '/api/plugins/kanban/boards'),
      hasLength(1),
    );

    // The create succeeds but its list reload fails; the name stays reserved,
    // and the failed read also leaves the names unknown.
    created = true;
    failLists = true;
    post.complete((
      status: 200,
      body: {
        'board': {'slug': 'alpha'},
      },
    ));
    await settle();

    await tester.tap(find.tooltip('New board'));
    await settle();
    expect(find.text('Board name'), findsNothing);
    expect(
      find.text("Couldn't check the board names. Try again."),
      findsOneWidget,
    );
    expect(
      server.requestsTo('POST', '/api/plugins/kanban/boards'),
      hasLength(1),
    );

    // A later list that does not show the board yet still knows the name was
    // submitted, so a second create is refused.
    created = false;
    failLists = false;
    await openForm('Alpha!');
    expect(find.text('A board with this name already exists.'), findsOneWidget);
    expect(
      server.requestsTo('POST', '/api/plugins/kanban/boards'),
      hasLength(1),
    );
  });

  testWidgets('a create under the manager reloads after leaving it', (
    tester,
  ) async {
    final post = Completer<FakeResponse>();
    var created = false;
    server
      ..onRequest(
        'GET',
        '/api/plugins/kanban/boards',
        (_) => (
          status: 200,
          body: kanbanBoardsBody([
            (slug: 'default', name: 'Default', total: 3, current: true),
            if (created)
              (slug: 'alpha', name: 'Alpha', total: 0, current: false),
          ]),
        ),
      )
      ..onRequest('POST', '/api/plugins/kanban/boards', (_) {
        created = true;
        return post.future;
      });
    await pump(tester);

    await tester.tap(find.tooltip('New board'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Alpha');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();

    // Leave the manager while the POST is in flight.
    await tester.pageBack();
    await tester.pumpAndSettle();

    post.complete((
      status: 200,
      body: {
        'board': {'slug': 'alpha'},
      },
    ));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    // The controller, not the route, owns the reload.
    expect(controller.boards.map((b) => b.slug), contains('alpha'));
  });

  testWidgets('a list read that finishes over Import opens no form', (
    tester,
  ) async {
    final held = Completer<FakeResponse>();
    final restart = Completer<FakeResponse>();
    var reads = 0;
    server
      ..onRequest('GET', '/api/plugins/kanban/boards', (_) {
        reads++;
        return reads == 1
            ? (status: 500, body: {'detail': 'the board list failed'})
            : held.future;
      })
      ..onRequest(
        'GET',
        '/api/plugins/kanban/board',
        (_) => restart.future,
        query: {'board': 'default'},
      );
    final local = KanbanBoardController(
      repository: KanbanRepository(server.client()),
      connect: ({required since, board}) async =>
          StreamChannelController<String>().foreign,
    );
    addTearDown(local.dispose);
    await tester.runAsync(local.start);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHermesLightTheme(platform: platform),
        home: KanbanBoardsScreen(
          controller: local,
          repository: KanbanRepository(server.client()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // New board starts the availability read, then Import goes over the page.
    await tester.tap(find.tooltip('New board'));
    await tester.pump();
    await tester.tap(find.tooltip('Import a board'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Archive path'), findsOneWidget);

    final boardReadsBefore = server
        .requestsTo('GET', '/api/plugins/kanban/board')
        .length;
    held.complete((
      status: 200,
      body: kanbanBoardsBody([
        (slug: 'default', name: 'Default', total: 3, current: true),
        (slug: 'ops', name: 'Ops', total: 1, current: false),
      ]),
    ));
    // The list applied and its board restart read has begun.
    for (var i = 0; i < 200; i++) {
      if (server.requestsTo('GET', '/api/plugins/kanban/board').length >
          boardReadsBefore) {
        break;
      }
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(
      server.requestsTo('GET', '/api/plugins/kanban/board').length,
      greaterThan(boardReadsBefore),
    );

    // Finish the restart so the availability check really completes.
    restart.complete((status: 200, body: kanbanBoardBody([])));
    for (var i = 0; i < 200 && local.readingBoards; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(local.readingBoards, isFalse);
    await tester.pumpAndSettle();

    // The import dialog keeps its place; the new-board form does not appear.
    expect(find.widgetWithText(TextField, 'Archive path'), findsOneWidget);
    expect(find.text('Board name'), findsNothing);
  });

  testWidgets('a newer list read is awaited before names are accepted', (
    tester,
  ) async {
    final stale = Completer<FakeResponse>();
    final latest = Completer<FakeResponse>();
    var reads = 0;
    server.onRequest('GET', '/api/plugins/kanban/boards', (_) {
      reads++;
      if (reads == 1) {
        return (
          status: 200,
          body: kanbanBoardsBody([
            (slug: 'default', name: 'Default', total: 3, current: true),
            (slug: 'ops', name: 'Ops', total: 1, current: false),
          ]),
        );
      }
      if (reads == 2) return stale.future;
      return latest.future;
    });
    final local = KanbanBoardController(
      repository: KanbanRepository(server.client()),
      connect: ({required since, board}) async =>
          StreamChannelController<String>().foreign,
    );
    addTearDown(local.dispose);
    await tester.runAsync(local.start);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHermesLightTheme(platform: platform),
        home: KanbanBoardsScreen(
          controller: local,
          repository: KanbanRepository(server.client()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Read 2 is held; New board waits for it.
    unawaited(local.loadBoards());
    await tester.pump();
    await tester.tap(find.tooltip('New board'));
    await tester.pump();
    expect(find.text('Board name'), findsNothing);

    // Read 3 supersedes it and is held too.
    unawaited(local.loadBoards());
    for (var i = 0; i < 200 && reads < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(reads, 3);

    // The older read answers first, but the newer one is still in flight.
    stale.complete((
      status: 200,
      body: kanbanBoardsBody([
        (slug: 'default', name: 'Default', total: 3, current: true),
        (slug: 'ops', name: 'Ops', total: 1, current: false),
      ]),
    ));
    for (var i = 0; i < 200 && local.boardListReads < 2; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(local.boardListReads, greaterThanOrEqualTo(2));
    await tester.pumpAndSettle();
    expect(find.text('Board name'), findsNothing);

    // The newer read brings an existing alpha board; the form uses it.
    latest.complete((
      status: 200,
      body: kanbanBoardsBody([
        (slug: 'default', name: 'Default', total: 3, current: true),
        (slug: 'ops', name: 'Ops', total: 1, current: false),
        (slug: 'alpha', name: 'Alpha', total: 0, current: false),
      ]),
    ));
    for (
      var i = 0;
      i < 200 && find.text('Board name').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(find.widgetWithText(TextField, 'Board name'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Board name'),
      'Alpha!',
    );
    await tester.pumpAndSettle();
    expect(find.text('A board with this name already exists.'), findsOneWidget);
    expect(server.requestsTo('POST', '/api/plugins/kanban/boards'), isEmpty);
  });

  testWidgets('a successful refresh still checks the route before the form', (
    tester,
  ) async {
    final held = Completer<FakeResponse>();
    var reads = 0;
    server.onRequest('GET', '/api/plugins/kanban/boards', (_) {
      reads++;
      return reads == 1
          ? (
              status: 200,
              body: kanbanBoardsBody([
                (slug: 'default', name: 'Default', total: 3, current: true),
                (slug: 'ops', name: 'Ops', total: 1, current: false),
              ]),
            )
          : held.future;
    });
    final local = KanbanBoardController(
      repository: KanbanRepository(server.client()),
      connect: ({required since, board}) async =>
          StreamChannelController<String>().foreign,
    );
    addTearDown(local.dispose);
    await tester.runAsync(local.start);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHermesLightTheme(platform: platform),
        home: KanbanBoardsScreen(
          controller: local,
          repository: KanbanRepository(server.client()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(reads, 1);

    // The refresh is in flight; New board waits for it, then Import opens.
    unawaited(local.loadBoards());
    await tester.pump();
    await tester.tap(find.tooltip('New board'));
    await tester.pump();
    await tester.tap(find.tooltip('Import a board'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Archive path'), findsOneWidget);

    held.complete((
      status: 200,
      body: kanbanBoardsBody([
        (slug: 'default', name: 'Default', total: 3, current: true),
        (slug: 'ops', name: 'Ops', total: 1, current: false),
      ]),
    ));
    for (var i = 0; i < 200 && local.readingBoards; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(local.readingBoards, isFalse);
    await tester.pumpAndSettle();

    // The successful refresh does not put the form over the import dialog.
    expect(find.widgetWithText(TextField, 'Archive path'), findsOneWidget);
    expect(find.text('Board name'), findsNothing);
  });

  testWidgets('a successful refresh while paused opens nothing on resume', (
    tester,
  ) async {
    final held = Completer<FakeResponse>();
    var reads = 0;
    server.onRequest('GET', '/api/plugins/kanban/boards', (_) {
      reads++;
      return reads == 1
          ? (
              status: 200,
              body: kanbanBoardsBody([
                (slug: 'default', name: 'Default', total: 3, current: true),
                (slug: 'ops', name: 'Ops', total: 1, current: false),
              ]),
            )
          : held.future;
    });
    final local = KanbanBoardController(
      repository: KanbanRepository(server.client()),
      connect: ({required since, board}) async =>
          StreamChannelController<String>().foreign,
    );
    addTearDown(local.dispose);
    await tester.runAsync(local.start);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHermesLightTheme(platform: platform),
        home: KanbanBoardsScreen(
          controller: local,
          repository: KanbanRepository(server.client()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    unawaited(local.loadBoards());
    await tester.pump();
    await tester.tap(find.tooltip('New board'));
    await tester.pump();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    held.complete((
      status: 200,
      body: kanbanBoardsBody([
        (slug: 'default', name: 'Default', total: 3, current: true),
        (slug: 'ops', name: 'Ops', total: 1, current: false),
      ]),
    ));
    for (var i = 0; i < 200 && local.readingBoards; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(local.readingBoards, isFalse);
    await tester.pumpAndSettle();
    expect(find.text('Board name'), findsNothing);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Board name'), findsNothing);
  });

  testWidgets('a refresh that fails while the form is open refuses to post', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.tooltip('New board'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Alpha');
    await tester.pumpAndSettle();

    // The list stops being known while the form is open.
    server.on('GET', '/api/plugins/kanban/boards', {
      'detail': 'down',
    }, status: 500);
    await tester.runAsync(controller.loadBoards);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();

    expect(server.requestsTo('POST', '/api/plugins/kanban/boards'), isEmpty);
    expect(
      find.text("Couldn't check the board names. Try again."),
      findsOneWidget,
    );
  });

  testWidgets('a newer read supersedes the availability retry', (tester) async {
    final retry = Completer<FakeResponse>();
    final latest = Completer<FakeResponse>();
    var reads = 0;
    server.onRequest('GET', '/api/plugins/kanban/boards', (_) {
      reads++;
      if (reads == 1) {
        return (status: 500, body: {'detail': 'the board list failed'});
      }
      if (reads == 2) return retry.future;
      return latest.future;
    });
    final local = KanbanBoardController(
      repository: KanbanRepository(server.client()),
      connect: ({required since, board}) async =>
          StreamChannelController<String>().foreign,
    );
    addTearDown(local.dispose);
    await tester.runAsync(local.start);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHermesLightTheme(platform: platform),
        home: KanbanBoardsScreen(
          controller: local,
          repository: KanbanRepository(server.client()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The availability retry is read 2; read 3 supersedes it and is held.
    await tester.tap(find.tooltip('New board'));
    await tester.pump();
    unawaited(local.loadBoards());
    for (var i = 0; i < 200 && reads < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(reads, 3);
    retry.complete((status: 500, body: {'detail': 'the retry failed'}));

    // The retry failed, but the newer read is still in flight: the form stays
    // closed and no error is shown for the superseded attempt.
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(find.text('Board name'), findsNothing);
    expect(
      find.text("Couldn't check the board names. Try again."),
      findsNothing,
    );

    // The newer read answers successfully; the form opens against it.
    latest.complete((
      status: 200,
      body: kanbanBoardsBody([
        (slug: 'default', name: 'Default', total: 3, current: true),
        (slug: 'ops', name: 'Ops', total: 1, current: false),
      ]),
    ));
    for (
      var i = 0;
      i < 200 && find.text('Board name').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(find.widgetWithText(TextField, 'Board name'), findsOneWidget);
    expect(local.boardsKnown, isTrue);
  });

  testWidgets('will not send a name that leaves no slug', (tester) async {
    await pump(tester);

    await tester.tap(find.tooltip('New board'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '日本語');
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Create'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();

    expect(server.requestsTo('POST', '/api/plugins/kanban/boards'), isEmpty);
    expect(
      find.text('Use letters or numbers in the board name.'),
      findsOneWidget,
    );
  });

  testWidgets('says why the plugin refused a board', (tester) async {
    server.on('POST', '/api/plugins/kanban/boards', {
      'detail': 'invalid board slug',
    }, status: 400);
    await pump(tester);

    await tester.tap(find.tooltip('New board'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'New Team');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();

    expect(find.text('invalid board slug'), findsOneWidget);
  });

  testWidgets('archives a board after confirming', (tester) async {
    server.on('DELETE', '/api/plugins/kanban/boards/ops', {'result': {}});
    await pump(tester);

    await tester.tap(find.byType(PopupMenuButton<RowAction>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Archive'));
    await tester.pumpAndSettle();

    final delete = server
        .requestsTo('DELETE', '/api/plugins/kanban/boards/ops')
        .single;
    expect(delete.queryParameters['delete'], false);
  });

  testWidgets('picking a board opens it', (tester) async {
    await pump(tester);

    await tester.tap(find.text('Ops'));
    await tester.pumpAndSettle();
    await boardLoaded(tester, 'ops');

    expect(controller.boardSlug, 'ops');
  });

  testWidgets('exports a board and says where the archive is', (tester) async {
    server.on('POST', '/api/plugins/kanban/boards/ops/export', {
      'board': 'ops',
      'archive': '/srv/hermes/exports/ops.tar.gz',
      // Over a thousand kilobytes: the size has no thousands separator.
      'size': 1299968,
    });
    await pump(tester);

    await tester.tap(find.byType(PopupMenuButton<RowAction>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export…'));
    await tester.pumpAndSettle();
    expect(find.byType(GroupedDialog), findsOneWidget);
    await tester.tap(find.text('Include worker logs'));
    await tester.tap(find.widgetWithText(FilledButton, 'Export'));
    await tester.pumpAndSettle();

    expect(find.text('/srv/hermes/exports/ops.tar.gz'), findsOneWidget);
    expect(find.text('1269.5 KB'), findsOneWidget);
    expect(
      jsonBody(
        server
            .requestsTo('POST', '/api/plugins/kanban/boards/ops/export')
            .single,
      ),
      {'output': '', 'attachments': true, 'logs': true},
    );
  });

  testWidgets('the export alert keeps the path start-aligned on iOS', (
    tester,
  ) async {
    platform = TargetPlatform.iOS;
    server.on('POST', '/api/plugins/kanban/boards/ops/export', {
      'board': 'ops',
      'archive': '/srv/hermes/exports/ops.tar.gz',
      'size': 3072,
    });
    await pump(tester);

    await tester.longPress(find.text('Ops'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export…'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Export'));
    await tester.pumpAndSettle();

    for (final text in ['/srv/hermes/exports/ops.tar.gz', '3.0 KB']) {
      final align = DefaultTextStyle.of(tester.element(find.text(text)))
          .textAlign;
      expect(align, TextAlign.start, reason: text);
    }
  });

  testWidgets('imports an archive and opens the new board', (tester) async {
    server.on('POST', '/api/plugins/kanban/boards/import', {
      'board': 'restored',
      'renamed': false,
    });
    await pump(tester);

    await tester.tap(find.tooltip('Import a board'));
    await tester.pumpAndSettle();
    expect(find.byType(GroupedDialog), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Import'))
          .onPressed,
      isNull,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Archive path'),
      '/srv/hermes/exports/ops.tar.gz',
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Import'));
    await tester.pumpAndSettle();
    await boardLoaded(tester, 'restored');

    expect(
      jsonBody(
        server.requestsTo('POST', '/api/plugins/kanban/boards/import').single,
      ),
      {'archive': '/srv/hermes/exports/ops.tar.gz', 'switch': false},
    );
    expect(controller.boardSlug, 'restored');
    // The board opens, so the list gives way to it.
    expect(find.text('Boards'), findsNothing);
  });

  testWidgets('says when the imported board was renamed', (tester) async {
    server.on('POST', '/api/plugins/kanban/boards/import', {
      'board': 'ops-2',
      'renamed': true,
    });
    await pump(tester);

    await tester.tap(find.tooltip('Import a board'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Archive path'),
      '/a.tar.gz',
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Import'));
    await tester.pumpAndSettle();
    await boardLoaded(tester, 'ops-2');

    expect(find.textContaining('the board is ops-2'), findsOneWidget);
  });

  testWidgets('says why an import was refused', (tester) async {
    server.on('POST', '/api/plugins/kanban/boards/import', {
      'detail': 'archive not found: /a.tar.gz',
    }, status: 404);
    await pump(tester);

    await tester.tap(find.tooltip('Import a board'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Archive path'),
      '/a.tar.gz',
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Import'));
    await tester.pumpAndSettle();

    expect(find.text('archive not found: /a.tar.gz'), findsOneWidget);
  });

  testWidgets('screen readers get Import a board by name', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester);

    expect(
      tester.getSemantics(find.byIcon(Icons.file_open_outlined)),
      namedButton('Import a board'),
    );
    handle.dispose();
  });
}
