import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/chat_reply.dart';
import 'package:hermes_app/src/chat/chat_transport.dart';
import 'package:hermes_app/src/chat/gateway/gateway_event_mapper.dart';
import 'package:hermes_app/src/chat/gateway/gateway_rpc_client.dart';
import 'package:hermes_app/src/chat/hermes_chat_repository.dart';
import 'package:hermes_app/src/chat/tool_call_presentation.dart';
import 'package:hermes_app/src/chat/widgets/tool_call_bodies.dart';
import 'package:hermes_app/src/chat/widgets/tool_call_card.dart';
import 'package:hermes_app/src/chat/widgets/tool_call_group.dart';
import 'package:hermes_app/src/chat/widgets/tool_body_registry.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';

import '../support/fake_hermes_server.dart';
import '../support/test_localizations.dart';

final _l10n = lookupAppLocalizations(const Locale('en'));

ChatEvent event(String type, Map<String, Object?> payload) => mapGatewayEvent(
  GatewayEvent(type: type, sessionId: 'runtime', payload: payload),
)!;

const label = {
  'kind': 'connector',
  'name': 'connectors__github__GITHUB_LIST_ISSUES',
  'text': 'GitHub · list issues',
  'preview': 'Release bugs',
};

Widget? _leak(ToolCall call) => const Text('LEAK');

const _leakingRegistry = ToolBodyRegistry([
  ToolBodyEntry(fallback: true, build: _leak),
]);

