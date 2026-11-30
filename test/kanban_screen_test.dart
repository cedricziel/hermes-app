import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/widgets/adaptive_dialog.dart';
import 'package:hermes_app/src/widgets/grouped_dialog.dart';
import 'package:hermes_app/src/auth/auth_controller.dart';
import 'package:hermes_app/src/command_palette/palette_sources.dart';
import 'package:hermes_app/src/kanban/kanban_repository.dart';
import 'package:hermes_app/src/kanban/kanban_screen.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_card.dart';
import 'package:hermes_app/src/shell/shell_navigation.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:stream_channel/stream_channel.dart';

import 'support/accessibility.dart';
import 'support/fake_hermes_server.dart';
import 'support/kanban_fixtures.dart';
import 'support/tooltip_finder.dart';

void main() {
  late FakeHermesServer server;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    server = FakeHermesServer()
      ..on('GET', '/api/plugins/kanban/boards', kanbanBoardsBody([]));
  });

  Future<void> pumpBoard(
    WidgetTester tester, {
    required Size size,
    double windowControlsInset = 0,
    TargetPlatform? platform,
    PaletteSources? paletteSources,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthController>(
        create: (_) => AuthController(),
        child: MaterialApp(
          theme: buildHermesLightTheme(platform: platform).copyWith(
            appBarTheme: AppBarTheme(
              leadingWidth: windowControlsInset == 0
                  ? null
                  : windowControlsInset + 56,
            ),
          ),
          home: PaletteSourceScope(
            sources: paletteSources ?? PaletteSources(),
            child: ShellMenu(
              onOpen: () {},
              leadingInset: windowControlsInset,
              child: KanbanScreen(
                repository: KanbanRepository(server.client()),
                connect: ({required since, board}) async =>
                    StreamChannelController<String>().foreign,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  void serveTasks() => server.on(
    'GET',
    '/api/plugins/kanban/board',
    kanbanBoardBody([
      kanbanTaskRow(
        id: 't_run',
        title: 'Migrate webhooks',
        status: 'running',
        assignee: 'coder',
        priority: 2,
        commentCount: 4,
        progress: {'done': 2, 'total': 5},
      ),
      kanbanTaskRow(id: 't_todo', title: 'Write docs', status: 'todo'),
    ]),
  );

  testWidgets('a failed board read is a settled palette source', (
    tester,
  ) async {
    final sources = PaletteSources();
    addTearDown(sources.dispose);
    server.on('GET', '/api/plugins/kanban/board', {'detail': 'x'}, status: 500);
    await pumpBoard(
      tester,
      size: const Size(1200, 900),
      paletteSources: sources,
    );

    final source = sources.sources.single;
    expect(source.loaded, isTrue);
    expect(source.notLoadedHint(), isEmpty);
    expect(source.search('x'), isEmpty);
  });

  /// Starts selection mode from the card's menu, which a long press opens.
  Future<void> selectCard(WidgetTester tester, String title) async {
    await tester.longPress(find.text(title));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();
  }

  testWidgets('a phone shows one status at a time behind chips', (
    tester,
  ) async {
    serveTasks();
    await pumpBoard(tester, size: const Size(400, 800));

    expect(find.text('Migrate webhooks'), findsOneWidget);
    expect(find.text('coder'), findsOneWidget);
    expect(find.text('P2'), findsOneWidget);
    expect(find.text('2/5'), findsOneWidget);
    expect(find.text('Write docs'), findsNothing);

    await tester.ensureVisible(find.text('Todo 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Todo 1'));
    await tester.pumpAndSettle();

    expect(find.text('Write docs'), findsOneWidget);
    expect(find.text('Migrate webhooks'), findsNothing);
  });

  testWidgets('a wide screen shows the columns side by side', (tester) async {
    serveTasks();
    await pumpBoard(tester, size: const Size(1400, 900));

    expect(find.text('Migrate webhooks'), findsOneWidget);
    expect(find.text('Write docs'), findsOneWidget);
    expect(find.text('Running  1'), findsOneWidget);
  });

  testWidgets('search narrows the cards', (tester) async {
    serveTasks();
    await pumpBoard(tester, size: const Size(1400, 900));

    await tester.enterText(find.byType(TextField).first, 'docs');
    await tester.pumpAndSettle();

    expect(find.text('Write docs'), findsOneWidget);
    expect(find.text('Migrate webhooks'), findsNothing);
  });

  const notice = 'Could not refresh. Showing the last board.';

  testWidgets('says so when the plugin has been turned off', (tester) async {
    server.on('GET', '/api/plugins/kanban/board', {'detail': 'x'}, status: 404);
    await pumpBoard(tester, size: const Size(400, 800));

    expect(find.text('Kanban isn’t available'), findsOneWidget);
  });

  testWidgets('says so when the plugin is turned off during a refresh', (
    tester,
  ) async {
    serveTasks();
    await pumpBoard(tester, size: const Size(1400, 900));

    server.on('GET', '/api/plugins/kanban/board', {'detail': 'x'}, status: 404);
    await tester.tap(find.tooltip('Refresh'));
    await tester.pumpAndSettle();

    expect(find.text('Kanban isn’t available'), findsOneWidget);
    expect(find.text(notice), findsNothing);
    expect(find.text('Migrate webhooks'), findsNothing);
  });

  testWidgets('offers a retry when the board fails to load', (tester) async {
    server.on('GET', '/api/plugins/kanban/board', {'detail': 'x'}, status: 500);
    await pumpBoard(tester, size: const Size(400, 800));

    serveTasks();
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Could not load the board'), findsNothing);
  });

  testWidgets('a failed refresh keeps the board and offers a retry', (
    tester,
  ) async {
    serveTasks();
    await pumpBoard(tester, size: const Size(1400, 900));
    expect(find.text(notice), findsNothing);

    server.on('GET', '/api/plugins/kanban/board', {'detail': 'x'}, status: 500);
    await tester.tap(find.tooltip('Refresh'));
    await tester.pumpAndSettle();

    expect(find.text(notice), findsOneWidget);
    expect(find.text('Migrate webhooks'), findsOneWidget);

    serveTasks();
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text(notice), findsNothing);
    expect(find.text('Migrate webhooks'), findsOneWidget);
  });

  testWidgets('a failed pull-to-refresh on a phone shows the notice', (
    tester,
  ) async {
    serveTasks();
    await pumpBoard(tester, size: const Size(400, 800));

    server.on('GET', '/api/plugins/kanban/board', {'detail': 'x'}, status: 500);
    await tester.fling(
      find.text('Migrate webhooks'),
      const Offset(0, 400),
      1000,
    );
    await tester.pumpAndSettle();

    expect(find.text(notice), findsOneWidget);
    expect(find.text('Migrate webhooks'), findsOneWidget);
  });

  testWidgets('a wide screen has a refresh button that refetches', (
    tester,
  ) async {
    serveTasks();
    await pumpBoard(tester, size: const Size(1400, 900));
    final before = server.requestsTo('GET', '/api/plugins/kanban/board').length;

    await tester.tap(find.tooltip('Refresh'));
    await tester.pumpAndSettle();

    expect(
      server.requestsTo('GET', '/api/plugins/kanban/board').length,
      before + 1,
    );
  });

  testWidgets('a phone has no refresh button, only pull-to-refresh', (
    tester,
  ) async {
    serveTasks();
    await pumpBoard(tester, size: const Size(400, 800));

    expect(find.tooltip('Refresh'), findsNothing);
  });

  testWidgets('tapping a card opens its detail', (tester) async {
    serveTasks();
    server.on(
      'GET',
      '/api/plugins/kanban/tasks/t_run',
      kanbanTaskDetailBody(
        kanbanTaskRow(id: 't_run', title: 'Migrate webhooks', status: 'running')
          ..['body'] = 'Details here',
      ),
    );
    await pumpBoard(tester, size: const Size(400, 800));

    await tester.tap(find.text('Migrate webhooks'));
    await tester.pumpAndSettle();

    expect(find.text('Details here'), findsOneWidget);
  });

  testWidgets('a long press opens the card menu instead of selecting', (
    tester,
  ) async {
    serveTasks();
    server.on(
      'GET',
      '/api/plugins/kanban/tasks/t_run',
      kanbanTaskDetailBody(
        kanbanTaskRow(
          id: 't_run',
          title: 'Migrate webhooks',
          status: 'running',
        ),
      ),
    );
    await pumpBoard(tester, size: const Size(400, 800));

    await tester.longPress(find.text('Migrate webhooks'));
    await tester.pumpAndSettle();

    expect(find.text('Open'), findsOneWidget);
    expect(find.text('1 selected'), findsNothing);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(
      server.requestsTo('GET', '/api/plugins/kanban/tasks/t_run'),
      isNotEmpty,
    );
  });

  testWidgets('a card menu completes the task with a result', (tester) async {
    serveTasks();
    server.on('PATCH', '/api/plugins/kanban/tasks/t_todo', {'ok': true});
    await pumpBoard(
      tester,
      size: const Size(1400, 900),
      platform: TargetPlatform.macOS,
    );

    await tester.tap(find.text('Write docs'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Complete'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).last, 'Shipped it');
    await tester.tap(find.widgetWithText(AppDialogAction, 'Complete'));
    await tester.pumpAndSettle();

    expect(
      jsonBody(
        server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t_todo').single,
      ),
      allOf(
        containsPair('status', 'done'),
        containsPair('result', 'Shipped it'),
      ),
    );
  });

  testWidgets('a card menu completes the task without a result', (
    tester,
  ) async {
    serveTasks();
    server.on('PATCH', '/api/plugins/kanban/tasks/t_todo', {'ok': true});
    await pumpBoard(
      tester,
      size: const Size(1400, 900),
      platform: TargetPlatform.macOS,
    );

    await tester.tap(find.text('Write docs'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Complete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AppDialogAction, 'Complete'));
    await tester.pumpAndSettle();

    final body = jsonBody(
      server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t_todo').single,
    ) as Map;
    expect(body['status'], 'done');
    expect(body.containsKey('result'), isFalse);
    expect(body.containsKey('block_reason'), isFalse);
  });

  testWidgets('a card menu moves the task to the picked status', (
    tester,
  ) async {
    serveTasks();
    server.on('PATCH', '/api/plugins/kanban/tasks/t_todo', {'ok': true});
    await pumpBoard(
      tester,
      size: const Size(1400, 900),
      platform: TargetPlatform.macOS,
    );

    await tester.tap(find.text('Write docs'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();

    expect(
      jsonBody(
        server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t_todo').single,
      ),
      containsPair('status', 'review'),
    );
  });

  testWidgets('a card menu changes the priority', (tester) async {
    serveTasks();
    server.on('PATCH', '/api/plugins/kanban/tasks/t_todo', {'ok': true});
    await pumpBoard(
      tester,
      size: const Size(1400, 900),
      platform: TargetPlatform.macOS,
    );

    await tester.tap(find.text('Write docs'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Priority'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('P1'));
    await tester.pumpAndSettle();

    expect(
      jsonBody(
        server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t_todo').single,
      ),
      containsPair('priority', 1),
    );
  });

  testWidgets('a card menu takes a typed model when the server lists none', (
    tester,
  ) async {
    serveTasks();
    server
      ..on('GET', '/api/plugins/kanban/model-options', {'providers': []})
      ..on('PATCH', '/api/plugins/kanban/tasks/t_todo', {'ok': true});
    await pumpBoard(
      tester,
      size: const Size(1400, 900),
      platform: TargetPlatform.macOS,
    );

    await tester.tap(find.text('Write docs'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Model'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).last, 'gpt-x');
    await tester.tap(find.widgetWithText(AppDialogAction, 'Save'));
    await tester.pumpAndSettle();

    expect(
      jsonBody(
        server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t_todo').single,
      ),
      containsPair('model_override', 'gpt-x'),
    );
  });

  testWidgets('a card menu write reloads or closes the open Mac inspector', (
    tester,
  ) async {
    serveTasks();
    server
      ..on(
        'GET',
        '/api/plugins/kanban/tasks/t_todo',
        kanbanTaskDetailBody(
          kanbanTaskRow(id: 't_todo', title: 'Write docs', status: 'todo'),
        ),
      )
      ..on('PATCH', '/api/plugins/kanban/tasks/t_todo', {'ok': true})
      ..on('POST', '/api/plugins/kanban/tasks/bulk', {
        'results': [
          {'id': 't_todo', 'ok': true},
        ],
      });
    await pumpBoard(
      tester,
      size: const Size(1400, 900),
      platform: TargetPlatform.macOS,
    );

    final card = find.descendant(
      of: find.byType(KanbanCard),
      matching: find.text('Write docs'),
    );
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(
      server.requestsTo('GET', '/api/plugins/kanban/tasks/t_todo'),
      hasLength(1),
    );

    await tester.tap(card, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Priority').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('P1'));
    await tester.pumpAndSettle();

    expect(
      server.requestsTo('GET', '/api/plugins/kanban/tasks/t_todo'),
      hasLength(2),
    );

    await tester.tap(card, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to…').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();

    expect(
      server.requestsTo('GET', '/api/plugins/kanban/tasks/t_todo'),
      hasLength(3),
    );

    await tester.tap(card, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archive').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AppDialogAction, 'Archive'));
    await tester.pumpAndSettle();

    expect(find.text('No task selected'), findsOneWidget);
  });

  testWidgets(
    'a card menu assigns the task, and the current one sends nothing',
    (tester) async {
      serveTasks();
      server.on('PATCH', '/api/plugins/kanban/tasks/t_todo', {'ok': true});
      await pumpBoard(
        tester,
        size: const Size(1400, 900),
        platform: TargetPlatform.macOS,
      );
      final card = find.descendant(
        of: find.byType(KanbanCard),
        matching: find.text('Write docs'),
      );

      Future<void> openAssign() async {
        await tester.tap(card, buttons: kSecondaryButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Assign to'));
        await tester.pumpAndSettle();
      }

      await openAssign();
      await tester.tap(
        find.descendant(
          of: find.byType(GroupedDialog),
          matching: find.text('Nobody'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t_todo'),
        isEmpty,
      );

      await openAssign();
      await tester.tap(
        find.descendant(
          of: find.byType(GroupedDialog),
          matching: find.text('coder'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        jsonBody(
          server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t_todo').single,
        ),
        containsPair('assignee', 'coder'),
      );
    },
  );

  testWidgets('a card menu blocks the task with its reason', (tester) async {
    serveTasks();
    server.on('PATCH', '/api/plugins/kanban/tasks/t_todo', {'ok': true});
    await pumpBoard(
      tester,
      size: const Size(1400, 900),
      platform: TargetPlatform.macOS,
    );

    await tester.tap(
      find.descendant(
        of: find.byType(KanbanCard),
        matching: find.text('Write docs'),
      ),
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Block'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).last, 'Waiting on design');
    await tester.tap(find.widgetWithText(AppDialogAction, 'Block'));
    await tester.pumpAndSettle();

    expect(
      jsonBody(
        server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t_todo').single,
      ),
      allOf(
        containsPair('status', 'blocked'),
        containsPair('block_reason', 'Waiting on design'),
      ),
    );
  });

  testWidgets('a card menu archives the task after its confirmation', (
    tester,
  ) async {
    serveTasks();
    server.on('POST', '/api/plugins/kanban/tasks/bulk', {
      'results': [
        {'id': 't_todo', 'ok': true},
      ],
    });
    await pumpBoard(
      tester,
      size: const Size(1400, 900),
      platform: TargetPlatform.macOS,
    );

    await tester.tap(
      find.descendant(
        of: find.byType(KanbanCard),
        matching: find.text('Write docs'),
      ),
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AppDialogAction, 'Archive'));
    await tester.pumpAndSettle();

    expect(
      jsonBody(
        server.requestsTo('POST', '/api/plugins/kanban/tasks/bulk').single,
      ),
      allOf(containsPair('ids', ['t_todo']), containsPair('archive', true)),
    );
  });

  testWidgets('a card menu asks before deleting, and a cancel sends nothing', (
    tester,
  ) async {
    serveTasks();
    server.on('DELETE', '/api/plugins/kanban/tasks/t_todo', {'ok': true});
    await pumpBoard(
      tester,
      size: const Size(1400, 900),
      platform: TargetPlatform.macOS,
    );

    Future<void> openDelete() async {
      await tester.tap(find.text('Write docs'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
    }

    await openDelete();
    expect(find.text('Delete this task for good?'), findsOneWidget);
    await tester.tap(find.widgetWithText(AppDialogAction, 'Cancel'));
    await tester.pumpAndSettle();
    expect(
      server.requestsTo('DELETE', '/api/plugins/kanban/tasks/t_todo'),
      isEmpty,
    );

    await openDelete();
    await tester.tap(find.widgetWithText(AppDialogAction, 'Delete'));
    await tester.pumpAndSettle();
    expect(
      server.requestsTo('DELETE', '/api/plugins/kanban/tasks/t_todo'),
      hasLength(1),
    );
  });

  testWidgets('a card menu selects the task', (tester) async {
    serveTasks();
    await pumpBoard(
      tester,
      size: const Size(1400, 900),
      platform: TargetPlatform.macOS,
    );

    await tester.tap(find.text('Write docs'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
  });

  testWidgets('Copy ID says the id is on the clipboard', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    serveTasks();
    await pumpBoard(
      tester,
      size: const Size(1400, 900),
      platform: TargetPlatform.macOS,
    );

    await tester.tap(find.text('Write docs'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy ID'));
    await tester.pumpAndSettle();

    expect(copied, ['t_todo']);
    expect(find.text('Task ID copied'), findsOneWidget);
  });

  testWidgets('dragging a card to another column moves it', (tester) async {
    serveTasks();
    server.on('PATCH', '/api/plugins/kanban/tasks/t_todo', {'ok': true});
    await pumpBoard(tester, size: const Size(1600, 900));

    final from = tester.getCenter(find.text('Write docs'));
    final to = tester.getCenter(find.text('Blocked  0'));
    final gesture = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveTo(to);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      jsonBody(
        server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t_todo').single,
      ),
      containsPair('status', 'blocked'),
    );
  });

  // The pointer decides how a card is dragged, whatever the platform.
  for (final platform in [TargetPlatform.android, TargetPlatform.macOS]) {
    Future<int> dragWithoutHolding(
      WidgetTester tester,
      PointerDeviceKind kind,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        serveTasks();
        server.on('PATCH', '/api/plugins/kanban/tasks/t_todo', {'ok': true});
        // Wide enough that a Mac's inspector leaves Blocked in view.
        await pumpBoard(tester, size: const Size(2000, 900));

        final gesture = await tester.startGesture(
          tester.getCenter(find.text('Write docs')),
          kind: kind,
        );
        await gesture.moveTo(tester.getCenter(find.text('Blocked  0')));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
        return server
            .requestsTo('PATCH', '/api/plugins/kanban/tasks/t_todo')
            .length;
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }

    testWidgets('a mouse drags a card at once on $platform', (tester) async {
      expect(await dragWithoutHolding(tester, PointerDeviceKind.mouse), 1);
    });

    testWidgets(
      'a finger does not drag a card without its handle on $platform',
      (tester) async {
        expect(await dragWithoutHolding(tester, PointerDeviceKind.touch), 0);
      },
    );
  }

  testWidgets(
    'a Windows touch board drags by its handle and long-presses its menu',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        serveTasks();
        server.on('PATCH', '/api/plugins/kanban/tasks/t_todo', {'ok': true});
        await pumpBoard(tester, size: const Size(1600, 900));

        final card = find.ancestor(
          of: find.text('Write docs'),
          matching: find.byType(KanbanCard),
        );
        final handle = find.descendant(
          of: card,
          matching: find.byIcon(Icons.drag_indicator),
        );
        expect(handle, findsOneWidget);

        final gesture = await tester.startGesture(tester.getCenter(handle));
        await gesture.moveTo(tester.getCenter(find.text('Blocked  0')));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();

        expect(
          jsonBody(
            server
                .requestsTo('PATCH', '/api/plugins/kanban/tasks/t_todo')
                .single,
          ),
          containsPair('status', 'blocked'),
        );

        await tester.longPress(card);
        await tester.pumpAndSettle();
        expect(find.text('Open'), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets('a touch board drags a card by its handle', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      serveTasks();
      server.on('PATCH', '/api/plugins/kanban/tasks/t_todo', {'ok': true});
      await pumpBoard(tester, size: const Size(1600, 900));

      final handle = find.descendant(
        of: find.ancestor(
          of: find.text('Write docs'),
          matching: find.byType(KanbanCard),
        ),
        matching: find.byIcon(Icons.drag_indicator),
      );
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await gesture.moveTo(tester.getCenter(find.text('Blocked  0')));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(
        jsonBody(
          server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t_todo').single,
        ),
        containsPair('status', 'blocked'),
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('a phone drags a card by its handle onto a status', (
    tester,
  ) async {
    serveTasks();
    server.on('PATCH', '/api/plugins/kanban/tasks/t_run', {'ok': true});
    await pumpBoard(tester, size: const Size(400, 800));
    expect(find.widgetWithText(Chip, 'Blocked'), findsNothing);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.drag_indicator)),
    );
    await gesture.moveBy(const Offset(0, 40));
    await tester.pump();
    await gesture.moveTo(
      tester.getCenter(find.widgetWithText(Chip, 'Blocked')),
    );
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      jsonBody(
        server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t_run').single,
      ),
      containsPair('status', 'blocked'),
    );
    expect(find.widgetWithText(Chip, 'Blocked'), findsNothing);
  });

  testWidgets('a dropped card is in its new column before the server answers', (
    tester,
  ) async {
    serveTasks();
    server.on('PATCH', '/api/plugins/kanban/tasks/t_todo', {'ok': true});
    await pumpBoard(tester, size: const Size(1600, 900));
    final from = tester.getCenter(find.text('Write docs'));
    final to = tester.getCenter(find.text('Blocked  0'));

    final gesture = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveTo(to);
    await tester.pump();
    await gesture.up();
    // One frame: the PATCH and the refetch have not come back yet.
    await tester.pump();

    expect(find.text('Blocked  1'), findsOneWidget);
    expect(find.text('Todo  0'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('a card another client moved arrives with an animation', (
    tester,
  ) async {
    serveTasks();
    final socket = StreamChannelController<String>();
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthController>(
        create: (_) => AuthController(),
        child: MaterialApp(
          theme: buildHermesLightTheme(),
          home: KanbanScreen(
            repository: KanbanRepository(server.client()),
            connect: ({required since, board}) async => socket.foreign,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Blocked  0'), findsOneWidget);

    server.on(
      'GET',
      '/api/plugins/kanban/board',
      kanbanBoardBody([
        kanbanTaskRow(id: 't_todo', title: 'Write docs', status: 'blocked'),
      ]),
    );
    socket.local.sink.add(
      '{"cursor": 1, "events": [{"id": 1, "task_id": "t_todo", "kind": "blocked"}]}',
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Blocked  1'), findsOneWidget);
    final size = tester.widget<SizeTransition>(
      find.ancestor(
        of: find.text('Write docs'),
        matching: find.byType(SizeTransition),
      ),
    );
    expect(size.sizeFactor.value, inInclusiveRange(0.01, 0.99));

    await tester.pumpAndSettle();
    expect(find.text('Write docs'), findsOneWidget);
  });

  testWidgets('only running cards show a progress bar', (tester) async {
    serveTasks();
    await pumpBoard(tester, size: const Size(1600, 900));

    final bars = tester.widgetList<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );

    expect(bars, hasLength(1));
    expect(bars.single.value, closeTo(0.4, 1e-9));
  });

  testWidgets('a running card without children shows a moving bar', (
    tester,
  ) async {
    server.on(
      'GET',
      '/api/plugins/kanban/board',
      kanbanBoardBody([
        kanbanTaskRow(id: 't_a', title: 'Alpha', status: 'running'),
      ]),
    );
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthController>(
        create: (_) => AuthController(),
        child: MaterialApp(
          theme: buildHermesLightTheme(),
          home: KanbanScreen(
            repository: KanbanRepository(server.client()),
            connect: ({required since, board}) async =>
                StreamChannelController<String>().foreign,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      isNull,
    );
    // The bar never settles; take the board down before the test ends.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('wide columns offer adding a card except where the workflow '
      'owns it', (tester) async {
    serveTasks();
    await pumpBoard(tester, size: const Size(2400, 900));

    for (final status in ['triage', 'todo', 'ready', 'blocked', 'done']) {
      expect(
        find.byKey(Key('kanban-add-$status')),
        findsOneWidget,
        reason: status,
      );
    }
    for (final status in ['scheduled', 'running', 'review']) {
      expect(
        find.byKey(Key('kanban-add-$status')),
        findsNothing,
        reason: status,
      );
    }
  });

  testWidgets('the column add opens the form in that column and lands the '
      'card there', (tester) async {
    serveTasks();
    server
      ..on('POST', '/api/plugins/kanban/tasks', {
        'task': {'id': 't9', 'status': 'ready'},
      })
      ..on('PATCH', '/api/plugins/kanban/tasks/t9', {'ok': true});
    await pumpBoard(tester, size: const Size(1200, 900));

    await tester.tap(find.byKey(const Key('kanban-add-todo')));
    await tester.pumpAndSettle();
    expect(find.text('New task in Todo'), findsOneWidget);
    expect(find.text('Start as'), findsNothing);

    await tester.enterText(
      find.widgetWithText(TextField, 'Title'),
      'Draft the changelog',
    );
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(
      jsonBody(server.requestsTo('POST', '/api/plugins/kanban/tasks').single),
      allOf(
        containsPair('title', 'Draft the changelog'),
        containsPair('triage', false),
      ),
    );
    expect(
      jsonBody(
        server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t9').single,
      ),
      containsPair('status', 'todo'),
    );
  });

  testWidgets('the add row under a column creates a card in that column', (
    tester,
  ) async {
    serveTasks();
    server
      ..on('POST', '/api/plugins/kanban/tasks', {
        'task': {'id': 't9', 'status': 'ready'},
      })
      ..on('PATCH', '/api/plugins/kanban/tasks/t9', {'ok': true});
    await pumpBoard(tester, size: const Size(1200, 900));

    final row = find.byKey(const Key('kanban-quick-add-todo'));
    final field = find.descendant(of: row, matching: find.byType(TextField));
    await tester.enterText(field, 'Update the docs');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(
      jsonBody(server.requestsTo('POST', '/api/plugins/kanban/tasks').single),
      allOf(
        containsPair('title', 'Update the docs'),
        containsPair('triage', false),
        containsPair('workspace_kind', 'scratch'),
      ),
    );
    expect(
      jsonBody(
        server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t9').single,
      ),
      containsPair('status', 'todo'),
    );
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
  });

  testWidgets('a refused add keeps the title and says why', (tester) async {
    serveTasks();
    server.on('POST', '/api/plugins/kanban/tasks', {
      'detail': 'title too long',
    }, status: 400);
    await pumpBoard(tester, size: const Size(1200, 900));

    final row = find.byKey(const Key('kanban-quick-add-todo'));
    final field = find.descendant(of: row, matching: find.byType(TextField));
    await tester.enterText(field, 'Update the docs');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.text('title too long'), findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, 'Update the docs');
  });

  testWidgets('a phone offers the add row for the shown status only', (
    tester,
  ) async {
    serveTasks();
    await pumpBoard(tester, size: const Size(400, 800));

    expect(find.byKey(const Key('kanban-quick-add-running')), findsNothing);

    await tester.ensureVisible(find.text('Todo 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Todo 1'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('kanban-quick-add-todo')), findsOneWidget);
  });

  testWidgets('the form starts from the board’s workspace default', (
    tester,
  ) async {
    serveTasks();
    server
      ..on(
        'GET',
        '/api/plugins/kanban/boards',
        kanbanBoardsBody(
          [(slug: 'default', name: 'Default', total: 2, current: true)],
          workspaceDefaults: {
            'default': (kind: 'worktree', workdir: '/srv/app'),
          },
        ),
      )
      ..on('GET', '/api/plugins/kanban/assignees', {'assignees': []});
    await pumpBoard(tester, size: const Size(400, 2000));

    await tester.tap(find.text('New task'));
    await tester.pumpAndSettle();

    expect(find.text('Git worktree'), findsOneWidget);
    expect(find.text('The board’s folder is /srv/app.'), findsOneWidget);
  });

  testWidgets('New task opens the create form', (tester) async {
    serveTasks();
    server.on('GET', '/api/plugins/kanban/assignees', {'assignees': []});
    await pumpBoard(tester, size: const Size(400, 800));

    await tester.tap(find.text('New task'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextField, 'Title'), findsOneWidget);
  });

  testWidgets('a card’s menu selects it and archives the selection', (
    tester,
  ) async {
    serveTasks();
    server.on('POST', '/api/plugins/kanban/tasks/bulk', {
      'results': [
        {'id': 't_run', 'ok': true},
      ],
    });
    await pumpBoard(tester, size: const Size(400, 800));

    await selectCard(tester, 'Migrate webhooks');
    expect(find.text('1 selected'), findsOneWidget);
    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Archive'));
    await tester.pumpAndSettle();

    final body = jsonBody(
      server.requestsTo('POST', '/api/plugins/kanban/tasks/bulk').single,
    ) as Map;
    expect(body['ids'], ['t_run']);
    expect(body['archive'], true);
    expect(find.text('1 selected'), findsNothing);
  });

  testWidgets('sets or clears the effort of the selected tasks', (
    tester,
  ) async {
    serveTasks();
    server.on('POST', '/api/plugins/kanban/tasks/bulk', {'results': []});
    await pumpBoard(tester, size: const Size(400, 800));

    Future<void> pickEffort(String label) async {
      await selectCard(tester, 'Migrate webhooks');
      await tester.tap(find.text('Effort'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await pickEffort('Extra High');
    await pickEffort('Profile default');

    final bodies = [
      for (final r in server.requestsTo(
        'POST',
        '/api/plugins/kanban/tasks/bulk',
      ))
        jsonBody(r) as Map,
    ];
    expect(bodies[0]['ids'], ['t_run']);
    expect(bodies[0]['reasoning_effort'], 'xhigh');
    expect(bodies[1]['clear_reasoning_effort'], true);
    expect(bodies[1].containsKey('reasoning_effort'), isFalse);
  });

  testWidgets('tapping cards in selection mode picks them instead of opening', (
    tester,
  ) async {
    serveTasks();
    await pumpBoard(tester, size: const Size(1400, 900));

    await tester.tap(find.byType(PopupMenuButton<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select tasks'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Migrate webhooks'));
    await tester.tap(find.text('Write docs'));
    await tester.pumpAndSettle();

    expect(find.text('2 selected'), findsOneWidget);
    expect(
      server.requestsTo('GET', '/api/plugins/kanban/tasks/t_run'),
      isEmpty,
    );
  });

  testWidgets('tells which tasks a bulk change could not apply to', (
    tester,
  ) async {
    serveTasks();
    server.on('POST', '/api/plugins/kanban/tasks/bulk', {
      'results': [
        {'id': 't_run', 'ok': false, 'error': 'archive refused'},
      ],
    });
    await pumpBoard(tester, size: const Size(400, 800));

    await selectCard(tester, 'Migrate webhooks');
    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Archive'));
    await tester.pumpAndSettle();

    expect(find.textContaining('archive refused'), findsOneWidget);
  });

  testWidgets('runs the dispatcher from the menu', (tester) async {
    serveTasks();
    server.on('POST', '/api/plugins/kanban/dispatch', {'spawned': []});
    await pumpBoard(tester, size: const Size(400, 800));

    await tester.tap(find.byType(PopupMenuButton<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Run dispatcher now'));
    await tester.pumpAndSettle();

    expect(
      server.requestsTo('POST', '/api/plugins/kanban/dispatch'),
      hasLength(1),
    );
    expect(find.text('Dispatcher nudged'), findsOneWidget);
  });

  testWidgets('edits the orchestration settings from the menu', (tester) async {
    serveTasks();
    server
      ..on('GET', '/api/plugins/kanban/orchestration', {
        'orchestrator_profile': '',
        'default_assignee': '',
        'auto_decompose': true,
        'auto_promote_children': true,
        'active_profile': 'default',
      })
      ..on('GET', '/api/plugins/kanban/assignees', {
        'assignees': ['coder'],
      })
      ..on('PUT', '/api/plugins/kanban/orchestration', {
        'auto_decompose': false,
        'active_profile': 'default',
      });
    await pumpBoard(tester, size: const Size(400, 800));

    await tester.tap(find.byType(PopupMenuButton<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Orchestration…'));
    await tester.pumpAndSettle();
    expect(find.byType(GroupedDialog), findsOneWidget);
    await tester.tap(find.text('Auto-decompose triage tasks'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final body = jsonBody(
      server.requestsTo('PUT', '/api/plugins/kanban/orchestration').single,
    ) as Map;
    expect(body['auto_decompose'], false);
    expect(body.keys, isNot(contains('auto_promote_children')));
    expect(body.keys, isNot(contains('orchestrator_profile')));
  });

  testWidgets('keeps the tasks a bulk change refused selected for a retry', (
    tester,
  ) async {
    server.on(
      'GET',
      '/api/plugins/kanban/board',
      kanbanBoardBody([
        kanbanTaskRow(
          id: 't_a',
          title: 'Alpha',
          status: 'running',
          progress: {'done': 1, 'total': 2},
        ),
        kanbanTaskRow(
          id: 't_b',
          title: 'Beta',
          status: 'running',
          progress: {'done': 1, 'total': 2},
        ),
      ]),
    );
    server.on('POST', '/api/plugins/kanban/tasks/bulk', {
      'results': [
        {'id': 't_a', 'ok': true},
        {'id': 't_b', 'ok': false, 'error': 'archive refused'},
      ],
    });
    await pumpBoard(tester, size: const Size(400, 800));

    await selectCard(tester, 'Alpha');
    await tester.tap(find.text('Beta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Archive'));
    await tester.pumpAndSettle();

    expect(find.text('1 selected'), findsOneWidget);
  });

  testWidgets('a phone scrolls the selected status chip into view', (
    tester,
  ) async {
    serveTasks();
    await pumpBoard(tester, size: const Size(400, 800));

    final chip = tester.getRect(find.text('Running 1'));

    expect(chip.left, greaterThanOrEqualTo(0));
    expect(chip.right, lessThanOrEqualTo(400));
  });

  testWidgets('a refusal that names no task keeps the whole selection', (
    tester,
  ) async {
    serveTasks();
    server.on('POST', '/api/plugins/kanban/tasks/bulk', {
      'results': [
        {'ok': false, 'error': 'archive refused'},
      ],
    });
    await pumpBoard(tester, size: const Size(400, 800));

    await selectCard(tester, 'Migrate webhooks');
    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Archive'));
    await tester.pumpAndSettle();

    expect(find.text('1 selected'), findsOneWidget);
  });

  testWidgets('opens the active workers from the menu', (tester) async {
    serveTasks();
    server.on('GET', '/api/plugins/kanban/workers/active', {'workers': []});
    await pumpBoard(tester, size: const Size(400, 800));

    await tester.tap(find.byType(PopupMenuButton<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Active workers…'));
    await tester.pumpAndSettle();

    expect(find.text('No workers are running'), findsOneWidget);
  });

  testWidgets('screen readers get Cancel selection by name', (tester) async {
    final handle = tester.ensureSemantics();
    serveTasks();
    await pumpBoard(tester, size: const Size(400, 800));
    await selectCard(tester, 'Migrate webhooks');

    expect(
      tester.getSemantics(find.byIcon(Icons.close)),
      namedButton('Cancel selection'),
    );
    handle.dispose();
  });

  testWidgets('selection mode clears the window controls of a Mac window', (
    tester,
  ) async {
    serveTasks();
    await pumpBoard(
      tester,
      size: const Size(400, 800),
      windowControlsInset: 78,
    );
    await selectCard(tester, 'Migrate webhooks');

    expect(tester.getTopLeft(find.byIcon(Icons.close)).dx, greaterThan(78));
  });
}
