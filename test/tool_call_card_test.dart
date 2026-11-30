import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/widgets/approval_card.dart';
import 'package:hermes_app/src/chat/widgets/code_tool_bodies.dart';
import 'package:hermes_app/src/chat/widgets/code_tool_body.dart';
import 'package:hermes_app/src/chat/widgets/rows_tool_body.dart';
import 'package:hermes_app/src/chat/widgets/tool_call_bodies.dart';
import 'package:hermes_app/src/chat/widgets/tool_body_registry.dart';
import 'package:hermes_app/src/chat/widgets/tool_call_card.dart';
import 'package:hermes_app/src/chat/widgets/tool_rows_table.dart';
import 'package:hermes_app/src/chat/widgets/tool_value_view.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';

import 'support/code_tool_fixtures.dart';
import 'support/rows_fixtures.dart';

Future<void> _pump(
  WidgetTester tester,
  ToolCall call, {
  ApprovalRequest? approval,
  Future<void> Function(String choice)? onAnswerApproval,
}) => tester.pumpWidget(
  MaterialApp(
    theme: buildHermesLightTheme(),
    builder: (_, child) => AppThemeScopes(child: child!),
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 320,
          child: ToolCallCard(
            call: call,
            approval: approval,
            onAnswerApproval: onAnswerApproval,
          ),
        ),
      ),
    ),
  ),
);

const _approval = ApprovalRequest(
  requestId: 'r1',
  command: 'rm -rf build',
  description: 'Delete the build folder',
  choices: ['once', 'deny'],
);

/// A cell value that counts how often the raw result encodes it to JSON.
class _EncodeProbe {
  var encoded = 0;

  Object toJson() {
    encoded++;
    return 'probe';
  }

  @override
  String toString() => 'probe';
}

