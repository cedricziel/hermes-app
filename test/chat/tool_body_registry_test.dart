import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/widgets/tool_body_registry.dart';
import 'package:hermes_app/src/chat/widgets/tool_call_bodies.dart';
import 'package:hermes_app/src/chat/widgets/tool_call_card.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';
import 'package:material_ui/material_ui.dart';

class _Probe extends StatelessWidget {
  const _Probe(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Text(label);
}

ToolCall _call(String name, {Object? resultData, String diff = ''}) =>
    ToolCall(name: name, summary: '', resultData: resultData, diff: diff);

Widget _host(Widget child) => MaterialApp(
  theme: buildHermesLightTheme(),
  builder: (_, child) => AppThemeScopes(child: child!),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  group('ToolBodyRegistry', () {
    late void Function(FlutterErrorDetails)? previous;
    late List<FlutterErrorDetails> reported;

    setUp(() {
      previous = FlutterError.onError;
      reported = [];
      FlutterError.onError = reported.add;
    });

    tearDown(() => FlutterError.onError = previous);

    test('a new entry adds a body for its tool with no other edit', () {
      final registry = ToolBodyRegistry([
        ...standardToolBodyEntries,
        ToolBodyEntry(names: {'sql_query'}, build: (_) => const _Probe('rows')),
      ]);

      expect(registry.bodyFor(_call('sql_query')), isA<_Probe>());
      expect(toolCallBody(_call('sql_query')), isNull);
      expect(registry.bodyFor(_call('web_search')), isNull);
    });

    test('a result-shape predicate narrows an entry', () {
      final registry = ToolBodyRegistry([
        ToolBodyEntry(
          names: {'sql_query'},
          matches: (call) => switch (call.resultData) {
            {'rows': _} => true,
            _ => false,
          },
          build: (_) => const _Probe('rows'),
        ),
      ]);

      expect(
        registry.bodyFor(_call('sql_query', resultData: {'rows': []})),
        isA<_Probe>(),
      );
      expect(registry.bodyFor(_call('sql_query', resultData: 'text')), isNull);
    });

    test('a named tool keeps its own view when the result carries a part', () {
      final terminal = ToolCall(
        name: 'terminal',
        summary: '',
        args: const {'command': 'ls'},
        resultData: {
          'output': 'a',
          'ui': {'type': 'card', 'title': 'Build'},
        },
      );
      expect(toolCallBody(terminal), isA<TerminalToolBody>());

      final search = _call(
        'web_search',
        resultData: {
          'data': {'web': []},
          'ui': {'type': 'card', 'title': 'Build'},
        },
      );
      expect(toolCallBody(search), isA<WebSearchToolBody>());
    });

    test('a tool without a view takes the part, not the rows table', () {
      final call = _call(
        'plugin_render',
        resultData: {
          'ui': {'type': 'card', 'title': 'Build'},
          'rows': [
            {'a': 1},
          ],
        },
      );

      expect(toolCallBody(call), isA<SizedBox>());
    });

    test('a call that changed a file shows its diff before any entry', () {
      final registry = ToolBodyRegistry([
        ...standardToolBodyEntries,
        ToolBodyEntry(names: {'patch'}, build: (_) => const _Probe('other')),
      ]);
      const terminalArgs = {'command': 'git diff'};

      expect(
        registry.bodyFor(
          const ToolCall(
            name: 'terminal',
            summary: '',
            args: terminalArgs,
            diff: '@@ -1 +1 @@\n-a\n+b',
          ),
        ),
        isA<ToolDiffBody>(),
      );
      expect(
        registry.bodyFor(
          const ToolCall(
            name: 'terminal',
            summary: '',
            args: terminalArgs,
            resultData: {'diff': '-a\n+b'},
          ),
        ),
        isA<ToolDiffBody>(),
      );
      expect(
        registry.bodyFor(
          const ToolCall(name: 'terminal', summary: '', args: terminalArgs),
        ),
        isA<TerminalToolBody>(),
      );
    });

    test(
      'a builder that throws gives no body, and later entries still run',
      () {
        final registry = ToolBodyRegistry([
          ToolBodyEntry(
            names: {'sql_query'},
            build: (_) => throw const FormatException('malformed'),
          ),
          ToolBodyEntry(
            names: {'sql_query'},
            build: (_) => const _Probe('next'),
          ),
        ]);

        expect(registry.bodyFor(_call('sql_query')), isA<_Probe>());
        expect(
          ToolBodyRegistry([
            ToolBodyEntry(
              names: {'sql_query'},
              build: (_) => throw StateError('boom'),
            ),
          ]).bodyFor(_call('sql_query')),
          isNull,
        );
      },
    );

    test('a builder that throws a bug falls back and is reported once '
        'under a fixed name', () {
      final registry = ToolBodyRegistry([
        ToolBodyEntry(
          names: {'sql_query'},
          build: (_) => throw StateError('secret-arg-value'),
        ),
      ]);

      final body = registry.bodyFor(
        const ToolCall(
          name: 'sql_query',
          summary: 'secret-summary',
          args: {'q': 'secret-arg-value'},
        ),
      );

      expect(body, isNull);
      expect(reported, hasLength(1));
      expect(reported.single.context.toString(), 'a tool body');
      expect(reported.single.library, 'hermes_app');
    });

    test(
      'a builder that throws a malformed-result exception is not reported',
      () {
        final registry = ToolBodyRegistry([
          ToolBodyEntry(
            names: {'sql_query'},
            build: (_) => throw const FormatException('malformed'),
          ),
        ]);

        registry.bodyFor(_call('sql_query'));

        expect(reported, isEmpty);
      },
    );

    test('a predicate that throws counts as no match', () {
      final registry = ToolBodyRegistry([
        ToolBodyEntry(
          names: {'sql_query'},
          matches: (_) => throw StateError('boom'),
          build: (_) => const _Probe('never'),
        ),
      ]);

      expect(registry.bodyFor(_call('sql_query')), isNull);
    });
  });

  group('standard entries', () {
    test('a malformed result falls back, a well-formed one gets its body', () {
      expect(toolCallBody(_call('web_search', resultData: 'nope')), isNull);
      expect(toolCallBody(_call('todo', resultData: {'todos': 7})), isNull);
      expect(toolCallBody(_call('terminal')), isNull);
      expect(
        toolCallBody(
          _call(
            'web_search',
            resultData: {
              'data': {'web': []},
            },
          ),
        ),
        isA<WebSearchToolBody>(),
      );
    });

    testWidgets('the card shows the body of its registry', (tester) async {
      await tester.pumpWidget(
        _host(
          ToolCallCard(
            call: const ToolCall(name: 'sql_query', summary: ''),
            initiallyOpen: true,
            registry: ToolBodyRegistry([
              ToolBodyEntry(
                names: {'sql_query'},
                build: (_) => const _Probe('rows'),
              ),
            ]),
          ),
        ),
      );

      expect(find.text('rows'), findsOneWidget);
    });

    testWidgets('the card shows the generic input and result when a builder '
        'throws', (tester) async {
      await tester.pumpWidget(
        _host(
          ToolCallCard(
            call: const ToolCall(
              name: 'sql_query',
              summary: '',
              result: 'plain text',
            ),
            initiallyOpen: true,
            registry: ToolBodyRegistry([
              ToolBodyEntry(
                names: {'sql_query'},
                build: (_) => throw const FormatException('malformed'),
              ),
            ]),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Result'), findsOneWidget);
    });

    testWidgets('the card shows the generic input and result for a malformed '
        'result', (tester) async {
      await tester.pumpWidget(
        _host(
          const ToolCallCard(
            call: ToolCall(
              name: 'web_search',
              summary: '',
              result: 'plain text',
              resultData: 'not a map',
            ),
            initiallyOpen: true,
          ),
        ),
      );

      expect(find.byType(WebSearchToolBody), findsNothing);
      expect(find.text('Result'), findsOneWidget);
    });
  });
}
