import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/auth/auth_controller.dart';
import 'package:hermes_app/src/kanban/kanban_boards_screen.dart';
import 'package:hermes_app/src/kanban/kanban_repository.dart';
import 'package:hermes_app/src/kanban/kanban_screen.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:stream_channel/stream_channel.dart';

import 'support/fake_hermes_server.dart';
import 'support/kanban_fixtures.dart';
import 'support/test_localizations.dart';
import 'support/tooltip_finder.dart';

const _board = '/api/plugins/kanban/board';

void main() {
  late FakeHermesServer server;
  late List<StreamChannelController<String>> sockets;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    sockets = [];
    server = FakeHermesServer()
      ..on(
        'GET',
        '/api/plugins/kanban/boards',
        kanbanBoardsBody([
          (slug: 'default', name: 'Default', total: 2, current: true),
          (slug: 'ops', name: 'Ops', total: 1, current: false),
        ]),
      )
      ..on(
        'GET',
        _board,
        kanbanBoardBody(
          [
            kanbanTaskRow(id: 't1', title: 'Fix login', assignee: 'coder'),
            kanbanTaskRow(id: 't2', title: 'Write docs', assignee: 'writer'),
          ],
          tenants: ['acme', 'globex'],
        ),
      );
  });

  Future<void> pumpBoard(
    WidgetTester tester, {
    TargetPlatform? platform,
    Locale? locale,
  }) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthController>(
        create: (_) => AuthController(),
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: kTestLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildHermesLightTheme(platform: platform),
          home: KanbanScreen(
            repository: KanbanRepository(server.client()),
            connect: ({required since, board}) async {
              final socket = StreamChannelController<String>();
              sockets.add(socket);
              return socket.foreign;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// A filter restarts the board, and closing its event stream completes
  /// outside the test's fake clock, so give it a real turn first.
  Future<void> settle(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }

  Future<void> pick(WidgetTester tester, String menu, String option) async {
    await tester.tap(find.widgetWithText(Chip, menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text(option).last);
    await settle(tester);
  }

  Map<String, dynamic> lastBoardQuery() =>
      server.requestsTo('GET', _board).last.queryParameters;

  testWidgets('picking a tenant refetches the board for that tenant', (
    tester,
  ) async {
    await pumpBoard(tester);

    await pick(tester, 'All tenants', 'acme');

    expect(lastBoardQuery()['tenant'], 'acme');
    expect(find.widgetWithText(Chip, 'acme'), findsOneWidget);
  });

  testWidgets('All tenants drops the tenant filter', (tester) async {
    await pumpBoard(tester);
    await pick(tester, 'All tenants', 'acme');

    await pick(tester, 'acme', 'All tenants');

    expect(lastBoardQuery().containsKey('tenant'), isFalse);
    expect(find.widgetWithText(Chip, 'All tenants'), findsOneWidget);
  });

  testWidgets('a board without tenants has no tenant menu', (tester) async {
    server.on(
      'GET',
      _board,
      kanbanBoardBody([kanbanTaskRow(id: 't1', assignee: 'coder')]),
    );

    await pumpBoard(tester);

    expect(find.text('All tenants'), findsNothing);
    expect(find.text('All assignees'), findsOneWidget);
  });

  testWidgets('picking an assignee shows only their cards', (tester) async {
    await pumpBoard(tester);
    final fetches = server.requestsTo('GET', _board).length;

    await pick(tester, 'All assignees', 'writer');

    expect(find.text('Write docs'), findsOneWidget);
    expect(find.text('Fix login'), findsNothing);
    expect(server.requestsTo('GET', _board), hasLength(fetches));
  });

  testWidgets('All assignees shows every card again', (tester) async {
    await pumpBoard(tester);
    await pick(tester, 'All assignees', 'writer');

    await pick(tester, 'writer', 'All assignees');

    expect(find.text('Write docs'), findsOneWidget);
    expect(find.text('Fix login'), findsOneWidget);
    expect(find.widgetWithText(Chip, 'All assignees'), findsOneWidget);
  });

  testWidgets('the Archived chip refetches with archived tasks', (
    tester,
  ) async {
    await pumpBoard(tester);
    expect(lastBoardQuery()['include_archived'], isNot(true));

    await tester.tap(find.widgetWithText(FilterChip, 'Archived'));
    await settle(tester);

    expect(lastBoardQuery()['include_archived'], true);
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'Archived'))
          .selected,
      isTrue,
    );
  });

  testWidgets('the board menu marks the open board and switches to another', (
    tester,
  ) async {
    await pumpBoard(tester);

    await tester.tap(find.tooltip('Switch board'));
    await tester.pumpAndSettle();
    final current = tester.widget<CheckedPopupMenuItem<String>>(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Default (2)'),
    );
    expect(current.checked, isTrue);

    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Ops (1)'),
    );
    await settle(tester);

    expect(lastBoardQuery()['board'], 'ops');
  });

  testWidgets('Manage boards opens the boards screen', (tester) async {
    await pumpBoard(tester);

    await tester.tap(find.tooltip('Switch board'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manage boards…'));
    await tester.pumpAndSettle();

    expect(find.byType(KanbanBoardsScreen), findsOneWidget);
  });

  testWidgets('the board menu names a new board, creates it and opens it', (
    tester,
  ) async {
    var created = false;
    server
      ..onRequest(
        'GET',
        '/api/plugins/kanban/boards',
        (_) => (
          status: 200,
          body: kanbanBoardsBody([
            (slug: 'default', name: 'Default', total: 2, current: true),
            (slug: 'ops', name: 'Ops', total: 1, current: false),
            if (created)
              (slug: 'q3-launch', name: 'Q3 Launch', total: 0, current: false),
          ]),
        ),
      )
      ..onRequest('POST', '/api/plugins/kanban/boards', (_) {
        created = true;
        return (
          status: 200,
          body: {
            'board': {'slug': 'q3-launch'},
          },
        );
      });
    await pumpBoard(tester);

    await tester.tap(find.tooltip('Switch board'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New board…'));
    await tester.pumpAndSettle();

    // The grouped form, with the slug the plugin will use.
    expect(find.text('New board'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Board name'),
      'Q3 Launch',
    );
    await tester.pumpAndSettle();
    expect(find.text('slug: q3-launch'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await settle(tester);

    expect(
      jsonBody(server.requestsTo('POST', '/api/plugins/kanban/boards').single),
      containsPair('slug', 'q3-launch'),
    );
    expect(lastBoardQuery()['board'], 'q3-launch');
  });

  testWidgets('does not open the form when the board list cannot be read', (
    tester,
  ) async {
    server.onRequest(
      'GET',
      '/api/plugins/kanban/boards',
      (_) => (status: 500, body: {'detail': 'the board list failed'}),
    );
    await pumpBoard(tester);

    await tester.tap(find.tooltip('Switch board'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New board…'));
    await settle(tester);

    // Without the list the free slugs are unknown, so nothing is created.
    expect(find.text('Board name'), findsNothing);
    expect(
      find.text("Couldn't check the board names. Try again."),
      findsOneWidget,
    );
    expect(server.requestsTo('POST', '/api/plugins/kanban/boards'), isEmpty);
  });

  testWidgets('does not open the form when the list answer has no boards', (
    tester,
  ) async {
    server.on('GET', '/api/plugins/kanban/boards', {});
    await pumpBoard(tester);

    await tester.tap(find.tooltip('Switch board'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New board…'));
    await settle(tester);

    // An answer without `boards` is not an empty list, so nothing is created.
    expect(find.text('Board name'), findsNothing);
    expect(
      find.text("Couldn't check the board names. Try again."),
      findsOneWidget,
    );
    expect(server.requestsTo('POST', '/api/plugins/kanban/boards'), isEmpty);
  });

  testWidgets('reserves a submitted slug until the list shows it', (
    tester,
  ) async {
    final post = Completer<FakeResponse>();
    var posts = 0;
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
                  (slug: 'default', name: 'Default', total: 2, current: true),
                  (slug: 'ops', name: 'Ops', total: 1, current: false),
                ]),
              ),
      )
      ..onRequest('POST', '/api/plugins/kanban/boards', (_) {
        posts++;
        return post.future;
      });
    await pumpBoard(tester);

    Future<void> openForm(String name) async {
      await tester.tap(find.tooltip('Switch board'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New board…'));
      await settle(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Board name'),
        name,
      );
      await tester.pumpAndSettle();
    }

    await openForm('Alpha');
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();
    expect(posts, 1);

    // While the create is pending, the same slug is already taken.
    await openForm('Alpha!');
    expect(find.text('A board with this name already exists.'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Create'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(posts, 1);

    // The create succeeds but its list reload fails; the slug stays reserved,
    // and the failed read leaves the names unknown.
    failLists = true;
    post.complete((
      status: 200,
      body: {
        'board': {'slug': 'alpha'},
      },
    ));
    await settle(tester);

    await tester.tap(find.tooltip('Switch board'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New board…'));
    await settle(tester);
    expect(find.text('Board name'), findsNothing);
    expect(
      find.text("Couldn't check the board names. Try again."),
      findsOneWidget,
    );
    expect(posts, 1);

    // A later list that still does not show the board cannot free the name:
    // the reservation is what the form checks.
    failLists = false;
    await openForm('Alpha!');
    expect(find.text('A board with this name already exists.'), findsOneWidget);
    expect(posts, 1);
  });

  testWidgets('a list read that lands after leaving Kanban opens nothing', (
    tester,
  ) async {
    final held = Completer<FakeResponse>();
    var reads = 0;
    server.onRequest('GET', '/api/plugins/kanban/boards', (_) {
      reads++;
      return reads == 1
          ? (status: 500, body: {'detail': 'the board list failed'})
          : held.future;
    });
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthController>(
        create: (_) => AuthController(),
        child: MaterialApp(
          theme: buildHermesLightTheme(),
          home: _KanbanTabs(
            kanban: KanbanScreen(
              repository: KanbanRepository(server.client()),
              connect: ({required since, board}) async =>
                  StreamChannelController<String>().foreign,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(reads, 1);

    await tester.tap(find.tooltip('Switch board'));
    await tester.pumpAndSettle();
    // New board starts the read that the form waits for.
    await tester.tap(find.text('New board…'));
    await tester.pump();

    await tester.tap(find.byKey(const Key('leave-kanban')));
    await tester.pumpAndSettle();
    expect(find.text('Chat page'), findsOneWidget);

    held.complete((
      status: 200,
      body: kanbanBoardsBody([
        (slug: 'default', name: 'Default', total: 0, current: true),
      ]),
    ));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    // Neither the form nor its retry message appears over the chat page.
    expect(find.text('Board name'), findsNothing);
    expect(
      find.text("Couldn't check the board names. Try again."),
      findsNothing,
    );
  });

  testWidgets('the latest of two creates opens its board', (tester) async {
    final created = <String>{};
    final posts = <String, Completer<FakeResponse>>{};
    server
      ..onRequest(
        'GET',
        '/api/plugins/kanban/boards',
        (_) => (
          status: 200,
          body: kanbanBoardsBody([
            (slug: 'default', name: 'Default', total: 2, current: true),
            for (final slug in created)
              (slug: slug, name: slug, total: 0, current: false),
          ]),
        ),
      )
      ..onRequest('POST', '/api/plugins/kanban/boards', (request) {
        final body = jsonDecode(request.data as String) as Map;
        final slug = body['slug'] as String;
        return (posts[slug] ??= Completer<FakeResponse>()).future;
      });
    await pumpBoard(tester);

    Future<void> submit(String name) async {
      await tester.tap(find.tooltip('Switch board'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New board…'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Board name'),
        name,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Create'));
      await tester.pumpAndSettle();
    }

    await submit('Alpha');
    await submit('Beta');
    expect(posts.keys, containsAll(['alpha', 'beta']));

    // Alpha's answer lands while Beta is still in flight: it must not jump in.
    created.add('alpha');
    posts['alpha']!.complete((
      status: 200,
      body: {
        'board': {'slug': 'alpha'},
      },
    ));
    await settle(tester);
    expect(lastBoardQuery()['board'], 'default');

    created.add('beta');
    posts['beta']!.complete((
      status: 200,
      body: {
        'board': {'slug': 'beta'},
      },
    ));
    await settle(tester);
    expect(lastBoardQuery()['board'], 'beta');
  });

  testWidgets('the latest create opens its board when it answers first', (
    tester,
  ) async {
    final created = <String>{};
    final posts = <String, Completer<FakeResponse>>{};
    server
      ..onRequest(
        'GET',
        '/api/plugins/kanban/boards',
        (_) => (
          status: 200,
          body: kanbanBoardsBody([
            (slug: 'default', name: 'Default', total: 2, current: true),
            for (final slug in created)
              (slug: slug, name: slug, total: 0, current: false),
          ]),
        ),
      )
      ..onRequest('POST', '/api/plugins/kanban/boards', (request) {
        final body = jsonDecode(request.data as String) as Map;
        return (posts[body['slug'] as String] ??= Completer<FakeResponse>())
            .future;
      });
    await pumpBoard(tester);

    Future<void> submit(String name) async {
      await tester.tap(find.tooltip('Switch board'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New board…'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Board name'),
        name,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Create'));
      await tester.pumpAndSettle();
    }

    await submit('Alpha');
    await submit('Beta');

    created.add('beta');
    posts['beta']!.complete((
      status: 200,
      body: {
        'board': {'slug': 'beta'},
      },
    ));
    await settle(tester);
    expect(lastBoardQuery()['board'], 'beta');

    // The older answer lands afterwards and leaves the newer board alone.
    created.add('alpha');
    posts['alpha']!.complete((
      status: 200,
      body: {
        'board': {'slug': 'alpha'},
      },
    ));
    await settle(tester);
    expect(lastBoardQuery()['board'], 'beta');
  });

  testWidgets('keeps a reserved name when the create answer is ambiguous', (
    tester,
  ) async {
    server.on('POST', '/api/plugins/kanban/boards', {
      'detail': 'bad gateway',
    }, status: 502);
    await pumpBoard(tester);

    Future<void> openForm(String name) async {
      await tester.tap(find.tooltip('Switch board'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New board…'));
      await settle(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Board name'),
        name,
      );
      await tester.pumpAndSettle();
    }

    await openForm('Alpha');
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await settle(tester);
    expect(
      server.requestsTo('POST', '/api/plugins/kanban/boards'),
      hasLength(1),
    );
    expect(
      find.text(
        "Couldn't confirm the board was created. Check the board list "
        'before trying again.',
      ),
      findsOneWidget,
    );

    // A 5xx may still have created the board, so the name stays reserved.
    await openForm('Alpha!');
    expect(find.text('A board with this name already exists.'), findsOneWidget);
    expect(
      server.requestsTo('POST', '/api/plugins/kanban/boards'),
      hasLength(1),
    );
  });

  testWidgets('frees a reserved name when the plugin refuses the create', (
    tester,
  ) async {
    final post = Completer<FakeResponse>();
    server.onRequest('POST', '/api/plugins/kanban/boards', (_) => post.future);
    await pumpBoard(tester);

    Future<void> openForm(String name) async {
      await tester.tap(find.tooltip('Switch board'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New board…'));
      await settle(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Board name'),
        name,
      );
      await tester.pumpAndSettle();
    }

    await openForm('Alpha');
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();

    await openForm('Alpha!');
    expect(find.text('A board with this name already exists.'), findsOneWidget);

    // The plugin refuses the first create; the open form revalidates itself.
    post.complete((status: 400, body: {'detail': 'invalid board slug'}));
    await settle(tester);

    expect(find.text('A board with this name already exists.'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Create'))
          .onPressed,
      isNotNull,
    );
    expect(
      server.requestsTo('POST', '/api/plugins/kanban/boards'),
      hasLength(1),
    );
  });

  testWidgets('a 4xx with an unrecognized body still frees the name', (
    tester,
  ) async {
    final post = Completer<FakeResponse>();
    server.onRequest('POST', '/api/plugins/kanban/boards', (_) => post.future);
    await pumpBoard(tester);

    Future<void> openForm(String name) async {
      await tester.tap(find.tooltip('Switch board'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New board…'));
      await settle(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Board name'),
        name,
      );
      await tester.pumpAndSettle();
    }

    await openForm('Alpha');
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();
    await openForm('Alpha!');
    expect(find.text('A board with this name already exists.'), findsOneWidget);

    // A 403 whose JSON body is truncated is still the plugin's own refusal;
    // the create reads the status without decoding the body.
    post.complete((status: 403, body: const FakeBrokenBody('{"detail":')));
    await settle(tester);

    expect(find.text('A board with this name already exists.'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Create'))
          .onPressed,
      isNotNull,
    );
    expect(
      server.requestsTo('POST', '/api/plugins/kanban/boards'),
      hasLength(1),
    );
  });

  testWidgets('a refusal without a reason is localized', (tester) async {
    server.on(
      'POST',
      '/api/plugins/kanban/boards',
      <String, Object?>{},
      status: 403,
    );
    await pumpBoard(tester, locale: const Locale('de'));

    await tester.tap(find.tooltip('Board wechseln'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Neues Board…'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Alpha');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Erstellen'));
    await settle(tester);

    expect(
      find.text('Etwas ist schiefgelaufen. Versuche es noch einmal.'),
      findsOneWidget,
    );
    expect(
      server.requestsTo('POST', '/api/plugins/kanban/boards'),
      hasLength(1),
    );
  });

  testWidgets('a failed refresh makes names unknown even with cached rows', (
    tester,
  ) async {
    var lists = 0;
    server.onRequest('GET', '/api/plugins/kanban/boards', (_) {
      final failing = lists > 0;
      lists++;
      return failing
          ? (status: 503, body: {'detail': 'unavailable'})
          : (
              status: 200,
              body: kanbanBoardsBody([
                (slug: 'default', name: 'Default', total: 2, current: true),
                (slug: 'ops', name: 'Ops', total: 1, current: false),
              ]),
            );
    });
    await pumpBoard(tester);
    expect(lists, 1);

    // The manager's refresh fails; the cached rows stay but cannot vouch.
    await tester.tap(find.tooltip('Switch board'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manage boards…'));
    await tester.pumpAndSettle();
    expect(lists, 2);

    await tester.tap(find.tooltip('New board'));
    await settle(tester);

    // The retry fails too, so no form opens and nothing is sent.
    expect(lists, 3);
    expect(find.text('Board name'), findsNothing);
    expect(
      find.text("Couldn't check the board names. Try again."),
      findsOneWidget,
    );
    expect(server.requestsTo('POST', '/api/plugins/kanban/boards'), isEmpty);
  });

  testWidgets('default is taken even when the list omits it', (tester) async {
    server.on(
      'GET',
      '/api/plugins/kanban/boards',
      kanbanBoardsBody([(slug: 'ops', name: 'Ops', total: 0, current: true)]),
    );
    await pumpBoard(tester);

    await tester.tap(find.tooltip('Switch board'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New board…'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Board name'),
      'Default!',
    );
    await tester.pumpAndSettle();

    expect(find.text('A board with this name already exists.'), findsOneWidget);
    expect(server.requestsTo('POST', '/api/plugins/kanban/boards'), isEmpty);
  });

  testWidgets('a lost create answer says it could not confirm', (tester) async {
    server.onRequest(
      'POST',
      '/api/plugins/kanban/boards',
      (request) => throw DioException(
        requestOptions: request,
        type: DioExceptionType.connectionError,
      ),
    );
    await pumpBoard(tester);

    Future<void> openForm(String name) async {
      await tester.tap(find.tooltip('Switch board'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New board…'));
      await settle(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Board name'),
        name,
      );
      await tester.pumpAndSettle();
    }

    await openForm('Alpha');
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await settle(tester);

    expect(
      find.text(
        "Couldn't confirm the board was created. Check the board list "
        'before trying again.',
      ),
      findsOneWidget,
    );
    expect(
      server.requestsTo('POST', '/api/plugins/kanban/boards'),
      hasLength(1),
    );

    // The name stays reserved because the create may have happened.
    await openForm('Alpha!');
    expect(find.text('A board with this name already exists.'), findsOneWidget);
    expect(
      server.requestsTo('POST', '/api/plugins/kanban/boards'),
      hasLength(1),
    );
  });

  testWidgets(
    'a 303 redirect is not followed and does not complete the create',
    (tester) async {
      server.on('POST', '/api/plugins/kanban/boards', {
        'board': {},
      }, status: 303);
      await pumpBoard(tester);

      Future<void> openForm(String name) async {
        await tester.tap(find.tooltip('Switch board'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('New board…'));
        await settle(tester);
        await tester.enterText(
          find.widgetWithText(TextField, 'Board name'),
          name,
        );
        await tester.pumpAndSettle();
      }

      await openForm('Alpha');
      await tester.tap(find.widgetWithText(FilledButton, 'Create'));
      await settle(tester);

      // The create asks not to follow redirects, so the 303 cannot become a
      // GET whose 200 looks like a create.
      expect(
        server
            .requestsTo('POST', '/api/plugins/kanban/boards')
            .single
            .followRedirects,
        isFalse,
      );
      expect(lastBoardQuery()['board'], 'default');
      expect(
        find.text(
          "Couldn't confirm the board was created. Check the board list "
          'before trying again.',
        ),
        findsOneWidget,
      );

      await openForm('Alpha!');
      expect(
        find.text('A board with this name already exists.'),
        findsOneWidget,
      );
      expect(
        server.requestsTo('POST', '/api/plugins/kanban/boards'),
        hasLength(1),
      );
    },
  );

  testWidgets('a manager refresh decides names before the form opens', (
    tester,
  ) async {
    final held = Completer<FakeResponse>();
    var lists = 0;
    server.onRequest('GET', '/api/plugins/kanban/boards', (_) {
      lists++;
      if (lists == 1) {
        return (
          status: 200,
          body: kanbanBoardsBody([
            (slug: 'default', name: 'Default', total: 2, current: true),
            (slug: 'ops', name: 'Ops', total: 1, current: false),
          ]),
        );
      }
      return held.future;
    });
    await pumpBoard(tester);
    expect(lists, 1);

    await tester.tap(find.tooltip('Switch board'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manage boards…'));
    await tester.pumpAndSettle();
    expect(lists, 2);

    // The manager's refresh is in flight; the form waits for its answer.
    await tester.tap(find.tooltip('New board'));
    await tester.pump();
    expect(find.text('Board name'), findsNothing);

    held.complete((
      status: 200,
      body: kanbanBoardsBody([
        (slug: 'default', name: 'Default', total: 2, current: true),
        (slug: 'ops', name: 'Ops', total: 1, current: false),
        (slug: 'alpha', name: 'Alpha', total: 0, current: false),
      ]),
    ));
    await settle(tester);

    // The form validates against the refreshed list, not the stale one.
    expect(find.widgetWithText(TextField, 'Board name'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Board name'),
      'Alpha!',
    );
    await tester.pumpAndSettle();
    expect(find.text('A board with this name already exists.'), findsOneWidget);
    expect(server.requestsTo('POST', '/api/plugins/kanban/boards'), isEmpty);
  });

  testWidgets('a pending list read opens nothing over a pushed page', (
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
    await pumpBoard(tester);

    await tester.tap(find.tooltip('Switch board'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New board…'));
    await tester.pump();

    // Push the manager while the availability read is still pending.
    await tester.tap(find.tooltip('Switch board'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manage boards…'));
    await tester.pumpAndSettle();
    expect(find.text('Boards'), findsOneWidget);

    held.complete((
      status: 200,
      body: kanbanBoardsBody([
        (slug: 'default', name: 'Default', total: 0, current: true),
      ]),
    ));
    // The applied list restarts the board; the availability check is only
    // settled once that read answers too.
    for (var i = 0; i < 200; i++) {
      final started = server
          .requestsTo('GET', '/api/plugins/kanban/board')
          .any((r) => r.queryParameters['board'] == 'default');
      if (started) break;
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(
      server
          .requestsTo('GET', '/api/plugins/kanban/board')
          .any((r) => r.queryParameters['board'] == 'default'),
      isTrue,
    );
    restart.complete((status: 200, body: kanbanBoardBody([])));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 1));
    }
    await tester.pumpAndSettle();

    // Neither the form nor its retry message appears over the manager.
    expect(find.text('Board name'), findsNothing);
    expect(
      find.text("Couldn't check the board names. Try again."),
      findsNothing,
    );
    expect(find.text('Boards'), findsOneWidget);
  });

  testWidgets('a pending list read that lands while paused opens nothing', (
    tester,
  ) async {
    final held = Completer<FakeResponse>();
    var reads = 0;
    server.onRequest('GET', '/api/plugins/kanban/boards', (_) {
      reads++;
      return reads == 1
          ? (status: 500, body: {'detail': 'the board list failed'})
          : held.future;
    });
    await pumpBoard(tester);
    expect(reads, 1);

    await tester.tap(find.tooltip('Switch board'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New board…'));
    await tester.pump();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    held.complete((
      status: 200,
      body: kanbanBoardsBody([
        (slug: 'default', name: 'Default', total: 0, current: true),
      ]),
    ));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    expect(find.text('Board name'), findsNothing);
    expect(
      find.text("Couldn't check the board names. Try again."),
      findsNothing,
    );

    // Returning to the foreground does not bring the form back either.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Board name'), findsNothing);
    expect(
      find.text("Couldn't check the board names. Try again."),
      findsNothing,
    );
  });

  testWidgets('a manager create is newer than a pending switcher create', (
    tester,
  ) async {
    final created = <String>{};
    final posts = <String, Completer<FakeResponse>>{};
    server
      ..onRequest(
        'GET',
        '/api/plugins/kanban/boards',
        (_) => (
          status: 200,
          body: kanbanBoardsBody([
            (slug: 'default', name: 'Default', total: 2, current: true),
            for (final slug in created)
              (slug: slug, name: slug, total: 0, current: false),
          ]),
        ),
      )
      ..onRequest('POST', '/api/plugins/kanban/boards', (request) {
        final body = jsonDecode(request.data as String) as Map;
        return (posts[body['slug'] as String] ??= Completer<FakeResponse>())
            .future;
      });
    await pumpBoard(tester);

    // Alpha from the switcher, still pending.
    await tester.tap(find.tooltip('Switch board'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New board…'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Board name'),
      'Alpha',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();
    expect(posts.keys, contains('alpha'));

    // Beta from the manager, also pending and newer.
    await tester.tap(find.tooltip('Switch board'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manage boards…'));
    await tester.pumpAndSettle();
    await tester.tap(find.tooltip('New board'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Board name'),
      'Beta',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();
    expect(posts.keys, contains('beta'));

    // The older switcher answer must not select its board.
    created.add('alpha');
    posts['alpha']!.complete((
      status: 200,
      body: {
        'board': {'slug': 'alpha'},
      },
    ));
    await settle(tester);
    expect(lastBoardQuery()['board'], 'default');

    created.add('beta');
    posts['beta']!.complete((
      status: 200,
      body: {
        'board': {'slug': 'beta'},
      },
    ));
    await settle(tester);
    expect(lastBoardQuery()['board'], 'default');
  });

  for (final (label, platform) in [
    ('phone', null),
    ('Mac', TargetPlatform.macOS),
  ]) {
    testWidgets(
      'a failed board list still lets the manager recover it, $label',
      (tester) async {
        var lists = 0;
        server.onRequest('GET', '/api/plugins/kanban/boards', (_) {
          lists++;
          if (lists == 1) {
            return (status: 500, body: {'detail': 'the board list failed'});
          }
          return (
            status: 200,
            body: kanbanBoardsBody([
              (slug: 'default', name: 'Default', total: 2, current: true),
              (slug: 'ops', name: 'Ops', total: 1, current: false),
            ]),
          );
        });
        await pumpBoard(tester, platform: platform);
        expect(lists, 1);

        // The switcher is offered although the list never arrived, and both
        // entries are there.
        await tester.tap(find.tooltip('Switch board'));
        await tester.pumpAndSettle();
        expect(find.text('New board…'), findsOneWidget);
        expect(find.text('Manage boards…'), findsOneWidget);

        await tester.tap(find.text('Manage boards…'));
        await settle(tester);

        expect(lists, 2);
        expect(find.text('Default'), findsOneWidget);
        expect(find.text('Ops'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'a late create answer does not take back a board picked meanwhile',
    (tester) async {
      final post = Completer<FakeResponse>();
      var created = false;
      server
        ..onRequest(
          'GET',
          '/api/plugins/kanban/boards',
          (_) => (
            status: 200,
            body: kanbanBoardsBody([
              (slug: 'default', name: 'Default', total: 2, current: true),
              (slug: 'ops', name: 'Ops', total: 1, current: false),
              if (created)
                (
                  slug: 'q3-launch',
                  name: 'Q3 Launch',
                  total: 0,
                  current: false,
                ),
            ]),
          ),
        )
        ..onRequest('POST', '/api/plugins/kanban/boards', (_) => post.future);
      await pumpBoard(tester);

      await tester.tap(find.tooltip('Switch board'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New board…'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Board name'),
        'Q3 Launch',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Create'));
      await tester.pumpAndSettle();

      // The create is still in flight; pick another board.
      await tester.tap(find.tooltip('Switch board'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Ops (1)'),
      );
      await settle(tester);
      expect(lastBoardQuery()['board'], 'ops');

      // Back to the board the create started from: that is still a choice.
      await tester.tap(find.tooltip('Switch board'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Default (2)'),
      );
      await settle(tester);
      expect(lastBoardQuery()['board'], 'default');

      created = true;
      post.complete((
        status: 200,
        body: {
          'board': {'slug': 'q3-launch'},
        },
      ));
      await settle(tester);

      // The late answer reloads the list but leaves the picked board alone.
      expect(lastBoardQuery()['board'], 'default');
    },
  );

  testWidgets('creating from the switcher opens it after a failed first list', (
    tester,
  ) async {
    var lists = 0;
    var created = false;
    server
      ..onRequest('GET', '/api/plugins/kanban/boards', (_) {
        lists++;
        if (lists == 1) {
          return (status: 500, body: {'detail': 'the board list failed'});
        }
        return (
          status: 200,
          body: kanbanBoardsBody([
            (slug: 'default', name: 'Default', total: 2, current: true),
            (slug: 'ops', name: 'Ops', total: 1, current: false),
            if (created)
              (slug: 'q3-launch', name: 'Q3 Launch', total: 0, current: false),
          ]),
        );
      })
      ..onRequest('POST', '/api/plugins/kanban/boards', (_) {
        created = true;
        return (
          status: 200,
          body: {
            'board': {'slug': 'q3-launch'},
          },
        );
      });
    await pumpBoard(tester);

    await tester.tap(find.tooltip('Switch board'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New board…'));
    await settle(tester);
    // The first list read failed; the form's own check reads it again first.
    await tester.enterText(
      find.widgetWithText(TextField, 'Board name'),
      'Q3 Launch',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await settle(tester);

    // The reload picked the server's current board; that is not a user pick,
    // so the created board still opens.
    expect(lastBoardQuery()['board'], 'q3-launch');
  });

  testWidgets('the live dot says whether the event stream is connected', (
    tester,
  ) async {
    await pumpBoard(tester);
    expect(find.tooltip('Live'), findsOneWidget);

    await sockets.single.local.sink.close();
    await tester.pump();

    expect(find.tooltip('Reconnecting…'), findsOneWidget);
  });

  testWidgets('the board reconnects a second after the stream drops', (
    tester,
  ) async {
    await pumpBoard(tester);
    await sockets.single.local.sink.close();
    await tester.pump();

    await tester.pump(const Duration(milliseconds: 900));
    expect(sockets, hasLength(1));

    await tester.pump(const Duration(milliseconds: 100));
    expect(sockets, hasLength(2));
    expect(find.tooltip('Live'), findsOneWidget);
  });
}

/// The shell's pattern: the Kanban page stays mounted while a chat page takes
/// the screen, so its `_visible` turns false without disposing it.
class _KanbanTabs extends StatefulWidget {
  const _KanbanTabs({required this.kanban});

  final Widget kanban;

  @override
  State<_KanbanTabs> createState() => _KanbanTabsState();
}

class _KanbanTabsState extends State<_KanbanTabs> {
  var _kanban = true;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Visibility(visible: _kanban, maintainState: true, child: widget.kanban),
      if (!_kanban)
        const Positioned.fill(
          child: ColoredBox(
            color: Colors.white,
            child: Center(child: Text('Chat page')),
          ),
        ),
      Positioned(
        top: 0,
        left: 0,
        child: TextButton(
          key: const Key('leave-kanban'),
          onPressed: () => setState(() => _kanban = false),
          child: const Text('Chat'),
        ),
      ),
    ],
  );
}