void main() {
  testWidgets('tapping opens the input and result, and again closes them', (
    tester,
  ) async {
    await _pump(
      tester,
      const ToolCall(
        name: 'terminal',
        summary: '{"command":"ls -la"}',
        result: 'total 0',
      ),
    );

    expect(find.text('Result'), findsNothing);

    await tester.tap(find.text('terminal'));
    await tester.pumpAndSettle();

    expect(find.text('Input'), findsOneWidget);
    // The JSON input shows as coloured text as sent, with a switch to the tree.
    expect(find.byType(ToolJsonView), findsOneWidget);
    final json = find.byType(ToolJsonView);
    expect(
      find.descendant(
        of: json,
        matching: find.textContaining('"command"', findRichText: true),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: json,
        matching: find.textContaining('ls -la', findRichText: true),
      ),
      findsOneWidget,
    );
    expect(find.text('Result'), findsOneWidget);
    expect(find.text('total 0'), findsOneWidget);

    await tester.tap(find.text('terminal'));
    await tester.pumpAndSettle();

    expect(find.text('Result'), findsNothing);
  });

  testWidgets('the input and result sections line up', (tester) async {
    await _pump(
      tester,
      const ToolCall(
        name: 'terminal',
        summary: '{"command":"ls -la"}',
        result: 'total 0',
      ),
    );

    await tester.tap(find.text('terminal'));
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.text('Result')).dx,
      tester.getTopLeft(find.text('Input')).dx,
    );
  });

  testWidgets('input that is not JSON is shown as it is', (tester) async {
    await _pump(tester, const ToolCall(name: 'terminal', summary: 'ls -la'));

    await tester.tap(find.text('terminal'));
    await tester.pumpAndSettle();

    expect(find.text('Input'), findsOneWidget);
    expect(find.text('ls -la'), findsWidgets);
    expect(find.byType(ToolJsonView), findsNothing);
    expect(find.text('Result'), findsNothing);
  });

  testWidgets('a call with nothing to show does not expand', (tester) async {
    await _pump(tester, const ToolCall(name: 'kanban_show', summary: ''));

    await tester.tap(find.text('kanban_show'));
    await tester.pumpAndSettle();

    expect(find.text('Input'), findsNothing);
    expect(find.byIcon(Icons.expand_more), findsNothing);
  });

  testWidgets('a running call counts up the seconds it has run', (
    tester,
  ) async {
    await _pump(
      tester,
      ToolCall(
        name: 'terminal',
        summary: 'sleep 5',
        status: ToolCallStatus.running,
        startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
      ),
    );

    expect(find.text('3s'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));

    expect(find.textContaining(RegExp(r'^\d+s$')), findsOneWidget);
  });

  testWidgets('a finished call shows how long it took', (tester) async {
    await _pump(
      tester,
      const ToolCall(
        name: 'terminal',
        summary: 'ls',
        duration: Duration(milliseconds: 1240),
      ),
    );

    expect(find.text('1.2s'), findsOneWidget);
  });

  testWidgets('a cancelled call shows a stop mark', (tester) async {
    await _pump(
      tester,
      const ToolCall(
        name: 'terminal',
        summary: 'ls',
        status: ToolCallStatus.cancelled,
      ),
    );

    expect(find.byIcon(Icons.block), findsOneWidget);
  });

  testWidgets('a call being written says it is preparing', (tester) async {
    await _pump(
      tester,
      const ToolCall(
        name: 'terminal',
        summary: '',
        status: ToolCallStatus.running,
        preparing: true,
      ),
    );

    expect(find.text('Preparing…'), findsOneWidget);
  });

  testWidgets('arguments show as the input', (tester) async {
    await _pump(
      tester,
      const ToolCall(
        name: 'read_file',
        summary: 'a.dart',
        args: {'path': 'a.dart', 'limit': 20},
      ),
    );

    await tester.tap(find.text('read_file'));
    await tester.pumpAndSettle();

    expect(find.text('Path'), findsOneWidget);
    expect(find.text('Limit'), findsOneWidget);
    expect(find.text('20'), findsOneWidget);
    expect(find.byType(ToolJsonView), findsNothing);
    await tester.tap(find.text('Raw arguments'));
    await tester.pumpAndSettle();
    expect(find.byType(ToolJsonView), findsOneWidget);
    expect(find.textContaining('"limit"', findRichText: true), findsOneWidget);
  });

  testWidgets('a failed call labels its result as the error', (tester) async {
    await _pump(
      tester,
      const ToolCall(
        name: 'fetch',
        summary: 'x',
        status: ToolCallStatus.error,
        result: 'timed out',
      ),
    );

    await tester.tap(find.text('fetch'));
    await tester.pumpAndSettle();

    expect(find.text('Error'), findsOneWidget);
    expect(find.text('timed out'), findsOneWidget);
  });

  group('an approval', () {
    const running = ToolCall(
      name: 'terminal',
      summary: 'rm -rf build',
      status: ToolCallStatus.running,
    );

    testWidgets('waiting shows inside the card without opening it', (
      tester,
    ) async {
      String? chosen;
      await _pump(
        tester,
        running,
        approval: _approval,
        onAnswerApproval: (choice) async => chosen = choice,
      );

      expect(find.byType(ApprovalCard), findsOneWidget);
      expect(find.byIcon(Icons.front_hand_outlined), findsOneWidget);

      await tester.tap(find.text('Allow once'));
      await tester.pump();

      expect(chosen, 'once');
    });

    testWidgets('once answered moves into the details', (tester) async {
      await _pump(tester, running, approval: _approval.answered('once'));

      expect(find.byType(ApprovalCard), findsNothing);
      expect(find.byIcon(Icons.front_hand_outlined), findsNothing);

      await tester.tap(find.text('terminal'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(ApprovalCard), findsOneWidget);
    });
  });

  group('tool views', () {
    testWidgets('a terminal call shows its command, output and exit code', (
      tester,
    ) async {
      await _pump(
        tester,
        const ToolCall(
          name: 'terminal',
          summary: 'false',
          status: ToolCallStatus.error,
          args: {'command': 'make test', 'workdir': '/repo', 'timeout_s': 42},
          result: 'boom',
          resultData: {'output': 'boom', 'exit_code': 2, 'error': 'failed'},
        ),
      );

      await tester.tap(find.text('terminal'));
      await tester.pumpAndSettle();

      expect(find.byType(TerminalToolBody), findsOneWidget);
      expect(
        find.textContaining('make test', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('boom'), findsOneWidget);
      expect(find.text('Exit code 2'), findsOneWidget);
      expect(find.text('Working directory'), findsOneWidget);
      expect(find.text('/repo'), findsOneWidget);
      expect(find.text('Timeout (seconds)'), findsOneWidget);
      expect(find.text('42'), findsOneWidget);
      expect(find.text('Input'), findsNothing);
    });

    testWidgets('a refused command shows why', (tester) async {
      await _pump(
        tester,
        const ToolCall(
          name: 'terminal',
          summary: 'chmod',
          status: ToolCallStatus.error,
          args: {'command': 'chmod -R 777 /srv'},
          resultData: {
            'output': '',
            'exit_code': -1,
            'error': 'BLOCKED: Command denied by user.',
          },
        ),
      );

      await tester.tap(find.text('terminal'));
      await tester.pumpAndSettle();

      expect(find.text('BLOCKED: Command denied by user.'), findsOneWidget);
      expect(find.text('Exit code -1'), findsOneWidget);
    });

    testWidgets('a patch read from history shows the diff in its result', (
      tester,
    ) async {
      await _pump(
        tester,
        const ToolCall(
          name: 'patch',
          summary: 'a.txt',
          resultData: {'success': true, 'diff': '-old\n+new'},
        ),
      );

      await tester.tap(find.text('patch'));
      await tester.pumpAndSettle();

      expect(find.byType(ToolDiffBody), findsOneWidget);
      expect(
        find.textContaining('-old\n+new', findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets('a diff drops Hermes\' review heading', (tester) async {
      await _pump(
        tester,
        const ToolCall(
          name: 'patch',
          summary: 'a.txt',
          diff: '  \u250a review diff\na/a.txt \u2192 b/a.txt\n-old\n+new',
        ),
      );

      await tester.tap(find.text('patch'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('review diff', findRichText: true),
        findsNothing,
      );
      expect(
        find.textContaining('a/a.txt', findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets('a web search lists what it found', (tester) async {
      await _pump(
        tester,
        const ToolCall(
          name: 'web_search',
          summary: 'flutter',
          resultData: {
            'success': true,
            'data': {
              'web': [
                {
                  'title': 'Flutter',
                  'url': 'https://flutter.dev',
                  'description': 'Build apps',
                },
              ],
            },
          },
        ),
      );

      await tester.tap(find.text('web_search'));
      await tester.pumpAndSettle();

      expect(find.text('1 result'), findsOneWidget);
      expect(find.text('Flutter'), findsOneWidget);
      expect(find.text('https://flutter.dev'), findsOneWidget);
    });

    testWidgets('the todo tool shows the task list', (tester) async {
      await _pump(
        tester,
        const ToolCall(
          name: 'todo_list',
          summary: '',
          resultData: {
            'todos': [
              {'id': '1', 'content': 'Read logs', 'status': 'completed'},
              {'id': '2', 'content': 'Fix timer', 'status': 'in_progress'},
            ],
          },
        ),
      );

      await tester.tap(find.text('todo_list'));
      await tester.pumpAndSettle();

      expect(find.text('Read logs'), findsOneWidget);
      expect(find.text('Fix timer'), findsOneWidget);
      expect(find.byIcon(Icons.check_box), findsOneWidget);
    });

    testWidgets('an edit shows its diff without the terminal colours', (
      tester,
    ) async {
      await _pump(
        tester,
        const ToolCall(
          name: 'patch',
          summary: 'a.txt',
          diff: '\x1B[31m-old\x1B[0m\n\x1B[32m+new\x1B[0m',
        ),
      );

      await tester.tap(find.text('patch'));
      await tester.pumpAndSettle();

      expect(find.byType(ToolDiffBody), findsOneWidget);
      expect(
        find.textContaining('-old\n+new', findRichText: true),
        findsOneWidget,
      );
    });

    group('the code view', () {
      for (final (name, call) in [
        (
          'read_file',
          readCall(readAnswer(content: numbered(['a', 'b']), totalLines: 2)),
        ),
        ('write_file', writeCall({'bytes_written': 3})),
      ]) {
        testWidgets('the registry serves $name', (tester) async {
          await _pump(tester, call);
          await tester.tap(find.text(name));
          await tester.pumpAndSettle();
          expect(find.byType(CodeToolBody), findsOneWidget);
          expect(find.text('Result'), findsNothing);
        });
      }

      testWidgets('a malformed read result falls back and does not throw', (
        tester,
      ) async {
        await _pump(
          tester,
          readCall(
            readAnswer(content: '1|ok\nnot a numbered row'),
            text: '{"content": "1|ok\\nnot a numbered row"}',
          ),
        );
        await tester.tap(find.text('read_file'));
        await tester.pumpAndSettle();
        expect(find.byType(CodeToolBody), findsNothing);
        expect(find.text('Result'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      test('a call still being prepared builds no code body', () {
        // The arguments are there so only the preparing guard can say no.
        expect(
          WriteFileToolBody.of(
            writeCall(null, status: ToolCallStatus.running, preparing: true),
          ),
          isNull,
        );
        expect(
          ReadFileToolBody.of(
            const ToolCall(
              name: 'read_file',
              summary: '',
              args: {'path': 'a.txt'},
              status: ToolCallStatus.running,
              preparing: true,
            ),
          ),
          isNull,
        );
      });

      testWidgets('the diff entry still wins for a call that has a diff', (
        tester,
      ) async {
        await _pump(
          tester,
          const ToolCall(
            name: 'write_file',
            summary: 'a.txt',
            diff: '-old\n+new',
            args: {'path': 'a.txt', 'content': 'new'},
            resultData: {'bytes_written': 3},
          ),
        );
        await tester.tap(find.text('write_file'));
        await tester.pumpAndSettle();
        expect(find.byType(ToolDiffBody), findsOneWidget);
        expect(find.byType(CodeToolBody), findsNothing);
      });
    });

    group('the rows table', () {
      final flatRows = [
        {'id': 1, 'name': 'a'},
        {'id': 2, 'name': 'b'},
      ];

      testWidgets('a file search shows its matches as a table', (tester) async {
        await _pump(
          tester,
          rowsCall(densifiedAnswer(manyMatches(12), totalCount: 12)),
        );
        await tester.tap(find.text('search_files'));
        await tester.pumpAndSettle();
        expect(find.byType(ToolRowsTable), findsOneWidget);
        expect(find.text('12 matches · 3 columns'), findsOneWidget);
        expect(find.text('Result'), findsNothing);
      });

      testWidgets('the summary groups thousands', (tester) async {
        await _pump(
          tester,
          rowsCall(densifiedAnswer(manyMatches(1200), totalCount: 1200)),
        );
        await tester.tap(find.text('search_files'));
        await tester.pumpAndSettle();
        expect(find.text('1,200 matches · 3 columns'), findsOneWidget);
      });

      testWidgets('another tool with a list of flat rows gets the table', (
        tester,
      ) async {
        await _pump(tester, rowsCall(flatRows, name: 'list_things'));
        await tester.tap(find.text('list_things'));
        await tester.pumpAndSettle();
        expect(find.text('2 rows · 2 columns'), findsOneWidget);
      });

      testWidgets('the raw result stays reachable under the table', (
        tester,
      ) async {
        await _pump(
          tester,
          rowsCall([
            {for (var i = 0; i < 10; i++) 'column_$i': i},
          ], name: 'list_things'),
        );
        await tester.tap(find.text('list_things'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('column_9', findRichText: true),
          findsNothing,
        );

        await tester.tap(find.text('Raw result'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('column_9', findRichText: true),
          findsWidgets,
        );
      });

      testWidgets('the raw result is not encoded until it is opened', (
        tester,
      ) async {
        final probe = _EncodeProbe();
        await _pump(
          tester,
          rowsCall([
            {'a': probe},
          ], name: 'list_things'),
        );
        await tester.tap(find.text('list_things'));
        await tester.pumpAndSettle();
        expect(probe.encoded, 0);

        await tester.tap(find.text('Raw result'));
        await tester.pumpAndSettle();
        expect(probe.encoded, greaterThan(0));
      });

      test('a failed call shows its error, not a table', () {
        expect(
          toolCallBody(
            rowsCall(
              flatRows,
              name: 'list_things',
              status: ToolCallStatus.error,
            ),
          ),
          isNull,
        );
      });

      testWidgets('the arguments stay behind Raw arguments', (tester) async {
        await _pump(
          tester,
          rowsCall(densifiedAnswer(manyMatches(6), totalCount: 6)),
        );
        await tester.tap(find.text('search_files'));
        await tester.pumpAndSettle();
        expect(find.text('Raw arguments'), findsOneWidget);
      });

      testWidgets('a search that stopped early says at least', (tester) async {
        await _pump(
          tester,
          rowsCall(
            densifiedAnswer(
              manyMatches(6),
              totalCount: 212,
              extra: {'truncated': true, 'total_count_is_lower_bound': true},
            ),
          ),
        );
        await tester.tap(find.text('search_files'));
        await tester.pumpAndSettle();
        expect(find.text('Showing 6 of at least 212 matches'), findsOneWidget);
      });

      testWidgets('a search with no match says so', (tester) async {
        await _pump(tester, rowsCall({'total_count': 0}));
        await tester.tap(find.text('search_files'));
        await tester.pumpAndSettle();
        expect(find.text('No matches'), findsOneWidget);
      });

      test('a running file name search does not show the table either', () {
        expect(
          toolCallBody(
            rowsCall(
              null,
              args: {'pattern': '*.dart', 'target': 'files'},
              status: ToolCallStatus.running,
            ),
          ),
          isNull,
        );
        expect(
          toolCallBody(rowsCall(null, status: ToolCallStatus.running)),
          isA<RowsToolBody>(),
        );
      });

      testWidgets('results all held back show the note, not No matches', (
        tester,
      ) async {
        await _pump(
          tester,
          rowsCall({
            'total_count': 2,
            '_omitted': '2 result(s) omitted because they target secret files.',
          }),
        );
        await tester.tap(find.text('search_files'));
        await tester.pumpAndSettle();
        expect(
          find.text('2 results were held back by Hermes.'),
          findsOneWidget,
        );
        expect(find.text('No matches'), findsNothing);
      });

      testWidgets('a running search says Searching…', (tester) async {
        await _pump(tester, rowsCall(null, status: ToolCallStatus.running));
        await tester.tap(find.text('search_files'));
        await tester.pump();
        expect(find.text('Searching…'), findsOneWidget);
      });

      testWidgets('a nested value falls back and does not throw', (
        tester,
      ) async {
        await _pump(
          tester,
          rowsCall(
            [
              {
                'a': {'b': 1},
              },
            ],
            text: '[{"a":{"b":1}}]',
            name: 'list_things',
          ),
        );
        await tester.tap(find.text('list_things'));
        await tester.pumpAndSettle();
        expect(find.byType(ToolRowsTable), findsNothing);
        expect(find.text('Result'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      test(
        'the table entry is the last one and serves a tool with no view',
        () {
          final last = standardToolBodyEntries.last;
          expect(last.names, isEmpty);
          expect(last.fallback, isTrue);
          expect(
            last.build(rowsCall(flatRows, name: 'list_things')),
            isA<RowsToolBody>(),
          );
          // The structured-result entry is the one unnamed entry with a
          // predicate: it claims a call whose result carries a `ui` part and
          // declines every other call, so the table still gets the rest.
          final unnamed = standardToolBodyEntries
              .take(standardToolBodyEntries.length - 1)
              .where((entry) => entry.names.isEmpty && entry.matches != null)
              .toList();
          expect(unnamed, hasLength(1));
          final partCall = rowsCall({
            'ui': {'type': 'card', 'title': 'Build'},
          }, name: 'plugin_render');
          expect(unnamed.single.matches!(partCall), isTrue);
          expect(
            unnamed.single.matches!(rowsCall(flatRows, name: 'list_things')),
            isFalse,
          );
          for (final other in standardToolBodyEntries.take(
            standardToolBodyEntries.length - 1,
          )) {
            if (identical(other, unnamed.single)) continue;
            expect(other.names.isNotEmpty || other.matches == null, isTrue);
          }
        },
      );

      test('a terminal call keeps the terminal view', () {
        final body = toolCallBody(
          ToolCall(
            name: 'terminal',
            summary: '',
            args: const {'command': 'ls'},
            resultData: {'output': 'a\nb', 'exit_code': 0, 'rows': flatRows},
          ),
        );
        expect(body, isA<TerminalToolBody>());
        // Even when its own view declines, the table does not take it.
        expect(toolCallBody(rowsCall(flatRows, name: 'terminal')), isNull);
      });

      test('a read_file call whose view declines does not become a table', () {
        expect(toolCallBody(rowsCall(flatRows, name: 'read_file')), isNull);
      });

      for (final name in [
        'browser_navigate',
        'web_extract',
        'browser_get_images',
        'image_generate',
        'browser_vision',
      ]) {
        test(
          'the registered $name keeps a result it declines off the table',
          () {
            expect(toolCallBody(rowsCall(flatRows, name: name)), isNull);
          },
        );
      }

      for (final name in ['browser_get_images', 'web_extract']) {
        test('$name does not fall to a table when its own view declines', () {
          // The views of these tools are other entries; one that declines
          // the result must leave the generic view, not the table.
          final registry = ToolBodyRegistry([
            ToolBodyEntry(names: {name}, build: (_) => null),
            standardToolBodyEntries.last,
          ]);
          expect(registry.bodyFor(rowsCall(flatRows, name: name)), isNull);
          expect(
            registry.bodyFor(rowsCall(flatRows, name: 'list_things')),
            isA<RowsToolBody>(),
          );
        });
      }
    });
  });
}
