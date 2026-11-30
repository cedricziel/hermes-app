import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/widgets/grouped_form.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_task_choice_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/widgets/grouped_dialog.dart';

import 'package:hermes_app/src/kanban/kanban_files.dart';
import 'package:hermes_app/src/kanban/kanban_repository.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_task_panel.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';

import 'support/fake_hermes_server.dart';
import 'support/fake_kanban_files.dart';
import 'support/kanban_fixtures.dart';
import 'support/test_localizations.dart';
import 'support/tooltip_finder.dart';

void main() {
  late FakeHermesServer server;
  late int changes;

  setUp(() {
    server = FakeHermesServer()
      ..on(
        'GET',
        '/api/plugins/kanban/tasks/t1',
        kanbanTaskDetailBody(
          kanbanTaskRow(
            id: 't1',
            title: 'Migrate webhooks',
            status: 'running',
            assignee: 'coder',
            priority: 2,
          )..['body'] = 'Move to v2 signing',
          comments: [
            {
              'author': 'coder',
              'body': 'Endpoint 1 done',
              'created_at': 1780000000,
            },
          ],
          parents: ['t0'],
        ),
      )
      ..on('GET', '/api/plugins/kanban/assignees', {
        'assignees': ['coder', 'writer'],
      })
      ..on('PATCH', '/api/plugins/kanban/tasks/t1', {'ok': true})
      ..on('POST', '/api/plugins/kanban/tasks/t1/comments', {'ok': true});
    changes = 0;
  });

  Future<void> pumpPanel(
    WidgetTester tester, {
    VoidCallback? onClose,
    Locale? locale,
  }) async {
    tester.view.physicalSize = const Size(500, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHermesLightTheme(),
        locale: locale,
        localizationsDelegates: locale == null
            ? null
            : kTestLocalizationsDelegates,
        supportedLocales: locale == null
            ? const [Locale('en', 'US')]
            : AppLocalizations.supportedLocales,
        home: Scaffold(
          body: KanbanTaskPanel(
            repository: KanbanRepository(server.client()),
            taskId: 't1',
            board: 'ops',
            onChanged: () => changes++,
            onClose: onClose,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the header copies the task id', (tester) async {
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
    await pumpPanel(tester);

    await tester.tap(find.tooltip('Copy ID'));
    await tester.pumpAndSettle();

    expect(copied, ['t1']);
    expect(find.text('Task ID copied'), findsOneWidget);
  });

  testWidgets('the copied task id notice is German', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpPanel(tester, locale: const Locale('de'));

    await tester.tap(find.tooltip('ID kopieren'));
    await tester.pumpAndSettle();

    expect(find.text('Aufgaben-ID kopiert'), findsOneWidget);
    expect(find.text('Task-ID kopiert'), findsNothing);
  });

  testWidgets('grouped task editing preserves trimmed title and body', (
    tester,
  ) async {
    await pumpPanel(tester);
    await tester.tap(find.tooltip('Edit'));
    await tester.pumpAndSettle();
    expect(find.byType(GroupedDialog), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Title'),
      ' Updated task ',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Description'),
      ' Updated description ',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final body = jsonBody(
      server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t1').single,
    ) as Map;
    expect(body['title'], 'Updated task');
    expect(body['body'], 'Updated description');
  });

  testWidgets('a panel that is not a route hands closing back on delete', (
    tester,
  ) async {
    server.on('DELETE', '/api/plugins/kanban/tasks/t1', {'ok': true});
    var closed = 0;
    await pumpPanel(tester, onClose: () => closed++);

    await tester.scrollUntilVisible(
      find.text('Delete'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(closed, 1);
    expect(find.byType(KanbanTaskPanel), findsOneWidget);
  });

  testWidgets('shows the task, its description, links and comments', (
    tester,
  ) async {
    await pumpPanel(tester);

    expect(find.text('Migrate webhooks'), findsOneWidget);
    expect(find.text('Move to v2 signing'), findsOneWidget);
    expect(find.text('coder'), findsWidgets);
    expect(find.text('t0'), findsOneWidget);
    expect(find.textContaining('Endpoint 1 done'), findsOneWidget);
    expect(
      server
          .requestsTo('GET', '/api/plugins/kanban/tasks/t1')
          .single
          .queryParameters['board'],
      'ops',
    );
  });

  testWidgets('blocking asks why and tells the board', (tester) async {
    await pumpPanel(tester);

    await tester.tap(find.text('Block'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Waiting on design');
    await tester.tap(find.widgetWithText(FilledButton, 'Block'));
    await tester.pumpAndSettle();

    final body = jsonBody(
      server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t1').single,
    );
    expect(body, containsPair('status', 'blocked'));
    expect(body, containsPair('block_reason', 'Waiting on design'));
    expect(changes, 1);
  });

  testWidgets('says why when the plugin refuses a move', (tester) async {
    server.on('PATCH', '/api/plugins/kanban/tasks/t1', {
      'detail': 'Cannot move to ready: parent open',
    }, status: 409);
    await pumpPanel(tester);

    await tester.tap(find.text('Move to…'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Ready'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cannot move to ready: parent open'), findsOneWidget);
    expect(changes, 0);
  });

  testWidgets('a slow reload does not replace a newer one', (tester) async {
    await pumpPanel(tester);
    final gate = Completer<FakeResponse>();
    var loads = 0;
    server.onRequest('GET', '/api/plugins/kanban/tasks/t1', (_) {
      loads++;
      FakeResponse detail(String title) => (
        status: 200,
        body: kanbanTaskDetailBody(kanbanTaskRow(id: 't1', title: title)),
      );
      return loads == 1 ? gate.future : detail('Newest title');
    });

    for (final text in ['one', 'two']) {
      await tester.enterText(
        find.widgetWithText(TextField, 'Add a comment…').first,
        text,
      );
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
    }
    gate.complete((
      status: 200,
      body: kanbanTaskDetailBody(kanbanTaskRow(id: 't1', title: 'Old title')),
    ));
    await tester.pumpAndSettle();

    expect(loads, 2);
    expect(find.text('Newest title'), findsOneWidget);
    expect(find.text('Old title'), findsNothing);
  });

  testWidgets('posts a comment and clears the box', (tester) async {
    await pumpPanel(tester);

    await tester.enterText(
      find.widgetWithText(TextField, 'Add a comment…').first,
      'Ship it',
    );
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();

    expect(
      jsonBody(
        server
            .requestsTo('POST', '/api/plugins/kanban/tasks/t1/comments')
            .single,
      ),
      containsPair('body', 'Ship it'),
    );
    expect(find.text('Ship it'), findsNothing);
  });

  testWidgets('reassigns from the picker', (tester) async {
    await pumpPanel(tester);

    await tester.tap(find.widgetWithText(GroupedValueRow, 'Assignee'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('writer'));
    await tester.pumpAndSettle();

    expect(
      jsonBody(
        server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t1').single,
      ),
      containsPair('assignee', 'writer'),
    );
  });

  testWidgets('the assign picker speaks German under a German locale', (
    tester,
  ) async {
    await pumpPanel(tester, locale: const Locale('de'));

    await tester.tap(find.widgetWithText(GroupedValueRow, 'Zuständig'));
    await tester.pumpAndSettle();

    final dialog = find.byType(KanbanTaskChoiceDialog<String>);
    expect(
      find.descendant(of: dialog, matching: find.text('Zuweisen an')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('Niemand')),
      findsOneWidget,
    );
    expect(find.text('Assign to'), findsNothing);
    expect(find.text('Nobody'), findsNothing);
  });

  testWidgets('the priority picker speaks German under a German locale', (
    tester,
  ) async {
    await pumpPanel(tester, locale: const Locale('de'));

    await tester.tap(find.widgetWithText(GroupedValueRow, 'Priorität'));
    await tester.pumpAndSettle();

    final dialog = find.byType(KanbanTaskChoiceDialog<int>);
    expect(
      find.descendant(of: dialog, matching: find.text('Priorität')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('Normal')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('P2')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('Priority')),
      findsNothing,
    );
  });

  testWidgets(
    'priority picker ignores the current value and sends a typed change',
    (tester) async {
      await pumpPanel(tester);
      Future<void> pick(String label) async {
        await tester.tap(find.widgetWithText(GroupedValueRow, 'Priority'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(KanbanTaskChoiceDialog<int>),
            matching: find.text(label),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pick('P2');
      expect(
        server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t1'),
        isEmpty,
      );
      await pick('P3');
      final body = jsonBody(
        server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t1').single,
      );
      expect(body, containsPair('priority', 3));
      expect(
        server
            .requestsTo('PATCH', '/api/plugins/kanban/tasks/t1')
            .single
            .queryParameters,
        containsPair('board', 'ops'),
      );
      expect(changes, 1);
    },
  );

  testWidgets('unlinks a dependency', (tester) async {
    server.on('DELETE', '/api/plugins/kanban/links', {'ok': true});
    await pumpPanel(tester);

    await tester.tap(find.tooltip('Remove dependency t0'));
    await tester.pumpAndSettle();

    expect(
      server
          .requestsTo('DELETE', '/api/plugins/kanban/links')
          .single
          .queryParameters,
      {'parent_id': 't0', 'child_id': 't1', 'board': 'ops'},
    );
  });

  void serveStatus(String status) => server.on(
    'GET',
    '/api/plugins/kanban/tasks/t1',
    kanbanTaskDetailBody(
      kanbanTaskRow(id: 't1', title: 'Rough idea', status: status),
    ),
  );

  testWidgets('triage tasks offer Decompose and say how many tasks came out', (
    tester,
  ) async {
    serveStatus('triage');
    server.on('POST', '/api/plugins/kanban/tasks/t1/decompose', {
      'ok': true,
      'child_ids': ['t2', 't3'],
    });
    await pumpPanel(tester);

    await tester.tap(find.text('Decompose'));
    await tester.pumpAndSettle();

    expect(find.text('Decomposed into 2 tasks'), findsOneWidget);
    expect(changes, 1);
  });

  for (final (action, endpoint, one, many) in [
    (
      'Decompose',
      'decompose',
      'Decomposed into 1 task',
      'Decomposed into 2 tasks',
    ),
    ('Specify', 'specify', 'Specified into 1 task', 'Specified into 2 tasks'),
  ]) {
    testWidgets('$action says 1 task for one child task', (tester) async {
      serveStatus('triage');
      server.on('POST', '/api/plugins/kanban/tasks/t1/$endpoint', {
        'ok': true,
        'child_ids': ['t2'],
      });
      await pumpPanel(tester);
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      expect(find.text(one), findsOneWidget);
      expect(find.text(many), findsNothing);
    });
  }

  testWidgets('shows why a triage helper declined and changes nothing', (
    tester,
  ) async {
    serveStatus('triage');
    server.on('POST', '/api/plugins/kanban/tasks/t1/specify', {
      'ok': false,
      'reason': 'No auxiliary model configured',
    });
    await pumpPanel(tester);

    await tester.tap(find.text('Specify'));
    await tester.pumpAndSettle();

    expect(find.text('No auxiliary model configured'), findsOneWidget);
    expect(changes, 0);
  });

  testWidgets('only triage tasks offer the triage helpers', (tester) async {
    await pumpPanel(tester);

    expect(find.text('Decompose'), findsNothing);
    expect(find.text('Specify'), findsNothing);
  });

  testWidgets('a running task can be reclaimed after confirming', (
    tester,
  ) async {
    server.on('POST', '/api/plugins/kanban/tasks/t1/reclaim', {'ok': true});
    await pumpPanel(tester);

    await tester.tap(find.text('Reclaim'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Reclaim'));
    await tester.pumpAndSettle();

    expect(
      server.requestsTo('POST', '/api/plugins/kanban/tasks/t1/reclaim'),
      hasLength(1),
    );
    expect(changes, 1);
  });

  void serveRich() => server
    ..on(
      'GET',
      '/api/plugins/kanban/tasks/t1',
      kanbanTaskDetailBody(
        kanbanTaskRow(id: 't1', title: 'Migrate webhooks', status: 'running')
          ..['diagnostics'] = [
            {
              'title': 'Worker stalled',
              'severity': 'error',
              'detail': 'No heartbeat for 10m',
            },
          ],
        runs: [
          {
            'id': 7,
            'status': 'running',
            'profile': 'coder',
            'started_at': 1780000000,
          },
        ],
        attachments: [
          {'id': 3, 'filename': 'spec.pdf', 'size': 2048},
        ],
      ),
    )
    ..on('POST', '/api/plugins/kanban/runs/7/terminate', {'ok': true})
    ..on('DELETE', '/api/plugins/kanban/attachments/3', {'ok': true})
    ..on('GET', '/api/plugins/kanban/tasks/t1/log', {
      'exists': true,
      'content': 'starting worker',
    });

  testWidgets('shows what needs attention and the attachments', (tester) async {
    serveRich();
    await pumpPanel(tester);

    expect(find.text('Worker stalled'), findsOneWidget);
    expect(find.text('No heartbeat for 10m'), findsOneWidget);
    expect(find.text('spec.pdf'), findsOneWidget);
    expect(find.text('2.0 KB'), findsOneWidget);
  });

  testWidgets('terminates the active run after confirming', (tester) async {
    serveRich();
    await pumpPanel(tester);

    await tester.ensureVisible(find.textContaining('Runs ('));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Runs ('));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Terminate'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Terminate'));
    await tester.pumpAndSettle();

    expect(
      server.requestsTo('POST', '/api/plugins/kanban/runs/7/terminate'),
      hasLength(1),
    );
    expect(changes, 1);
  });

  testWidgets('opens the worker log', (tester) async {
    serveRich();
    await pumpPanel(tester);

    await tester.ensureVisible(find.textContaining('Runs ('));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Runs ('));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Worker log'));
    await tester.pumpAndSettle();

    expect(find.text('starting worker'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('starting worker'), findsNothing);
  });

  testWidgets('removes an attachment after confirming', (tester) async {
    serveRich();
    await pumpPanel(tester);

    await tester.ensureVisible(find.tooltip('Remove attachment'));
    await tester.tap(find.tooltip('Remove attachment'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();

    expect(
      server.requestsTo('DELETE', '/api/plugins/kanban/attachments/3'),
      hasLength(1),
    );
  });

  testWidgets('deleting a task does not fetch it again', (tester) async {
    server.on('DELETE', '/api/plugins/kanban/tasks/t1', {'ok': true});
    await pumpPanel(tester);
    final loads = server
        .requestsTo('GET', '/api/plugins/kanban/tasks/t1')
        .length;

    await tester.scrollUntilVisible(
      find.text('Delete'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(
      server.requestsTo('DELETE', '/api/plugins/kanban/tasks/t1'),
      hasLength(1),
    );
    expect(
      server.requestsTo('GET', '/api/plugins/kanban/tasks/t1'),
      hasLength(loads),
    );
  });

  testWidgets(
    'offers no Terminate for a run left open on a task that is not running',
    (tester) async {
      server.on(
        'GET',
        '/api/plugins/kanban/tasks/t1',
        kanbanTaskDetailBody(
          kanbanTaskRow(id: 't1', title: 'Stalled', status: 'blocked'),
          runs: [
            {
              'id': 7,
              'status': 'crashed',
              'profile': 'coder',
              'started_at': 1780000000,
            },
          ],
        ),
      );
      await pumpPanel(tester);

      await tester.ensureVisible(find.textContaining('Runs ('));
      await tester.ensureVisible(find.textContaining('Runs ('));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Runs ('));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextButton, 'Terminate'), findsNothing);
    },
  );

  group('attachments', () {
    late FakeKanbanFiles files;

    Future<void> pumpWithFiles(WidgetTester tester) async {
      tester.view.physicalSize = const Size(500, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHermesLightTheme(),
          home: Scaffold(
            body: KanbanTaskPanel(
              repository: KanbanRepository(server.client()),
              files: files,
              taskId: 't1',
              board: 'ops',
              onChanged: () => changes++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    setUp(() {
      files = FakeKanbanFiles();
      server.on('POST', '/api/plugins/kanban/tasks/t1/attachments', {
        'attachment': {'id': 4},
      });
    });

    testWidgets('offers to attach a file even when there are none', (
      tester,
    ) async {
      await pumpWithFiles(tester);

      expect(find.text('Attach file'), findsOneWidget);
    });

    testWidgets('uploads the chosen file and tells the board', (tester) async {
      files.next = KanbanPickedFile(
        name: 'notes.txt',
        bytes: Uint8List.fromList([104, 105]),
      );
      await pumpWithFiles(tester);

      await tester.ensureVisible(find.text('Attach file'));
      await tester.tap(find.text('Attach file'));
      await tester.pumpAndSettle();

      final request = server
          .requestsTo('POST', '/api/plugins/kanban/tasks/t1/attachments')
          .single;
      expect(
        (request.data as FormData).files.single.value.filename,
        'notes.txt',
      );
      expect(changes, 1);
    });

    testWidgets('says so when the picker fails', (tester) async {
      files.pickError = const KanbanException(
        'notes.txt is over the 25 MB limit for attachments.',
      );
      await pumpWithFiles(tester);

      await tester.ensureVisible(find.text('Attach file'));
      await tester.tap(find.text('Attach file'));
      await tester.pumpAndSettle();

      expect(find.textContaining('over the 25 MB limit'), findsOneWidget);
      expect(
        server.requestsTo('POST', '/api/plugins/kanban/tasks/t1/attachments'),
        isEmpty,
      );
    });

    testWidgets(
      'a second tap while the dialog is open opens no second dialog',
      (tester) async {
        files.pickGate = Completer<void>();
        await pumpWithFiles(tester);

        await tester.ensureVisible(find.text('Attach file'));
        await tester.tap(find.text('Attach file'));
        await tester.pump();
        await tester.tap(find.text('Attach file'), warnIfMissed: false);
        await tester.pump();

        expect(files.pickCalls, 1);
        files.pickGate!.complete();
        await tester.pumpAndSettle();
      },
    );

    testWidgets('sends nothing when the user cancels the picker', (
      tester,
    ) async {
      await pumpWithFiles(tester);

      await tester.ensureVisible(find.text('Attach file'));
      await tester.tap(find.text('Attach file'));
      await tester.pumpAndSettle();

      expect(
        server.requestsTo('POST', '/api/plugins/kanban/tasks/t1/attachments'),
        isEmpty,
      );
      expect(changes, 0);
    });

    testWidgets('says why the plugin refused a file', (tester) async {
      server.on('POST', '/api/plugins/kanban/tasks/t1/attachments', {
        'detail': 'attachment exceeds 25 MB limit',
      }, status: 413);
      files.next = KanbanPickedFile(name: 'big.bin', bytes: Uint8List(1));
      await pumpWithFiles(tester);

      await tester.ensureVisible(find.text('Attach file'));
      await tester.tap(find.text('Attach file'));
      await tester.pumpAndSettle();

      expect(find.text('attachment exceeds 25 MB limit'), findsOneWidget);
      expect(changes, 0);
    });

    testWidgets('saves a downloaded attachment under its name', (tester) async {
      serveRich();
      final bytes = Uint8List.fromList([0, 255, 128, 7]);
      server.on('GET', '/api/plugins/kanban/attachments/3', bytes);
      await pumpWithFiles(tester);

      await tester.ensureVisible(find.tooltip('Save attachment'));
      await tester.tap(find.tooltip('Save attachment'));
      await tester.pumpAndSettle();

      expect(files.saved.single.name, 'spec.pdf');
      expect(files.saved.single.bytes, bytes);
      expect(find.text('Saved spec.pdf'), findsOneWidget);
    });

    testWidgets('says nothing when the user cancels the save', (tester) async {
      serveRich();
      server.on('GET', '/api/plugins/kanban/attachments/3', Uint8List(2));
      files.saves = false;
      await pumpWithFiles(tester);

      await tester.ensureVisible(find.tooltip('Save attachment'));
      await tester.tap(find.tooltip('Save attachment'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Saved'), findsNothing);
    });

    testWidgets('says why a download failed', (tester) async {
      serveRich();
      server.on('GET', '/api/plugins/kanban/attachments/3', {
        'detail': 'attachment file missing on disk',
      }, status: 404);
      await pumpWithFiles(tester);

      await tester.ensureVisible(find.tooltip('Save attachment'));
      await tester.tap(find.tooltip('Save attachment'));
      await tester.pumpAndSettle();

      expect(find.text('attachment file missing on disk'), findsOneWidget);
      expect(files.saved, isEmpty);
    });
  });

  group('estimates and notifications', () {
    testWidgets('sizes up the task on request', (tester) async {
      server.on('POST', '/api/plugins/kanban/tasks/t1/estimate', {
        'ok': true,
        'est_tokens': 80000,
        'complexity': 'L',
        'rationale': 'Broad and ambiguous.',
      });
      await pumpPanel(tester);

      await tester.tap(find.text('Estimate'));
      await tester.pumpAndSettle();

      expect(find.text('about 80k tokens · large'), findsOneWidget);
      expect(find.text('Broad and ambiguous.'), findsOneWidget);
    });

    testWidgets('shows why the helper could not estimate', (tester) async {
      server.on('POST', '/api/plugins/kanban/tasks/t1/estimate', {
        'ok': false,
        'reason': 'auxiliary client unavailable',
      });
      await pumpPanel(tester);

      await tester.tap(find.text('Estimate'));
      await tester.pumpAndSettle();

      expect(find.text('auxiliary client unavailable'), findsOneWidget);
    });

    testWidgets('shows no Notify section when the server has no home channel', (
      tester,
    ) async {
      server.on('GET', '/api/plugins/kanban/home-channels', {
        'home_channels': [],
      });
      await pumpPanel(tester);

      expect(find.text('Notify'.toUpperCase()), findsNothing);
    });

    testWidgets('switches a home channel on and back off', (tester) async {
      server
        ..on('GET', '/api/plugins/kanban/home-channels', {
          'home_channels': [
            {'platform': 'telegram', 'name': 'Ops chat', 'subscribed': false},
          ],
        })
        ..on('POST', '/api/plugins/kanban/tasks/t1/home-subscribe/telegram', {
          'ok': true,
        })
        ..on('DELETE', '/api/plugins/kanban/tasks/t1/home-subscribe/telegram', {
          'ok': true,
        });
      await pumpPanel(tester);

      await tester.ensureVisible(find.text('Post updates to Ops chat'));
      await tester.ensureVisible(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(
        server.requestsTo(
          'POST',
          '/api/plugins/kanban/tasks/t1/home-subscribe/telegram',
        ),
        hasLength(1),
      );
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);

      await tester.ensureVisible(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(
        server.requestsTo(
          'DELETE',
          '/api/plugins/kanban/tasks/t1/home-subscribe/telegram',
        ),
        hasLength(1),
      );
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    });

    testWidgets('a refused subscription leaves the switch where it was', (
      tester,
    ) async {
      server
        ..on('GET', '/api/plugins/kanban/home-channels', {
          'home_channels': [
            {'platform': 'telegram', 'name': 'Ops chat', 'subscribed': false},
          ],
        })
        ..on('POST', '/api/plugins/kanban/tasks/t1/home-subscribe/telegram', {
          'detail': 'No home channel configured',
        }, status: 404);
      await pumpPanel(tester);

      await tester.ensureVisible(find.byType(Switch));
      await tester.ensureVisible(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      expect(find.text('No home channel configured'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    });
  });

  group('estimate and notify follow-ups', () {
    testWidgets('an estimate is dropped once the task is changed', (
      tester,
    ) async {
      server
        ..on('POST', '/api/plugins/kanban/tasks/t1/estimate', {
          'ok': true,
          'est_tokens': 5000,
          'complexity': 'S',
        })
        ..on('POST', '/api/plugins/kanban/tasks/t1/comments', {'ok': true});
      await pumpPanel(tester);
      await tester.tap(find.text('Estimate'));
      await tester.pumpAndSettle();
      expect(find.text('about 5k tokens · small'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Add a comment…').first,
        'hi',
      );
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      // A comment is not an edit of the task, but any change made here
      // clears the estimate rather than guessing which ones matter.
      expect(find.text('about 5k tokens · small'), findsNothing);
    });

    testWidgets('a switch cannot be flipped again while its request is out', (
      tester,
    ) async {
      final release = Completer<void>();
      server
        ..on('GET', '/api/plugins/kanban/home-channels', {
          'home_channels': [
            {'platform': 'telegram', 'name': 'Ops chat', 'subscribed': false},
          ],
        })
        ..onRequest(
          'POST',
          '/api/plugins/kanban/tasks/t1/home-subscribe/telegram',
          (_) async {
            await release.future;
            return (status: 200, body: {'ok': true});
          },
        );
      await pumpPanel(tester);

      await tester.ensureVisible(find.byType(Switch));
      await tester.ensureVisible(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch));
      await tester.pump();
      expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);

      release.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNotNull);
    });
  });

  group('model', () {
    const models = '/api/plugins/kanban/model-options';
    const taskPath = '/api/plugins/kanban/tasks/t1';

    List<Map<dynamic, dynamic>> patches() => [
      for (final r in server.requestsTo('PATCH', taskPath)) jsonBody(r) as Map,
    ];

    void taskWith(Map<String, Object?> fields) => server.on(
      'GET',
      taskPath,
      kanbanTaskDetailBody(
        kanbanTaskRow(id: 't1', title: 'Migrate webhooks')..addAll(fields),
      ),
    );

    setUp(() {
      server.on('GET', models, {
        'providers': [
          {
            'slug': 'anthropic',
            'label': 'Anthropic',
            'models': ['claude-opus-4', 'claude-haiku-4-5'],
          },
        ],
      });
    });

    Future<void> openModel(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(const Key('kanban-task-model')));
      await tester.tap(find.byKey(const Key('kanban-task-model')));
      await tester.pumpAndSettle();
    }

    Future<void> closePicker(WidgetTester tester) async {
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
    }

    testWidgets('sends one change with the model and effort picked', (
      tester,
    ) async {
      await pumpPanel(tester);
      expect(find.text('Profile default'), findsOneWidget);

      await openModel(tester);
      await tester.tap(find.byKey(const Key('model-anthropic-claude-opus-4')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('effort-high')));
      await tester.pumpAndSettle();
      expect(patches(), isEmpty);
      await closePicker(tester);

      expect(patches().single, containsPair('model_override', 'claude-opus-4'));
      expect(patches().single, containsPair('provider_override', 'anthropic'));
      expect(patches().single, containsPair('reasoning_effort', 'high'));
      expect(changes, 1);
    });

    testWidgets('going back to the profile default clears both', (
      tester,
    ) async {
      taskWith({
        'model_override': 'claude-opus-4',
        'provider_override': 'anthropic',
        'reasoning_effort': 'none',
      });
      await pumpPanel(tester);
      expect(find.text('claude-opus-4'), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);

      await openModel(tester);
      await tester.tap(find.byKey(const Key('model-default')));
      await tester.pumpAndSettle();

      expect(patches().single, containsPair('clear_model_override', true));
      expect(patches().single, containsPair('clear_reasoning_effort', true));
    });

    testWidgets('sends nothing when the pick did not change', (tester) async {
      taskWith({
        'model_override': 'claude-opus-4',
        'provider_override': 'anthropic',
        'reasoning_effort': 'high',
      });
      await pumpPanel(tester);

      await openModel(tester);
      await tester.tap(find.byKey(const Key('effort-high')));
      await tester.pumpAndSettle();
      await closePicker(tester);

      expect(patches(), isEmpty);
    });

    testWidgets('asks for a model name when none are listed', (tester) async {
      server.on('GET', models, {'providers': []});
      await pumpPanel(tester);

      await openModel(tester);
      await tester.enterText(find.byType(TextField).last, 'gpt-5');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(patches().single, containsPair('model_override', 'gpt-5'));
      expect(patches().single.containsKey('provider_override'), isFalse);
    });
  });
}
