import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/auth/auth_controller.dart';
import 'package:hermes_app/src/kanban/kanban_create_screen.dart';
import 'package:hermes_app/src/kanban/kanban_inspector.dart';
import 'package:hermes_app/src/kanban/kanban_repository.dart';
import 'package:hermes_app/src/kanban/kanban_screen.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_card.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_inspector_layout.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_board_switcher.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_mac_toolbar.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_task_panel.dart';
import 'package:hermes_app/src/macos/mac_commands.dart';
import 'package:hermes_app/src/macos/mac_window.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:stream_channel/stream_channel.dart';

import 'support/fake_hermes_server.dart';
import 'support/kanban_fixtures.dart';
import 'support/mac_commands_builder.dart';
import 'support/tooltip_finder.dart';

void main() {
  late FakeHermesServer server;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    server = FakeHermesServer()
      ..on(
        'GET',
        '/api/plugins/kanban/boards',
        kanbanBoardsBody([
          (slug: 'default', name: 'Default', total: 2, current: true),
        ]),
      )
      ..on(
        'GET',
        '/api/plugins/kanban/board',
        kanbanBoardBody([
          kanbanTaskRow(
            id: 't_run',
            title: 'Migrate webhooks',
            status: 'running',
            assignee: 'coder',
            progress: {'done': 1, 'total': 2},
          ),
          kanbanTaskRow(id: 't_todo', title: 'Write docs', status: 'todo'),
        ]),
      )
      ..on(
        'GET',
        '/api/plugins/kanban/tasks/t_todo',
        kanbanTaskDetailBody(
          kanbanTaskRow(id: 't_todo', title: 'Write docs', status: 'todo')
            ..['body'] = 'Details here',
        ),
      )
      ..on('GET', '/api/plugins/kanban/assignees', {
        'assignees': ['coder'],
      })
      ..on('GET', '/api/plugins/kanban/model-options', {'providers': []});
  });

  Future<void> pumpBoard(
    WidgetTester tester, {
    Size size = const Size(1400, 900),
    TargetPlatform platform = TargetPlatform.macOS,
    MacCommandRegistry? commands,
    bool desktopKeys = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthController>(
        create: (_) => AuthController(),
        child: MaterialApp(
          theme: buildHermesLightTheme(platform: platform),
          builder: macCommandsBuilder(commands, desktopKeys: desktopKeys),
          home: KanbanScreen(
            repository: KanbanRepository(server.client()),
            connect: ({required since, board}) async =>
                StreamChannelController<String>().foreign,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final inspector = find.byKey(const Key('kanban-inspector'));
  final toggle = find.byKey(const Key('kanban-inspector-toggle'));

  /// Gives the fake server real turns until it has served the board read for
  /// [slug], alternating with widget pumps so both clocks move.
  Future<void> waitForBoardRead(WidgetTester tester, String slug) async {
    bool seen() => server
        .requestsTo('GET', '/api/plugins/kanban/board')
        .any((r) => r.queryParameters['board'] == slug);
    for (var i = 0; i < 200 && !seen(); i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(seen(), isTrue, reason: 'no board read for $slug');
    await tester.pumpAndSettle();
  }

  bool cardSelected(WidgetTester tester, String title) => tester
      .widget<KanbanCard>(
        find.ancestor(of: find.text(title), matching: find.byType(KanbanCard)),
      )
      .selected;

  testWidgets('creating a board closes the task the inspector held', (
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
            if (created)
              (slug: 'ops-team', name: 'Ops team', total: 0, current: false),
          ]),
        ),
      )
      ..onRequest('POST', '/api/plugins/kanban/boards', (_) {
        created = true;
        return (
          status: 200,
          body: {
            'board': {'slug': 'ops-team'},
          },
        );
      })
      ..on(
        'GET',
        '/api/plugins/kanban/board',
        kanbanBoardBody([]),
        query: {'board': 'ops-team'},
      );
    await pumpBoard(tester);

    await tester.tap(find.text('Write docs'));
    await tester.pumpAndSettle();
    expect(find.text('Details here'), findsOneWidget);

    await tester.tap(find.tooltip('Switch board'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New board…'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Board name'),
      'Ops team',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();
    await waitForBoardRead(tester, 'ops-team');

    // The old task is not carried onto the new board, nor read for it, and
    // the new board itself was fetched.
    expect(find.byType(KanbanTaskPanel), findsNothing);
    expect(find.text('No task selected'), findsOneWidget);
    expect(
      server
          .requestsTo('GET', '/api/plugins/kanban/tasks/t_todo')
          .where((r) => r.queryParameters['board'] == 'ops-team'),
      isEmpty,
    );
    expect(
      server
          .requestsTo('GET', '/api/plugins/kanban/board')
          .where((r) => r.queryParameters['board'] == 'ops-team'),
      isNotEmpty,
    );
  });

  testWidgets('a list fallback under the manager closes the inspector task', (
    tester,
  ) async {
    server.on(
      'GET',
      '/api/plugins/kanban/board',
      kanbanBoardBody([]),
      query: {'board': 'ops'},
    );
    await pumpBoard(tester);

    await tester.tap(find.text('Write docs'));
    await tester.pumpAndSettle();
    expect(find.text('Details here'), findsOneWidget);

    // The refreshed list no longer has the board on screen, so the controller
    // falls back to the current one while the manager is open.
    server.on(
      'GET',
      '/api/plugins/kanban/boards',
      kanbanBoardsBody([(slug: 'ops', name: 'Ops', total: 0, current: true)]),
    );
    await tester.tap(find.tooltip('Switch board'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manage boards…'));
    await tester.pumpAndSettle();
    await waitForBoardRead(tester, 'ops');

    // The manager covers the board; look at the inspector once it is gone.
    await tester.tap(find.byKey(const Key('settings-back')));
    await tester.pumpAndSettle();

    expect(find.byType(KanbanTaskPanel), findsNothing);
    expect(find.text('No task selected'), findsOneWidget);
    expect(
      server
          .requestsTo('GET', '/api/plugins/kanban/tasks/t_todo')
          .where((r) => r.queryParameters['board'] == 'ops'),
      isEmpty,
    );
  });

  testWidgets('the Mac toolbar keeps its last action at the trailing inset', (
    tester,
  ) async {
    await pumpBoard(tester);

    final more = tester.getRect(find.tooltip('More'));
    expect(more.right, closeTo(1400 - 12, 0.5));
  });

  testWidgets('View > Reload reads the board again', (tester) async {
    final commands = MacCommandRegistry();
    addTearDown(commands.dispose);
    await pumpBoard(tester, commands: commands);
    final before = server.requestsTo('GET', '/api/plugins/kanban/board').length;

    expect(commands.handlerFor(MacCommand.reload)?.enabled, isTrue);
    expect(commands.invoke(MacCommand.reload), isTrue);
    await tester.pumpAndSettle();

    expect(
      server.requestsTo('GET', '/api/plugins/kanban/board').length,
      before + 1,
    );
    expect(find.tooltip('Refresh ⌘R'), findsOneWidget);
  });

  for (final platform in [TargetPlatform.linux, TargetPlatform.windows]) {
    testWidgets('Ctrl+R and F5 read the board again on $platform', (
      tester,
    ) async {
      final commands = MacCommandRegistry();
      addTearDown(commands.dispose);
      await pumpBoard(
        tester,
        platform: platform,
        commands: commands,
        desktopKeys: true,
      );
      int boards() =>
          server.requestsTo('GET', '/api/plugins/kanban/board').length;
      final before = boards();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(boards(), before + 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.pumpAndSettle();
      expect(boards(), before + 2);
    });
  }

  testWidgets(
    'the Mac toolbar names the board in its switcher, the filter and the count',
    (tester) async {
      await pumpBoard(tester);

      expect(find.text('Kanban'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(KanbanBoardSwitcher),
          matching: find.text('Default'),
        ),
        findsOneWidget,
      );
      expect(find.text('all profiles · 2 tasks'), findsOneWidget);
      expect(find.tooltip('New Task ⌘N'), findsOneWidget);
      expect(find.tooltip('Hide Inspector ⌥⌘I'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.byType(AppBar), findsNothing);
      expect(
        tester.getSize(find.byType(KanbanMacToolbar)).height,
        kMacToolbarHeight,
      );
    },
  );

  testWidgets('the profile filter in the toolbar narrows the board', (
    tester,
  ) async {
    await pumpBoard(tester);
    expect(find.text('All assignees'), findsNothing);

    await tester.tap(find.bySemanticsLabel('Filter by profile'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<({String? profile})>, 'coder'),
    );
    await tester.pumpAndSettle();

    expect(find.text('coder · 1 task'), findsOneWidget);
    expect(find.text('Write docs'), findsNothing);
  });

  testWidgets('a card opens in the docked inspector and shows as selected', (
    tester,
  ) async {
    await pumpBoard(tester);
    expect(find.text('No task selected'), findsOneWidget);

    await tester.tap(find.text('Write docs'));
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Details here'), findsOneWidget);
    final panel = tester.getRect(inspector);
    expect(panel.width, kKanbanInspectorWidth);
    expect(panel.right, 1400);
    expect(
      find.descendant(of: inspector, matching: find.byType(KanbanTaskPanel)),
      findsOneWidget,
    );
    expect(cardSelected(tester, 'Write docs'), isTrue);
    expect(cardSelected(tester, 'Migrate webhooks'), isFalse);
  });

  testWidgets('the columns are 232 points wide, 12 apart, 16 from the edge', (
    tester,
  ) async {
    await pumpBoard(tester);

    final running = tester.getRect(
      find.ancestor(
        of: find.text('Migrate webhooks'),
        matching: find.byType(KanbanCard),
      ),
    );
    final todo = tester.getRect(
      find.ancestor(
        of: find.text('Write docs'),
        matching: find.byType(KanbanCard),
      ),
    );
    expect(todo.width, 232);
    expect((running.left - todo.left) % (232 + 12), 0);
  });

  testWidgets('the toggle hides and shows the inspector and is remembered', (
    tester,
  ) async {
    await pumpBoard(tester);
    await tester.tap(find.text('Write docs'));
    await tester.pumpAndSettle();

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(inspector, findsNothing);
    expect(cardSelected(tester, 'Write docs'), isFalse);
    expect(
      await SharedPreferencesAsync().getBool(kanbanInspectorShownKey),
      isFalse,
    );

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('Details here'), findsOneWidget);
  });

  testWidgets('a hidden inspector starts hidden and a card click shows it', (
    tester,
  ) async {
    await SharedPreferencesAsync().setBool(kanbanInspectorShownKey, false);
    await pumpBoard(tester);
    expect(inspector, findsNothing);

    await tester.tap(find.text('Write docs'));
    await tester.pumpAndSettle();

    expect(find.text('Details here'), findsOneWidget);
  });

  testWidgets('View > Inspector (option-command-I) hides and shows it', (
    tester,
  ) async {
    final commands = MacCommandRegistry();
    addTearDown(commands.dispose);
    await pumpBoard(tester, commands: commands);
    String? title() => commands.handlerFor(MacCommand.toggleInspector)?.title;
    expect(inspector, findsOneWidget);
    expect(title(), 'Hide Inspector');

    expect(commands.invoke(MacCommand.toggleInspector), isTrue);
    await tester.pumpAndSettle();
    expect(inspector, findsNothing);
    expect(title(), 'Show Inspector');

    commands.invoke(MacCommand.toggleInspector);
    await tester.pumpAndSettle();
    expect(inspector, findsOneWidget);
  });

  testWidgets('File > New Task (command-N) opens the new task form', (
    tester,
  ) async {
    final commands = MacCommandRegistry();
    addTearDown(commands.dispose);
    await pumpBoard(tester, commands: commands);
    expect(commands.handlerFor(MacCommand.newChat)?.title, 'New Task');

    expect(commands.invoke(MacCommand.newChat), isTrue);
    await tester.pumpAndSettle();

    expect(find.byType(KanbanCreateScreen), findsOneWidget);
  });

  testWidgets('the inspector is not in the menu off macOS', (tester) async {
    final commands = MacCommandRegistry();
    addTearDown(commands.dispose);
    await pumpBoard(tester, platform: TargetPlatform.iOS, commands: commands);

    expect(commands.handlerFor(MacCommand.toggleInspector), isNull);
  });

  testWidgets('a compact window lays the inspector over the board', (
    tester,
  ) async {
    await pumpBoard(tester, size: const Size(700, 800));
    expect(inspector, findsNothing);
    final boardWidth = tester.getSize(find.byType(KanbanInspectorLayout)).width;

    await tester.tap(find.text('Write docs'));
    await tester.pumpAndSettle();

    final panel = tester.getRect(inspector);
    expect(panel.width, kKanbanInspectorWidth);
    expect(panel.right, 700);
    expect(panel.top, kMacToolbarHeight);
    final shadow =
        (tester.widget<Container>(inspector).decoration! as BoxDecoration)
            .boxShadow;
    expect(shadow, isNotEmpty);
    expect(
      tester.getSize(find.byType(KanbanInspectorLayout)).width,
      boardWidth,
    );
  });

  testWidgets('iOS keeps the form sheet', (tester) async {
    await pumpBoard(tester, platform: TargetPlatform.iOS);

    await tester.tap(find.text('Write docs'));
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(KanbanInspectorLayout), findsNothing);
  });
}