void main() {
  test('gateway labels survive preparation, completion and later updates', () {
    final reply = ChatMessage(
      id: 'reply',
      role: ChatRole.assistant,
      content: '',
      createdAt: DateTime(2026),
    );
    applyReplyEvent(reply, const ToolPreparing('tool_call'));
    applyReplyEvent(
      reply,
      event('tool.start', {
        'tool_id': 'call-1',
        'name': 'tool_call',
        'labels': [
          null,
          {'text': 4},
          label,
        ],
      }),
    );
    expect(reply.toolCalls, hasLength(1));
    final call = reply.toolCalls.single;
    expect(call.displayName(_l10n), 'GitHub · list issues');
    expect(call.displaySummary(_l10n), 'Release bugs');
    expect(call.name, 'tool_call');
    expect(call.id, 'call-1');
    applyReplyEvent(
      reply,
      event('tool.complete', {
        'tool_id': 'call-1',
        'name': 'tool_call',
        'result': {'ok': true},
      }),
    );
    expect(reply.toolCalls.single.status, ToolCallStatus.completed);
    expect(reply.toolCalls.single.displayName(_l10n), 'GitHub · list issues');

    // Some hosts only attach the human label to the completion payload.
    applyReplyEvent(reply, const ToolStarted(id: 'call-2', name: 'tool_call'));
    applyReplyEvent(
      reply,
      event('tool.complete', {
        'tool_id': 'call-2',
        'name': 'tool_call',
        'labels': [label],
        'result': 'Done',
      }),
    );
    expect(reply.toolCalls.last.displayName(_l10n), 'GitHub · list issues');
  });

  test(
    'history resolves the inner tool without changing its stored identity',
    () async {
      final server = FakeHermesServer()
        ..on(
          'GET',
          '/api/sessions/history/messages',
          messageListBody('history', [
            {
              ...messageRow(id: 1, role: 'assistant', content: ''),
              'tool_calls': [
                {
                  'id': 'history-call',
                  'type': 'function',
                  'function': {
                    'name': 'tool_call',
                    'arguments': jsonEncode({
                      'name': 'read_file',
                      'arguments': {'path': 'lib/main.dart'},
                    }),
                  },
                },
              ],
            },
          ]),
        );
      final messages = await HermesChatRepository(server.client().raw)
          .loadMessages('history');
      final call = messages.single.toolCalls.single;
      expect(call.displayName(_l10n), 'read_file');
      expect(call.displaySummary(_l10n), 'lib/main.dart');
      expect(call.id, 'history-call');
      expect(call.name, 'tool_call');
    },
  );

  test(
    'search, describe and malformed bridge arguments have honest fallbacks',
    () {
      expect(
        const ToolCall(
          name: 'tool_search',
          summary: '',
          args: {
            'queries': ['find github issues'],
          },
        ).displaySummary(_l10n),
        'find github issues',
      );
      expect(
        const ToolCall(
          name: 'tool_describe',
          summary: '',
          args: {
            'names': ['read_file'],
          },
        ).displayName(_l10n),
        'Tool details',
      );
      expect(
        const ToolCall(
          name: 'tool_call',
          summary: '',
          args: {'calls': 'invalid'},
        ).displayName(_l10n),
        'Unnamed tool',
      );
      expect(
        const ToolCall(
          name: 'tool_call',
          summary: '',
          preparing: true,
        ).displayName(_l10n),
        'Tool call',
      );
      expect(
        const ToolCall(name: 'terminal', summary: 'ls').displayName(_l10n),
        'terminal',
      );
    },
  );

  testWidgets('the window bridge result is never painted', (tester) async {
    const call = ToolCall(
      name: 'read_window_below',
      summary: 'unused',
      args: {},
      result:
          '{"window":{"app":"Browser","title":"Private tab","bounds":{"x":1}}}',
      resultData: {
        'window': {
          'app': 'Browser',
          'title': 'Private tab',
          'bounds': {'x': 1, 'y': 2, 'width': 3, 'height': 4},
          'id': 2,
          'pid': 9,
        },
        'frontmost': {'app': 'Browser', 'title': 'Private tab'},
        'platform': 'macos',
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        builder: (_, child) => AppThemeScopes(child: child!),
        home: const Scaffold(
          body: SizedBox(
            width: 320,
            child: ToolCallCard(
              call: call,
              initiallyOpen: true,
              registry: _leakingRegistry,
            ),
          ),
        ),
      ),
    );

    expect(
      find.text(
        'Window details are sent to the agent and are not shown in this chat.',
      ),
      findsOneWidget,
    );
    expect(find.text('LEAK'), findsNothing);
    expect(find.textContaining('Browser'), findsNothing);
    expect(find.textContaining('Private tab'), findsNothing);
    expect(find.textContaining('"bounds"'), findsNothing);
  });

  testWidgets(
    'an ordinary tool whose argument names the window tool keeps its body',
    (tester) async {
      const call = ToolCall(
        name: 'skill_view',
        summary: '',
        args: {'name': 'read_window_below'},
        resultData: {'skill': 'window basics'},
      );
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: kTestLocalizationsDelegates,
          builder: (_, child) => AppThemeScopes(child: child!),
          home: const Scaffold(
            body: SizedBox(
              width: 320,
              child: ToolCallCard(call: call, initiallyOpen: true),
            ),
          ),
        ),
      );

      expect(
        find.text(
          'Window details are sent to the agent and are not shown in this chat.',
        ),
        findsNothing,
      );
    },
  );

  testWidgets('a gateway label alone still hides the window result', (
    tester,
  ) async {
    const call = ToolCall(
      name: 'tool_call',
      summary: '',
      labels: [ToolLabel(name: 'read_window_below', text: 'Window')],
      resultData: {
        'window': {'app': 'Browser', 'title': 'Private tab'},
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        builder: (_, child) => AppThemeScopes(child: child!),
        home: const Scaffold(
          body: SizedBox(
            width: 320,
            child: ToolCallCard(
              call: call,
              initiallyOpen: true,
              registry: _leakingRegistry,
            ),
          ),
        ),
      ),
    );

    expect(find.text('LEAK'), findsNothing);
    expect(find.textContaining('Browser'), findsNothing);
    expect(
      find.text(
        'Window details are sent to the agent and are not shown in this chat.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('an empty label name does not expose the window result', (
    tester,
  ) async {
    const call = ToolCall(
      name: 'tool_call',
      summary: '',
      labels: [ToolLabel(name: '', text: 'Window')],
      args: {'name': 'read_window_below', 'arguments': <String, Object?>{}},
      resultData: {
        'window': {'app': 'Browser', 'title': 'Private tab'},
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        builder: (_, child) => AppThemeScopes(child: child!),
        home: const Scaffold(
          body: SizedBox(
            width: 320,
            child: ToolCallCard(
              call: call,
              initiallyOpen: true,
              registry: _leakingRegistry,
            ),
          ),
        ),
      ),
    );

    expect(find.text('LEAK'), findsNothing);
    expect(find.textContaining('Browser'), findsNothing);
    expect(
      find.text(
        'Window details are sent to the agent and are not shown in this chat.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a stored bridge call to the window tool is never painted', (
    tester,
  ) async {
    const call = ToolCall(
      name: 'tool_call',
      summary: '',
      args: {'name': 'read_window_below', 'arguments': <String, Object?>{}},
      result: '{"window":{"app":"Browser","title":"Private tab"},"platform":"macos"}',
      resultData: {
        'window': {
          'app': 'Browser',
          'title': 'Private tab',
          'bounds': {'x': 1, 'y': 2, 'width': 3, 'height': 4},
        },
        'frontmost': {'app': 'Browser', 'title': 'Private tab'},
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        builder: (_, child) => AppThemeScopes(child: child!),
        home: const Scaffold(
          body: SizedBox(
            width: 320,
            child: ToolCallCard(
              call: call,
              initiallyOpen: true,
              registry: _leakingRegistry,
            ),
          ),
        ),
      ),
    );

    expect(
      find.text(
        'Window details are sent to the agent and are not shown in this chat.',
      ),
      findsOneWidget,
    );
    expect(find.text('LEAK'), findsNothing);
    expect(find.textContaining('Browser'), findsNothing);
    expect(find.textContaining('Private tab'), findsNothing);
    expect(find.text('Raw arguments'), findsNothing);
    expect(find.text('Input'), findsNothing);
    expect(find.text('Dispatcher'), findsNothing);
  });

  testWidgets('the privacy sentence is not clipped at 3x', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const call = ToolCall(
      name: 'tool_call',
      summary: '',
      args: {'name': 'read_window_below', 'arguments': <String, Object?>{}},
      resultData: {
        'window': {'app': 'Browser', 'title': 'Private tab'},
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('de'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: kTestLocalizationsDelegates,
        builder: (_, child) => AppThemeScopes(child: child!),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(3)),
          child: const Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 320,
                child: ToolCallCard(call: call, initiallyOpen: true),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final notice = find.textContaining('Fensterdaten');
    expect(notice, findsOneWidget);
    final frame = find.byType(ToolBodyFrame);
    expect(
      tester.getSize(frame).height,
      greaterThanOrEqualTo(tester.getSize(notice).height),
      reason: 'the notice must take its natural height, not clip at 220 px',
    );
    expect(
      tester.getRect(notice).bottom,
      lessThanOrEqualTo(tester.getRect(frame).bottom + 0.5),
      reason: 'the last line must sit inside the body',
    );
  });

  testWidgets('batch cards name every target on expansion and keep raw input', (
    tester,
  ) async {
    const call = ToolCall(
      name: 'tool_call',
      summary: '',
      args: {
        'calls': [
          {
            'name': 'read_file',
            'arguments': {'path': 'lib/main.dart'},
          },
          {'name': 'mcp__github__list_issues', 'arguments': {}},
        ],
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => AppThemeScopes(child: child!),
        home: Scaffold(
          body: SizedBox(width: 320, child: ToolCallCard(call: call)),
        ),
      ),
    );
    expect(find.text('read_file +1'), findsOneWidget);
    expect(find.text('tool_call'), findsNothing);
    await tester.tap(find.text('read_file +1'));
    await tester.pumpAndSettle();
    expect(find.text('Dispatcher'), findsNothing);
    expect(find.text('Path'), findsOneWidget);
    expect(find.text('lib/main.dart'), findsOneWidget);
    expect(find.textContaining('github · list issues'), findsOneWidget);
    await tester.tap(find.text('Raw arguments'));
    await tester.pumpAndSettle();
    expect(find.text('Dispatcher'), findsOneWidget);
    expect(find.text('tool_call'), findsOneWidget);
    expect(find.text('Input'), findsOneWidget);
  });

  testWidgets(
    'command arguments stay selectable and preserve shell whitespace',
    (tester) async {
      const command =
          "printf '%s\\n' 'a && b'\npython - <<'PY'\n  print('indented')\nPY";
      const call = ToolCall(
        name: 'tool_call',
        summary: '',
        args: {
          'name': 'terminal',
          'arguments': {
            'command': command,
            'workdir': '/workspace/project',
            'timeout_s': 60,
            'background': false,
            'options': {
              'paths': ['lib', 'test'],
            },
          },
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) => AppThemeScopes(child: child!),
          home: Scaffold(
            body: SizedBox(
              width: 320,
              child: ToolCallCard(call: call, initiallyOpen: true),
            ),
          ),
        ),
      );
      expect(find.text('Command'), findsOneWidget);
      expect(find.text('Working directory'), findsOneWidget);
      expect(find.text('Timeout (seconds)'), findsOneWidget);
      expect(find.text('false'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) => widget is SelectableText && widget.data == command,
        ),
        findsOneWidget,
      );
      expect(find.textContaining('"paths": [\n'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a running group uses the inner name and fits a narrow phone', (
    tester,
  ) async {
    const call = ToolCall(
      name: 'tool_call',
      summary: '',
      status: ToolCallStatus.running,
      labels: [
        ToolLabel(
          name: 'plugin',
          text: 'A plugin tool with a very long descriptive name',
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => AppThemeScopes(child: child!),
        home: Scaffold(
          body: SizedBox(
            width: 250,
            child: ToolCallGroup(
              calls: [
                ToolCall(name: 'read_file', summary: ''),
                call,
              ],
            ),
          ),
        ),
      ),
    );
    expect(
      find.text('Running A plugin tool with a very long descriptive name…'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
