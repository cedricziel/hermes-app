import 'dart:async';
import 'dart:convert';
import 'dart:io' show FileSystemException;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_models.dart'
    show
        ApprovalRequest,
        AttachmentKind,
        SubagentStatus,
        UnsupportedKind,
        VaultKind;
import 'package:hermes_app/src/chat/chat_transport.dart';
import 'package:hermes_app/src/chat/gateway/gateway_rpc_client.dart';
import 'package:hermes_app/src/chat/gateway/hermes_gateway_transport.dart';
import 'package:hermes_app/src/chat/widgets/approval_card.dart';
import 'package:hermes_app/src/models/model_provider_option.dart';
import 'package:stream_channel/stream_channel.dart';

import 'support/fake_gateway.dart';

void main() {
  late FakeGateway gateway;
  late int connects;
  late HermesGatewayTransport transport;

  setUp(() {
    gateway = FakeGateway();
    connects = 0;
    transport = HermesGatewayTransport(
      connect: () async {
        connects++;
        return gateway.channel;
      },
    );
  });

  tearDown(() => transport.close());

  test('a socket that never finishes opening fails the send', () async {
    final stuck = HermesGatewayTransport(
      connect: () => Completer<StreamChannel<String>>().future,
      connectTimeout: const Duration(milliseconds: 50),
    );
    addTearDown(stuck.close);

    await expectLater(
      stuck.send(text: 'hi').toList().timeout(const Duration(seconds: 5)),
      throwsA(isA<GatewayConnectionClosed>()),
    );
  });

  test(
    'slash catalog uses the active profile and commands bypass prompts',
    () async {
      final commands = await transport.slashCommands(profile: 'work');
      expect(commands.map((c) => c.name), ['/help', '/model']);
      expect(gateway.requestOf('commands.catalog')['params'], {
        'profile': 'work',
      });

      final result = await transport.runSlashCommand(
        profile: 'work',
        command: '/help',
      );
      expect(result.threadId, 'stored-1');
      expect(result.output, 'Command output');
      expect(gateway.requestOf('slash.exec')['params'], {
        'session_id': 'rt-1',
        'command': 'help',
      });
      expect(gateway.methods, isNot(contains('prompt.submit')));
    },
  );

  test(
    'a slash answer with fields of another type reads them as absent',
    () async {
      gateway.slashResult = {
        'output': 7,
        'notice': ['x'],
        'display': 1,
      };
      final result = await transport.runSlashCommand(
        threadId: 'stored-3',
        command: '/help',
      );
      expect(result.output, '');
      expect(result.display, isNull);
    },
  );

  test('a skill command falls back to dispatch and returns a prompt', () async {
    gateway.slashNeedsDispatch = true;
    gateway.slashResult = {'type': 'skill', 'message': 'Use this skill'};
    final result = await transport.runSlashCommand(
      threadId: 'stored-2',
      command: '/review carefully',
    );
    expect(result.prompt, 'Use this skill');
    expect(gateway.requestOf('command.dispatch')['params'], {
      'session_id': 'rt-2',
      'name': 'review',
      'arg': 'carefully',
    });
  });

  test('an alias forwards arguments after its target', () async {
    gateway.slashNeedsDispatch = true;
    gateway.slashResults.addAll([
      {'type': 'alias', 'target': '/review --brief'},
      {'type': 'skill', 'message': 'Use this skill'},
    ]);
    final result = await transport.runSlashCommand(
      threadId: 'stored-2',
      command: '/quick carefully',
    );
    expect(result.prompt, 'Use this skill');
    final dispatches = gateway.requests
        .where((request) => request['method'] == 'command.dispatch')
        .toList();
    expect(dispatches.map((request) => request['params']), [
      {'session_id': 'rt-2', 'name': 'quick', 'arg': 'carefully'},
      {'session_id': 'rt-2', 'name': 'review', 'arg': '--brief carefully'},
    ]);
  });

  test('a prefill command returns the restored draft', () async {
    gateway.slashResult = {
      'type': 'prefill',
      'message': 'Previous prompt',
      'notice': 'Undid one turn',
    };
    final result = await transport.runSlashCommand(
      threadId: 'stored-2',
      command: '/undo',
    );
    expect(result.prefill, 'Previous prompt');
    expect(result.output, 'Undid one turn');
    expect(result.prompt, isNull);
    expect(gateway.methods, isNot(contains('prompt.submit')));
  });

  Future<List<ChatEvent>> reply({
    String? threadId,
    String? profile,
    String text = 'hi',
    List<OutgoingAttachment> attachments = const [],
    ModelChoice? model,
  }) => transport
      .send(
        threadId: threadId,
        profile: profile,
        text: text,
        attachments: attachments,
        model: model,
      )
      .toList();

  /// Runs a turn that [raise]s an approval or clarify request, calls [answer]
  /// on the transport while the turn waits, then completes the turn.
  Future<T> answerWhileRaising<T>(
    void Function(FakeGateway gateway, String sessionId) raise,
    Future<T> Function() answer,
  ) async {
    gateway.turn = raise;
    final done = Completer<void>();
    late T result;
    transport.send(text: 'hi').listen((e) async {
      if (e is ApprovalRequested ||
          e is ClarifyRequested ||
          e is VaultRequested ||
          e is UnsupportedRequested) {
        result = await answer();
        gateway.event('message.complete', 'rt-1', {
          'text': 'ok',
          'status': 'complete',
        });
      }
    }, onDone: done.complete);
    await done.future;
    return result;
  }

  void plainReply(FakeGateway g, String sid) {
    g.event('message.start', sid);
    g.event('message.delta', sid, {'text': 'Hel'});
    g.event('message.delta', sid, {'text': 'lo'});
    g.event('message.complete', sid, {'text': 'Hello', 'status': 'complete'});
  }

  test('a new thread is created, bound and the reply streamed', () async {
    gateway.turn = plainReply;

    final events = await reply(text: 'hi');

    expect(events.map((e) => e.runtimeType), [
      ThreadBound,
      ReplyStarted,
      ReplyDelta,
      ReplyDelta,
      ReplyCompleted,
    ]);
    expect((events[0] as ThreadBound).threadId, 'stored-1');
    expect(
      [(events[2] as ReplyDelta).text, (events[3] as ReplyDelta).text],
      ['Hel', 'lo'],
    );
    final completed = events.last as ReplyCompleted;
    expect(completed.text, 'Hello');
    expect(completed.failed, isFalse);
  });

  test('prompt.submit asks for a queue only when the send is queued', () async {
    gateway.turn = plainReply;

    await transport.send(text: 'first').toList();
    await transport
        .send(threadId: 'stored-1', text: 'second', queued: true)
        .toList();

    final submits = [
      for (final r in gateway.requests)
        if (r['method'] == 'prompt.submit') r['params'] as Map<String, Object?>,
    ];
    expect(submits, hasLength(2));
    expect(submits[0].containsKey('queued'), isFalse);
    expect(submits[1]['queued'], isTrue);
  });

  test(
    'a new thread sends create, then submit on the runtime session',
    () async {
      gateway.turn = plainReply;

      await reply(text: 'hi');

      expect(
        gateway.methods.where((method) => method != 'session.control.read'),
        ['client.capabilities', 'session.create', 'prompt.submit'],
      );
      expect(gateway.requestOf('prompt.submit')['params'], {
        'session_id': 'rt-1',
        'text': 'hi',
      });
    },
  );

  test(
    'a stored thread is resumed and submitted to under the runtime id',
    () async {
      gateway.turn = plainReply;

      final events = await reply(threadId: 'stored-2', text: 'again');

      expect(
        gateway.methods.where((method) => method != 'session.control.read'),
        ['client.capabilities', 'session.resume', 'prompt.submit'],
      );
      expect(gateway.requestOf('session.resume')['params'], {
        'session_id': 'stored-2',
        'source': 'hermes_app',
      });
      expect(gateway.requestOf('prompt.submit')['params'], {
        'session_id': 'rt-2',
        'text': 'again',
      });
      expect(events.whereType<ThreadBound>(), isEmpty);
      expect(events.last, isA<ReplyCompleted>());
    },
  );

  test(
    'overlapping stored IDs keep each owner runtime and model cache',
    () async {
      gateway.turn = plainReply;
      gateway.resumeResult = {'session_id': 'alpha-runtime'};
      await transport
          .send(
            threadId: 'shared',
            profile: 'alpha',
            text: 'hello',
            model: const ModelChoice('provider', 'model'),
          )
          .toList();
      gateway.resumeResult = {'session_id': 'beta-runtime'};
      await transport
          .send(
            threadId: 'shared',
            profile: 'beta',
            text: 'hello',
            model: const ModelChoice('provider', 'model'),
          )
          .toList();
      await transport.runSlashCommand(
        threadId: 'shared',
        profile: 'alpha',
        command: '/help',
      );
      expect(
        (gateway.requestOf('slash.exec')['params'] as Map)['session_id'],
        'alpha-runtime',
      );
      expect(
        gateway.requests.where((r) => r['method'] == 'config.set').length,
        2,
      );
      final alpha = transport.followUps('shared', profile: 'alpha').toList();
      final beta = transport.followUps('shared', profile: 'beta').toList();
      gateway.event('message.start', 'alpha-runtime');
      gateway.event('message.complete', 'alpha-runtime', {'text': 'alpha'});
      gateway.event('message.start', 'beta-runtime');
      gateway.event('message.complete', 'beta-runtime', {'text': 'beta'});
      gateway.drop();
      expect((await alpha).whereType<ReplyCompleted>().single.text, 'alpha');
      expect((await beta).whereType<ReplyCompleted>().single.text, 'beta');
    },
  );

  test(
    'stop targets only the selected owner of overlapping stored IDs',
    () async {
      gateway.resumeResult = {'session_id': 'alpha-runtime'};
      final alpha = transport
          .send(threadId: 'shared', profile: 'alpha', text: 'hello')
          .toList();
      await pumpEventQueue();
      gateway.resumeResult = {'session_id': 'beta-runtime'};
      final beta = transport
          .send(threadId: 'shared', profile: 'beta', text: 'hello')
          .toList();
      await pumpEventQueue();
      expect(await transport.stopReply('shared'), isFalse);
      expect(await transport.stopReply('shared', profile: 'alpha'), isTrue);
      expect(gateway.requestOf('session.interrupt')['params'], {
        'session_id': 'alpha-runtime',
      });
      gateway.event('message.complete', 'alpha-runtime', {'text': 'alpha'});
      gateway.event('message.complete', 'beta-runtime', {'text': 'beta'});
      await alpha;
      await beta;
    },
  );

  test('background turn reconnect retains owner profile', () async {
    gateway.turn = plainReply;
    gateway.resumeResult = {'session_id': 'alpha-runtime'};
    final second = FakeGateway()
      ..resumeResult = {
        'running': false,
        'messages': [
          {'role': 'assistant', 'text': 'background finished'},
        ],
      };
    var count = 0;
    final scoped = HermesGatewayTransport(
      connect: () async => count++ == 0 ? gateway.channel : second.channel,
    );
    addTearDown(scoped.close);
    await scoped
        .send(threadId: 'shared', profile: 'alpha', text: 'hello')
        .toList();
    final followed = <ChatEvent>[];
    final follow = scoped
        .followUps('shared', profile: 'alpha')
        .listen(followed.add);
    gateway.event('message.start', 'alpha-runtime');
    await pumpEventQueue();
    gateway.drop();
    await pumpEventQueue();
    // The stream stays open on the idle watch for the next turn Hermes chains.
    await follow.cancel();
    expect(
      followed.whereType<ReplyCompleted>().single.text,
      'background finished',
    );
    expect(second.requestOf('session.resume')['params'], {
      'session_id': 'shared',
      'profile': 'alpha',
      'source': 'hermes_app',
    });
  });

  test('replacement socket resumes with the original profile', () async {
    final second = FakeGateway()
      ..resumeResult = {
        'session_id': 'runtime-again',
        'running': false,
        'messages': [
          {'role': 'assistant', 'text': 'finished'},
        ],
      };
    gateway.turn = (g, _) => g.drop();
    var count = 0;
    final scoped = HermesGatewayTransport(
      connect: () async => count++ == 0 ? gateway.channel : second.channel,
    );
    addTearDown(scoped.close);
    final events = await scoped
        .send(threadId: 'shared', profile: 'alpha', text: 'hello')
        .toList();
    expect((events.last as ReplyCompleted).text, 'finished');
    expect(second.requestOf('session.resume')['params'], {
      'session_id': 'shared',
      'profile': 'alpha',
      'source': 'hermes_app',
    });
  });

  group('model choice', () {
    const opus = ModelChoice('anthropic', 'claude-opus-4', effort: 'high');

    List<Map<String, Object?>> configSets() => [
      for (final r in gateway.requests)
        if (r['method'] == 'config.set') r['params'] as Map<String, Object?>,
    ];

    test('a new thread is created with the chosen model and effort', () async {
      gateway.turn = plainReply;

      await reply(profile: 'work', model: opus);

      expect(gateway.requestOf('session.create')['params'], {
        'profile': 'work',
        'model': 'claude-opus-4',
        'provider': 'anthropic',
        'reasoning_effort': 'high',
        'source': 'hermes_app',
      });
      expect(configSets(), isEmpty);
    });

    test('a new thread without an effort leaves it to the server', () async {
      gateway.turn = plainReply;

      await reply(model: const ModelChoice('openai', 'gpt-5.1'));

      expect(gateway.requestOf('session.create')['params'], {
        'model': 'gpt-5.1',
        'provider': 'openai',
        'source': 'hermes_app',
      });
    });

    test(
      'a resumed thread switches model and effort before the prompt',
      () async {
        gateway.turn = plainReply;

        await reply(threadId: 'stored-2', model: opus);

        expect(
          gateway.methods.where((method) => method != 'session.control.read'),
          [
            'client.capabilities',
            'session.resume',
            'config.set',
            'config.set',
            'prompt.submit',
          ],
        );
        expect(configSets(), [
          {
            'session_id': 'rt-2',
            'key': 'model',
            'value': 'claude-opus-4 --provider anthropic --session',
            'confirm_expensive_model': true,
          },
          {'session_id': 'rt-2', 'key': 'reasoning', 'value': 'high'},
        ]);
      },
    );

    test('a thread is not switched again to the choice it runs', () async {
      gateway.turn = plainReply;

      await reply(model: opus);
      await reply(threadId: 'stored-1', model: opus);
      await reply(threadId: 'stored-2', model: opus);
      await reply(threadId: 'stored-2', model: opus);

      expect(configSets(), hasLength(2));
    });

    test('only the effort is sent when only the effort changed', () async {
      gateway.turn = plainReply;

      await reply(model: opus);
      await reply(
        threadId: 'stored-1',
        model: const ModelChoice('anthropic', 'claude-opus-4', effort: 'low'),
      );

      expect(configSets(), [
        {'session_id': 'rt-2', 'key': 'reasoning', 'value': 'low'},
      ]);
    });

    test('a resumed thread without a choice is left as it is', () async {
      gateway.turn = plainReply;

      await reply(threadId: 'stored-2');

      expect(configSets(), isEmpty);
    });
  });

  test('sessions name the app as their source, not the TUI', () async {
    gateway.turn = plainReply;

    await reply();
    await reply(threadId: 'stored-2');

    expect(
      gateway.requestOf('session.create')['params'],
      containsPair('source', 'hermes_app'),
    );
    expect(
      gateway.requestOf('session.resume')['params'],
      containsPair('source', 'hermes_app'),
    );
  });

  test('a new thread is created in the given profile', () async {
    gateway.turn = plainReply;

    await reply(profile: 'work');

    expect(gateway.requestOf('session.create')['params'], {
      'profile': 'work',
      'source': 'hermes_app',
    });
    expect(gateway.requestOf('prompt.submit')['params'], {
      'session_id': 'rt-1',
      'text': 'hi',
    });
  });

  test('a stored thread is resumed in the given profile', () async {
    gateway.turn = plainReply;

    await reply(threadId: 'stored-2', profile: 'work');

    expect(gateway.requestOf('session.resume')['params'], {
      'session_id': 'stored-2',
      'profile': 'work',
      'source': 'hermes_app',
    });
  });

  test('a session is created and resumed unscoped without a profile', () async {
    gateway.turn = plainReply;

    await reply();
    await reply(threadId: 'stored-2');

    expect(gateway.requestOf('session.create')['params'], {
      'source': 'hermes_app',
    });
    expect(gateway.requestOf('session.resume')['params'], {
      'session_id': 'stored-2',
      'source': 'hermes_app',
    });
  });

  test('tool calls map to a started and a finished event', () async {
    gateway.turn = (g, sid) {
      g.event('message.start', sid);
      g.event('tool.start', sid, {
        'tool_id': 'call_1',
        'name': 'terminal',
        'context': 'ls -la',
        'args': {'command': 'ls -la'},
      });
      g.event('tool.complete', sid, {
        'tool_id': 'call_1',
        'name': 'terminal',
        'result': {'output': 'a\nb', 'exit_code': 0, 'error': null},
        'duration_s': 1.25,
        'inline_diff': '+x',
      });
      g.event('message.complete', sid, {'text': 'done', 'status': 'complete'});
    };

    final events = await reply();

    final started = events.whereType<ToolStarted>().single;
    expect(started.id, 'call_1');
    expect(started.name, 'terminal');
    expect(started.summary, 'ls -la');
    expect(started.args, {'command': 'ls -la'});
    final finished = events.whereType<ToolFinished>().single;
    expect(finished.id, 'call_1');
    expect(finished.name, 'terminal');
    expect(finished.failed, isFalse);
    expect(finished.result, 'a\nb');
    expect(finished.resultData, {
      'output': 'a\nb',
      'exit_code': 0,
      'error': null,
    });
    expect(finished.diff, '+x');
    expect(finished.duration, const Duration(milliseconds: 1250));
  });

  test('subagent frames map to one upsert per child', () async {
    gateway.turn = (g, sid) {
      g.event('message.start', sid);
      g.event('subagent.start', sid, {
        'subagent_id': 'a1',
        'goal': 'Fix the retry double-call',
        'task_count': 2,
        'model': 'glm-5.3',
      });
      g.event('subagent.tool', sid, {
        'subagent_id': 'a1',
        'goal': 'Fix the retry double-call',
        'tool_name': 'terminal',
        'tool_preview': 'pytest tests/ingest -x',
      });
      g.event('subagent.complete', sid, {
        'subagent_id': 'a1',
        'goal': 'Fix the retry double-call',
        'status': 'completed',
        'summary': '44 passed',
        'duration_seconds': 123,
        'tool_count': 6,
      });
      g.event('message.complete', sid, {'text': 'done', 'status': 'complete'});
    };

    final events = await reply();

    final frames = events.whereType<SubagentUpdated>().toList();
    expect(frames, hasLength(3));
    expect(frames[0].subagent.id, 'a1');
    expect(frames[0].subagent.status, SubagentStatus.running);
    expect(frames[0].subagent.model, 'glm-5.3');
    expect(frames[1].subagent.lastTool, 'terminal');
    expect(frames[1].subagent.lastToolPreview, 'pytest tests/ingest -x');
    expect(frames[2].subagent.status, SubagentStatus.completed);
    expect(frames[2].subagent.summary, '44 passed');
    expect(frames[2].subagent.duration, const Duration(seconds: 123));
  });

  test('a subagent frame without an id shows nothing', () async {
    gateway.turn = (g, sid) {
      g.event('message.start', sid);
      g.event('subagent.start', sid, {'goal': 'no id'});
      g.event('message.complete', sid, {'text': 'done', 'status': 'complete'});
    };

    final events = await reply();

    expect(events.whereType<SubagentUpdated>(), isEmpty);
  });

  test('a tool the model is still writing maps to a preparing event', () async {
    gateway.turn = (g, sid) {
      g.event('message.start', sid);
      g.event('tool.generating', sid, {'name': 'terminal'});
      g.event('message.complete', sid, {'text': 'done', 'status': 'complete'});
    };

    final events = await reply();

    expect(events.whereType<ToolPreparing>().single.name, 'terminal');
  });

  test('reasoning events map to reasoning updates', () async {
    gateway.turn = (g, sid) {
      g.event('message.start', sid);
      g.event('reasoning.delta', sid, {'text': 'Hmm, '});
      g.event('reasoning.delta', sid, {'text': 'ok.'});
      g.event('reasoning.available', sid, {'text': 'Hmm, ok.'});
      g.event('message.complete', sid, {'text': 'done', 'status': 'complete'});
    };

    final events = await reply();

    final updates = events.whereType<ReasoningUpdated>().toList();
    expect(updates.map((e) => (e.text, e.fallback)), [
      ('Hmm, ', false),
      ('ok.', false),
      ('Hmm, ok.', true),
    ]);
  });

  test('an interim event maps to a checkpoint', () async {
    gateway.turn = (g, sid) {
      g.event('message.start', sid);
      g.event('message.delta', sid, {'text': 'Hey!'});
      g.event('message.interim', sid, {
        'text': 'Hey!',
        'already_streamed': true,
      });
      g.event('message.complete', sid, {'text': '', 'status': 'complete'});
    };

    final events = await reply();

    expect(events.whereType<ReplyCheckpoint>().single.text, 'Hey!');
  });

  test('a final text sent as content parts is joined', () async {
    gateway.turn = (g, sid) {
      g.event('message.start', sid);
      g.event('message.complete', sid, {
        'text': [
          {'type': 'text', 'text': 'Hel'},
          {'type': 'output_text', 'output_text': 'lo'},
          '!',
          {'type': 'image_url'},
        ],
        'status': 'complete',
      });
    };

    final events = await reply();

    expect(events.whereType<ReplyCompleted>().single.text, 'Hello!');
  });

  test('a command that exited non-zero is a failed tool', () async {
    gateway.turn = (g, sid) {
      g.event('tool.complete', sid, {
        'name': 'terminal',
        'result': {'output': 'failing', 'exit_code': 3, 'error': null},
      });
      g.event('message.complete', sid, {'text': 'x', 'status': 'complete'});
    };

    final finished = (await reply()).whereType<ToolFinished>().single;

    expect(finished.failed, isTrue);
    expect(finished.interrupted, isFalse);
  });

  test('a command killed by stopping the reply is interrupted', () async {
    gateway.turn = (g, sid) {
      g.event('tool.complete', sid, {
        'name': 'terminal',
        'result': {
          'output': '[Command interrupted]',
          'exit_code': 130,
          'error': null,
        },
      });
      g.event('message.complete', sid, {'text': '', 'status': 'interrupted'});
    };

    final finished = (await reply()).whereType<ToolFinished>().single;

    expect(finished.interrupted, isTrue);
    expect(finished.failed, isFalse);
  });

  test('a tool result carrying an error is a failed tool', () async {
    gateway.turn = (g, sid) {
      g.event('tool.complete', sid, {
        'name': 'terminal',
        'result': {'output': '', 'exit_code': -1, 'error': 'timed out'},
      });
      g.event('message.complete', sid, {'text': 'x', 'status': 'complete'});
    };

    final events = await reply();

    expect(events.whereType<ToolFinished>().single.failed, isTrue);
  });

  test('the dashboard\'s title for the thread is forwarded', () async {
    gateway.turn = (g, sid) {
      g.event('session.title', sid, {
        'session_id': 'stored-1',
        'title': 'Greeting',
      });
      g.event('message.complete', sid, {'text': 'x', 'status': 'complete'});
    };

    final events = await reply();

    expect(events.whereType<ThreadTitled>().single.title, 'Greeting');
  });

  test('a turn that ends in error completes as failed', () async {
    gateway.turn = (g, sid) => g.event('message.complete', sid, {
      'text': 'provider unavailable',
      'status': 'error',
    });

    final events = await reply();

    final completed = events.last as ReplyCompleted;
    expect(completed.failed, isTrue);
    expect(completed.text, 'provider unavailable');
  });

  test('events of other sessions and unmodelled events are dropped', () async {
    gateway.turn = (g, sid) {
      g.event('sessions.changed', '');
      g.event('message.delta', 'someone-else', {'text': 'not mine'});
      g.event('session.usage', sid, {
        'usage': {'input': 1},
      });
      g.event('notification.show', sid, {
        'text': 'credits low',
        'level': 'warn',
        'kind': 'sticky',
      });
      g.event('unknown.event', sid);
      g.event('message.delta', sid, {'text': 'mine'});
      g.event('message.complete', 'someone-else', {'text': 'not mine'});
      g.event('message.complete', sid, {'text': 'mine', 'status': 'complete'});
    };

    final events = await reply();

    expect(events.map((e) => e.runtimeType), [
      ThreadBound,
      SessionUsageUpdated,
      NoticeShown,
      ReplyDelta,
      ReplyCompleted,
    ]);
    expect(events.whereType<SessionUsageUpdated>().single.snapshot?.input, 1);
    expect(events.whereType<NoticeShown>().single.notice.text, 'credits low');
    expect(events.whereType<ReplyDelta>().single.text, 'mine');
  });

  test('session state and thinking notices reach the reply', () async {
    gateway.turn = (g, sid) {
      g.event('session.info', sid, {'model': 'm'});
      g.event('thinking.delta', sid, {'text': '( •_•) analyzing...'});
      g.event('message.complete', sid, {'text': 'mine', 'status': 'complete'});
    };

    final events = await reply();

    expect(events.map((e) => e.runtimeType), [
      ThreadBound,
      SessionInfo,
      ReplyStatus,
      ReplyCompleted,
    ]);
    expect((events[1] as SessionInfo).running, isNull);
    expect((events[2] as ReplyStatus).text, isEmpty);
  });

  test('nothing connects until the reply is listened to', () async {
    final stream = transport.send(text: 'hi');
    await pumpEventQueue();

    expect(connects, 0);

    gateway.turn = plainReply;
    await stream.toList();

    expect(connects, 1);
  });

  test('the connection is reused across sends', () async {
    gateway.turn = plainReply;

    await reply(text: 'one');
    await reply(text: 'two');

    expect(connects, 1);
    expect(
      gateway.methods.where((method) => method != 'session.control.read'),
      [
        'client.capabilities',
        'session.create',
        'prompt.submit',
        'session.create',
        'prompt.submit',
      ],
    );
  });

  test('a send after the socket dropped opens a new connection', () async {
    final second = FakeGateway()..turn = plainReply;
    final gateways = [gateway, second];
    transport = HermesGatewayTransport(
      connect: () async => gateways[connects++].channel,
    );
    gateway.turn = plainReply;
    await reply();
    gateway.drop();
    await pumpEventQueue();

    await reply();

    expect(connects, 2);
    expect(second.methods.where((method) => method != 'session.control.read'), [
      'client.capabilities',
      'session.create',
      'prompt.submit',
    ]);
  });

  test('a failed connection attempt is retried within the send', () async {
    var attempts = 0;
    transport = HermesGatewayTransport(
      connect: () async {
        if (attempts++ == 0) throw StateError('unreachable');
        return gateway.channel;
      },
    );
    gateway.turn = plainReply;

    final events = await reply();

    expect(events.last, isA<ReplyCompleted>());
    expect(attempts, 2);
  });

  test('the socket dropping mid-reply fails the stream', () async {
    // A server that never answers again: the reconnect waits out its window.
    transport = HermesGatewayTransport(
      connect: () async {
        connects++;
        return gateway.channel;
      },
      reconnectWindow: const Duration(milliseconds: 200),
    );
    gateway.turn = (g, sid) {
      g.event('message.start', sid);
      g.event('message.delta', sid, {'text': 'Hel'});
      g.drop();
    };
    final seen = <ChatEvent>[];

    await expectLater(
      transport.send(text: 'hi').forEach(seen.add),
      throwsA(isA<GatewayConnectionClosed>()),
    );

    expect(seen.last, isA<ReplyDelta>());
  });

  test('an error from the gateway fails the stream', () async {
    gateway.resumeResult = null;

    await expectLater(
      reply(threadId: 'gone'),
      throwsA(isA<GatewayRpcException>()),
    );
  });

  group('a profile that no longer exists', () {
    setUp(() => gateway.sessionErrorCode = 4064);

    test('fails a new thread with ProfileUnavailableException', () async {
      await expectLater(
        reply(profile: 'gone'),
        throwsA(isA<ProfileUnavailableException>()),
      );

      expect(gateway.methods, isNot(contains('prompt.submit')));
    });

    test('fails a resumed thread with ProfileUnavailableException', () async {
      await expectLater(
        reply(threadId: 'stored-2', profile: 'gone'),
        throwsA(isA<ProfileUnavailableException>()),
      );

      expect(gateway.methods, isNot(contains('prompt.submit')));
    });

    test('is not retried and keeps the connection usable', () async {
      await expectLater(
        reply(profile: 'gone'),
        throwsA(isA<ProfileUnavailableException>()),
      );
      gateway.sessionErrorCode = null;
      gateway.turn = plainReply;

      final events = await reply(profile: 'work');

      expect(events.last, isA<ReplyCompleted>());
      expect(gateway.methods.where((m) => m == 'session.create'), hasLength(2));
      expect(connects, 1);
    });

    test('does not leak the gateway message', () async {
      final error = await reply(profile: 'gone')
          .then<Object?>((_) => null, onError: (Object e) => e);

      expect(error.toString(), isNot(contains('gone')));
    });

    test('another error code stays a GatewayRpcException', () async {
      gateway.sessionErrorCode = 4007;

      await expectLater(
        reply(profile: 'gone'),
        throwsA(isA<GatewayRpcException>()),
      );
    });
  });

  test('a rejected prompt fails the stream instead of hanging', () async {
    gateway.rejectSubmit = true;

    await expectLater(
      reply().timeout(const Duration(seconds: 2)),
      throwsA(isA<GatewayRpcException>()),
    );
  });

  test('cancelling right after the thread is bound ends cleanly', () async {
    gateway.turn = plainReply;
    final bound = Completer<void>();
    final subscription = transport.send(text: 'hi').listen((event) {
      if (event is ThreadBound) bound.complete();
    });
    await bound.future;

    await subscription.cancel().timeout(const Duration(seconds: 2));
  });

  test('closing the transport closes the socket', () async {
    gateway.turn = plainReply;
    await reply();

    await transport.close();

    await expectLater(gateway.closedByClient, completes);
  });

  test(
    'a reply running when the transport closes does not reconnect',
    () async {
      var opened = 0;
      final closing = HermesGatewayTransport(
        connect: () async {
          opened++;
          return gateway.channel;
        },
        sleep: (_) async {},
      );
      addTearDown(closing.close);
      final ended = Completer<void>();
      closing
          .send(text: 'hi')
          .listen((_) {}, onError: (_) {}, onDone: ended.complete);
      while (!gateway.methods.contains('prompt.submit')) {
        await Future<void>.delayed(Duration.zero);
      }

      await closing.close();
      await ended.future.timeout(const Duration(seconds: 5));

      expect(opened, 1);
    },
  );

  test('a reply running when the transport closes retries nothing', () async {
    final sleeps = <Duration>[];
    final closing = HermesGatewayTransport(
      connect: () async => gateway.channel,
      sleep: (delay) async => sleeps.add(delay),
    );
    addTearDown(closing.close);
    final ended = Completer<void>();
    closing
        .send(text: 'hi')
        .listen((_) {}, onError: (_) {}, onDone: ended.complete);
    while (!gateway.methods.contains('prompt.submit')) {
      await Future<void>.delayed(Duration.zero);
    }

    await closing.close();
    await ended.future.timeout(const Duration(seconds: 5));

    expect(sleeps, isEmpty);
  });

  test('a socket that finishes opening after close is closed', () async {
    final opening = Completer<StreamChannel<String>>();
    final closing = HermesGatewayTransport(connect: () => opening.future);
    addTearDown(closing.close);
    final failure = closing.send(text: 'hi').toList();
    final failed = expectLater(
      failure,
      throwsA(isA<GatewayConnectionClosed>()),
    );
    await Future<void>.delayed(Duration.zero);

    await closing.close();
    opening.complete(gateway.channel);

    await failed;
    await expectLater(gateway.closedByClient, completes);
    expect(gateway.methods, isEmpty);
  });

  group('agent input requests', () {
    const approvalPayload = {
      'request_id': 'r1',
      'command': 'rm -rf build',
      'description': 'delete files',
      'choices': ['once', 'session', 'deny'],
      'tool_name': 'terminal',
    };

    test('an approval request becomes an event', () async {
      gateway.turn = (g, sid) {
        g.event('approval.request', sid, approvalPayload);
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      final events = await reply();

      final request = events.whereType<ApprovalRequested>().single.request;
      expect(request.requestId, 'r1');
      expect(request.command, 'rm -rf build');
      expect(request.description, 'delete files');
      expect(request.choices, ['once', 'session', 'deny']);
      expect(request.toolName, 'terminal');
    });

    for (final (label, choices) in <(String, Object?)>[
      ('absent', null),
      ('empty', <String>[]),
      ('malformed', 'once'),
    ]) {
      test('an approval with $label choices still becomes an event, and the '
          'card falls back to its own buttons', () async {
        final payload = {...approvalPayload}..remove('choices');
        if (choices != null) payload['choices'] = choices;
        gateway.turn = (g, sid) {
          g.event('approval.request', sid, payload);
          g.event('message.complete', sid, {
            'text': 'ok',
            'status': 'complete',
          });
        };

        final events = await reply();

        final request = events.whereType<ApprovalRequested>().single.request;
        expect(request.requestId, 'r1');
        expect(request.command, 'rm -rf build');
        expect(request.choices, isEmpty);
      });
    }

    test('an approval without choices can be answered once', () async {
      final payload = {...approvalPayload}..remove('choices');

      final accepted = await answerWhileRaising(
        (g, sid) => g.event('approval.request', sid, payload),
        () => transport.answerApproval('r1', 'once'),
      );

      expect(accepted, isTrue);
      expect(gateway.requestOf('approval.respond')['params'], {
        'session_id': 'rt-1',
        'request_id': 'r1',
        'choice': 'once',
      });
    });

    test('a single clarify question becomes a one-question request', () async {
      gateway.turn = (g, sid) {
        g.event('clarify.request', sid, {
          'request_id': 'r2',
          'question': 'Which colour?',
          'choices': ['red', 'blue'],
        });
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      final events = await reply();

      final request = events.whereType<ClarifyRequested>().single.request;
      expect(request.batch, isFalse);
      expect(request.questions.single.qid, '');
      expect(request.questions.single.question, 'Which colour?');
      expect(request.questions.single.choices, ['red', 'blue']);
      expect(request.questions.single.multiSelect, isFalse);
    });

    test('an open-ended multi-select batch keeps each question', () async {
      gateway.turn = (g, sid) {
        g.event('clarify.request', sid, {
          'request_id': 'r3',
          'questions': [
            {
              'qid': 'a',
              'question': 'Name?',
              'choices': null,
              'multi_select': false,
            },
            {
              'qid': 'b',
              'question': 'Toppings?',
              'choices': ['ham', 'olives'],
              'multi_select': true,
            },
          ],
        });
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      final events = await reply();

      final request = events.whereType<ClarifyRequested>().single.request;
      expect(request.batch, isTrue);
      expect(request.questions.map((q) => q.qid), ['a', 'b']);
      expect(request.questions[0].choices, isEmpty);
      expect(request.questions[1].multiSelect, isTrue);
    });

    test('an expire event becomes InputRequestExpired', () async {
      gateway.turn = (g, sid) {
        g.event('clarify.expire', sid, {'request_id': 'r2'});
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      final events = await reply();

      expect(events.whereType<InputRequestExpired>().single.requestId, 'r2');
    });

    test('a secret request becomes an unsupported request', () async {
      gateway.turn = (g, sid) {
        g.event('secret.request', sid, {
          'request_id': 'r5',
          'prompt': 'Enter the key',
          'env_var': 'SERVICE_API_KEY',
          'metadata': {'service': 'example'},
        });
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      final events = await reply();

      final request = events.whereType<UnsupportedRequested>().single.request;
      expect(request.requestId, 'r5');
      expect(request.kind, UnsupportedKind.secret);
    });

    test('a sudo request becomes an unsupported request', () async {
      gateway.turn = (g, sid) {
        g.event('sudo.request', sid, {'request_id': 'r6'});
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      final events = await reply();

      final request = events.whereType<UnsupportedRequested>().single.request;
      expect(request.requestId, 'r6');
      expect(request.kind, UnsupportedKind.sudo);
    });

    test('nothing is sent for a secret or sudo request', () async {
      gateway.turn = (g, sid) {
        g.event('secret.request', sid, {'request_id': 'r5'});
        g.event('sudo.request', sid, {'request_id': 'r6'});
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      await reply();

      expect(
        gateway.methods.where((method) => method != 'session.control.read'),
        ['client.capabilities', 'session.create', 'prompt.submit'],
      );
    });

    test('secret and sudo expire events end the request', () async {
      gateway.turn = (g, sid) {
        g.event('secret.expire', sid, {'request_id': 'r5'});
        g.event('sudo.expire', sid, {'request_id': 'r6'});
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      final events = await reply();

      expect(events.whereType<InputRequestExpired>().map((e) => e.requestId), [
        'r5',
        'r6',
      ]);
    });

    /// Runs a turn that raises [payload] as [event], calls [answer] on the
    /// transport while the turn waits, then completes the turn.
    Future<T> answerWhileWaiting<T>(
      String event,
      Map<String, Object?> payload,
      Future<T> Function() answer,
    ) => answerWhileRaising((g, sid) => g.event(event, sid, payload), answer);

    test('an approval is answered on the runtime session', () async {
      final accepted = await answerWhileWaiting(
        'approval.request',
        approvalPayload,
        () => transport.answerApproval('r1', 'once'),
      );

      expect(accepted, isTrue);
      expect(gateway.requestOf('approval.respond')['params'], {
        'session_id': 'rt-1',
        'request_id': 'r1',
        'choice': 'once',
      });
    });

    test('an approval nothing is waiting on reports not accepted', () async {
      gateway.approvalsResolved = 0;

      final accepted = await answerWhileWaiting(
        'approval.request',
        approvalPayload,
        () => transport.answerApproval('r1', 'once'),
      );

      expect(accepted, isFalse);
    });

    test('an approval answered after its turn ended sends nothing', () async {
      gateway.turn = (g, sid) {
        g.event('approval.request', sid, approvalPayload);
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };
      await reply();

      expect(await transport.answerApproval('r1', 'once'), isFalse);
      expect(gateway.methods, isNot(contains('approval.respond')));
    });

    test('a turn ending keeps the requests of a turn still open', () async {
      Map<String, Object?> approval(String id) => {
        ...approvalPayload,
        'request_id': id,
      };
      final sawFirst = Completer<void>();
      final sawSecond = Completer<void>();
      late final StreamSubscription<ChatEvent> first;
      first = transport.send(threadId: 'stored-2', text: 'a').listen((e) {
        if (e is ApprovalRequested && !sawFirst.isCompleted) {
          first.pause();
          sawFirst.complete();
        }
      });
      transport.send(threadId: 'stored-2', text: 'b').listen((e) {
        if (e is ApprovalRequested && e.request.requestId == 'r2') {
          sawSecond.complete();
        }
      }, onError: (_) {}); // the still-open turn ends with the teardown
      while (gateway.methods.where((m) => m == 'prompt.submit').length < 2) {
        await Future<void>.delayed(Duration.zero);
      }

      // Both turns share the runtime session; the first has taken r1 and is
      // paused, so r2 reaches only the second turn's registrations.
      gateway.event('approval.request', 'rt-2', approval('r1'));
      await sawFirst.future;
      gateway.event('approval.request', 'rt-2', approval('r2'));
      await sawSecond.future;
      await first.cancel();

      expect(await transport.answerApproval('r2', 'once'), isTrue);
      expect(gateway.requestOf('approval.respond')['params'], {
        'session_id': 'rt-2',
        'request_id': 'r2',
        'choice': 'once',
      });
    });

    test('an approval for an unknown request sends nothing', () async {
      expect(await transport.answerApproval('nope', 'once'), isFalse);
      expect(gateway.requests, isEmpty);
    });

    test('a clarify answer carries the request id and no session', () async {
      final accepted = await answerWhileWaiting('clarify.request', {
        'request_id': 'r2',
        'question': 'Which colour?',
      }, () => transport.answerClarify('r2', ['blue']));

      expect(accepted, isTrue);
      expect(gateway.requestOf('clarify.respond')['params'], {
        'request_id': 'r2',
        'answer': 'blue',
      });
    });

    test('a batch answer names its question', () async {
      await answerWhileWaiting('clarify.request', {
        'request_id': 'r3',
        'questions': <Object?>[],
      }, () => transport.answerClarify('r3', ['ham'], questionId: 'b'));

      expect(
        (gateway.requestOf('clarify.respond')['params'] as Map)['question_id'],
        'b',
      );
    });

    test('a multi-select answer is a JSON array in a string', () async {
      await answerWhileWaiting(
        'clarify.request',
        {'request_id': 'r2', 'question': 'Toppings?', 'multi_select': true},
        () =>
            transport.answerClarify('r2', ['ham', 'olives'], multiSelect: true),
      );

      expect(
        (gateway.requestOf('clarify.respond')['params'] as Map)['answer'],
        '["ham","olives"]',
      );
    });

    test('skipping sends an empty answer', () async {
      await answerWhileWaiting('clarify.request', {
        'request_id': 'r2',
        'question': 'Which colour?',
      }, () => transport.answerClarify('r2', const []));

      expect(
        (gateway.requestOf('clarify.respond')['params'] as Map)['answer'],
        '',
      );
    });

    test('an expired clarify request reports not accepted', () async {
      gateway.clarifyStatus = 'expired';

      final accepted = await answerWhileWaiting('clarify.request', {
        'request_id': 'r2',
        'question': 'Which colour?',
      }, () => transport.answerClarify('r2', ['blue']));

      expect(accepted, isFalse);
    });
  });

  group('server-to-client requests', () {
    // As tui_gateway's `_approval_request_payload` sends it.
    const approvalParams = {
      'request_id': 'q1',
      'command': 'rm -rf build',
      'description': 'delete files',
      'pattern_key': 'recursive delete',
      'pattern_keys': ['recursive delete'],
      'allow_permanent': false,
      'allow_session': true,
      'choices': ['once', 'session', 'deny'],
    };

    /// Runs a turn that raises [method] as a server-to-client request with
    /// the id [id], calls [answer] while the turn waits, then completes it.
    Future<T> answerWhileWaiting<T>(
      String id,
      String method,
      Map<String, Object?> params,
      Future<T> Function() answer,
    ) => answerWhileRaising(
      (g, sid) => g.serverRequest(id, method, sid, params),
      answer,
    );

    test(
      'a pending bridge in the resume snapshot is dispatched once',
      () async {
        var calls = 0;
        final scoped = HermesGatewayTransport(
          connect: gateway.connect,
          sleep: (_) async {},
        );
        addTearDown(scoped.close);
        scoped.registerServerRequestHandler('theme.pick', (
          request,
          connection,
        ) async {
          calls++;
          return const {'cancelled': true};
        });
        gateway.turn = (g, sid) {
          g.event('message.start', sid);
        };
        final done = scoped
            .send(text: 'hi', threadId: 'stored-1', profile: 'default')
            .toList();
        await pumpEventQueue();

        gateway.resumeResult = {
          'session_id': 'rt-1',
          'running': true,
          'open_requests': [
            {
              'id': 'srq-p',
              'method': 'theme.pick',
              'params': {'session_id': 'rt-1', 'picker': 'mode'},
            },
          ],
        };
        gateway.openRequests = [
          {
            'id': 'srq-p',
            'method': 'theme.pick',
            'params': {'session_id': 'rt-1', 'picker': 'mode'},
          },
        ];
        gateway.drop();
        await pumpEventQueue();

        expect(calls, 1);

        gateway.event('message.complete', 'rt-1', {
          'text': 'ok',
          'status': 'complete',
        });
        await done;
      },
    );

    test('a pending bridge in session.resume is dispatched on send', () async {
      var calls = 0;
      final scoped = HermesGatewayTransport(
        connect: gateway.connect,
        sleep: (_) async {},
      );
      addTearDown(scoped.close);
      scoped.registerServerRequestHandler('theme.pick', (
        request,
        connection,
      ) async {
        calls++;
        return const {'cancelled': true};
      });
      gateway.resumeResult = {
        'session_id': 'rt-1',
        'session_key': 'stored-1',
        'open_requests': [
          {
            'id': 'srq-s',
            'method': 'theme.pick',
            'params': {'session_id': 'rt-1', 'picker': 'mode'},
          },
        ],
      };
      gateway.turn = (g, sid) {
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      await scoped
          .send(text: 'hi', threadId: 'stored-1', profile: 'default')
          .toList();
      await pumpEventQueue();

      expect(calls, 1);
      expect(
        gateway.responses.where((response) => response['id'] == 'srq-s'),
        hasLength(1),
      );
    });

    test('a resumed bridge sees the runtime it was resumed into', () async {
      var calls = 0;
      final mismatches = <String>[];
      final scoped = HermesGatewayTransport(
        connect: gateway.connect,
        sleep: (_) async {},
      );
      addTearDown(scoped.close);
      scoped.registerServerRequestHandler('theme.pick', (
        request,
        connection,
      ) async {
        calls++;
        final current = scoped.runtimeSessionOf('stored-1', profile: 'default');
        if (current != request.sessionId) {
          mismatches.add('${request.sessionId} != $current');
        }
        return const {'cancelled': true};
      });
      gateway.turn = (g, sid) {
        g.event('message.start', sid);
      };
      final done = scoped
          .send(text: 'hi', threadId: 'stored-1', profile: 'default')
          .toList();
      await pumpEventQueue();

      final first = {
        'session_id': 'rt-2',
        'session_key': 'stored-1',
        'running': true,
        'open_requests': [
          {
            'id': 'srq-b',
            'method': 'theme.pick',
            'params': {'session_id': 'rt-2', 'picker': 'mode'},
          },
        ],
      };
      gateway.resumeResult = first;
      gateway.openRequests = const [];
      gateway.beforeResumeAnswer = (g) {
        g.beforeResumeAnswer = null;
        g.resumeResult = {
          'session_id': 'rt-3',
          'session_key': 'stored-1',
          'running': true,
          'open_requests': [
            {
              'id': 'srq-b',
              'method': 'theme.pick',
              'params': {'session_id': 'rt-3', 'picker': 'mode'},
            },
          ],
        };
        g.openRequests = [
          {
            'id': 'srq-b',
            'method': 'theme.pick',
            'params': {'session_id': 'rt-3', 'picker': 'mode'},
          },
        ];
      };
      gateway.drop();
      await pumpEventQueue();

      expect(calls, 1);
      expect(mismatches, isEmpty);

      gateway.event('message.complete', 'rt-3', {
        'text': 'ok',
        'status': 'complete',
      });
      await done;
    });

    test('a bridge replayed and then delivered live runs once', () async {
      var calls = 0;
      final scoped = HermesGatewayTransport(
        connect: gateway.connect,
        sleep: (_) async {},
      );
      addTearDown(scoped.close);
      scoped.registerServerRequestHandler('theme.pick', (
        request,
        connection,
      ) async {
        calls++;
        return const {'cancelled': true};
      });
      gateway.resumeResult = {
        'session_id': 'rt-1',
        'session_key': 'stored-1',
        'running': true,
        'open_requests': [
          {
            'id': 'srq-d',
            'method': 'theme.pick',
            'params': {'session_id': 'rt-1', 'picker': 'mode'},
          },
        ],
      };
      gateway.openRequests = [
        {
          'id': 'srq-d',
          'method': 'theme.pick',
          'params': {'session_id': 'rt-1', 'picker': 'mode'},
        },
      ];
      gateway.turn = (g, sid) {
        g.event('message.start', sid);
      };
      final done = scoped
          .send(text: 'hi', threadId: 'stored-1', profile: 'default')
          .toList();
      await pumpEventQueue();
      expect(calls, 1);

      gateway.serverRequest('srq-d', 'theme.pick', 'rt-1', {'picker': 'mode'});
      await pumpEventQueue();

      expect(calls, 1);
      gateway.event('message.complete', 'rt-1', {
        'text': 'ok',
        'status': 'complete',
      });
      await done;
    });

    test('a live bridge replayed after a drop runs once', () async {
      var calls = 0;
      final scoped = HermesGatewayTransport(
        connect: gateway.connect,
        sleep: (_) async {},
      );
      addTearDown(scoped.close);
      scoped.registerServerRequestHandler('theme.pick', (
        request,
        connection,
      ) async {
        calls++;
        return const {'cancelled': true};
      });
      gateway.turn = (g, sid) {
        g.serverRequest('srq-l', 'theme.pick', sid, {'picker': 'mode'});
        g.event('message.start', sid);
      };
      final done = scoped
          .send(text: 'hi', threadId: 'stored-1', profile: 'default')
          .toList();
      await pumpEventQueue();
      expect(calls, 1);

      gateway.resumeResult = {
        'session_id': 'rt-1',
        'running': true,
        'open_requests': [
          {
            'id': 'srq-l',
            'method': 'theme.pick',
            'params': {'session_id': 'rt-1', 'picker': 'mode'},
          },
        ],
      };
      gateway.openRequests = [
        {
          'id': 'srq-l',
          'method': 'theme.pick',
          'params': {'session_id': 'rt-1', 'picker': 'mode'},
        },
      ];
      final answeredBefore = gateway.responses
          .where((response) => response['id'] == 'srq-l')
          .length;
      gateway.drop();
      await pumpEventQueue();

      expect(calls, 1);
      expect(
        gateway.responses.where((response) => response['id'] == 'srq-l'),
        hasLength(answeredBefore + 1),
      );

      gateway.event('message.complete', 'rt-1', {
        'text': 'ok',
        'status': 'complete',
      });
      await done;
    });

    test(
      'a bridge still running at a drop answers on the new socket',
      () async {
        final gate = Completer<void>();
        var calls = 0;
        final scoped = HermesGatewayTransport(
          connect: gateway.connect,
          sleep: (_) async {},
        );
        addTearDown(scoped.close);
        scoped.registerServerRequestHandler('theme.pick', (
          request,
          connection,
        ) async {
          calls++;
          await gate.future;
          return const {'cancelled': true};
        });
        gateway.turn = (g, sid) {
          g.serverRequest('srq-r', 'theme.pick', sid, {'picker': 'mode'});
          g.event('message.start', sid);
        };
        final done = scoped
            .send(text: 'hi', threadId: 'stored-1', profile: 'default')
            .toList();
        await pumpEventQueue();
        expect(calls, 1);

        gateway.resumeResult = {
          'session_id': 'rt-1',
          'running': true,
          'open_requests': [
            {
              'id': 'srq-r',
              'method': 'theme.pick',
              'params': {'session_id': 'rt-1', 'picker': 'mode'},
            },
          ],
        };
        gateway.openRequests = [
          {
            'id': 'srq-r',
            'method': 'theme.pick',
            'params': {'session_id': 'rt-1', 'picker': 'mode'},
          },
        ];
        gateway.drop();
        await pumpEventQueue();

        gate.complete();
        await pumpEventQueue();

        expect(calls, 1);
        expect(
          gateway.responses.where((response) => response['id'] == 'srq-r'),
          hasLength(1),
        );

        gateway.event('message.complete', 'rt-1', {
          'text': 'ok',
          'status': 'complete',
        });
        await done;
      },
    );

    test(
      'a resume snapshot with an approval still answers its bridge',
      () async {
        var calls = 0;
        final scoped = HermesGatewayTransport(
          connect: gateway.connect,
          sleep: (_) async {},
        );
        addTearDown(scoped.close);
        scoped.registerServerRequestHandler('theme.pick', (
          request,
          connection,
        ) async {
          calls++;
          return const {'cancelled': true};
        });
        gateway.resumeResult = {
          'session_id': 'rt-1',
          'session_key': 'stored-1',
          'running': true,
          'open_requests': [
            {
              'id': 'srq-approval',
              'method': 'approval',
              'params': {'session_id': 'rt-1'},
            },
            {
              'id': 'srq-mixed',
              'method': 'theme.pick',
              'params': {'session_id': 'rt-1', 'picker': 'mode'},
            },
          ],
        };
        gateway.turn = (g, sid) {
          g.event('message.complete', sid, {
            'text': 'ok',
            'status': 'complete',
          });
        };

        await scoped
            .send(text: 'hi', threadId: 'stored-1', profile: 'default')
            .toList();
        await pumpEventQueue();

        expect(calls, 1);
        expect(
          gateway.responses.where((response) => response['id'] == 'srq-mixed'),
          isNotEmpty,
        );
      },
    );

    test('a cached window answer is rechecked before a replay', () async {
      var allow = true;
      var calls = 0;
      final scoped = HermesGatewayTransport(
        connect: gateway.connect,
        sleep: (_) async {},
      );
      addTearDown(scoped.close);
      scoped.registerServerRequestHandler('window.read', (
        request,
        connection,
      ) async {
        calls++;
        return const {'value': '{"platform":"macos"}'};
      }, stillApplies: (_, _) => allow);
      gateway.turn = (g, sid) {
        g.serverRequest('srq-meta', 'window.read', sid);
        g.event('message.start', sid);
      };
      final done = scoped
          .send(text: 'hi', threadId: 'stored-1', profile: 'default')
          .toList();
      await pumpEventQueue();
      expect(calls, 1);

      allow = false;
      gateway.resumeResult = {
        'session_id': 'rt-1',
        'running': true,
        'open_requests': [
          {
            'id': 'srq-meta',
            'method': 'window.read',
            'params': {'session_id': 'rt-1'},
          },
        ],
      };
      gateway.openRequests = [
        {
          'id': 'srq-meta',
          'method': 'window.read',
          'params': {'session_id': 'rt-1'},
        },
      ];
      gateway.drop();
      await pumpEventQueue();

      expect(calls, 1);
      expect(
        gateway.responses.where(
          (response) =>
              response['id'] == 'srq-meta' &&
              (response['error'] as Map?)?['code'] ==
                  kDesktopBridgeNotShownCode,
        ),
        isNotEmpty,
      );

      gateway.event('message.complete', 'rt-1', {
        'text': 'ok',
        'status': 'complete',
      });
      await done;
    });

    test('a replay compares the expiry stamped on its answer', () async {
      var expiry = 0;
      var calls = 0;
      final scoped = HermesGatewayTransport(
        connect: gateway.connect,
        sleep: (_) async {},
      );
      addTearDown(scoped.close);
      scoped.registerServerRequestHandler(
        'window.read',
        (request, connection) async {
          calls++;
          return const {'value': '{"platform":"macos"}'};
        },
        stamp: () => expiry,
        stillApplies: (_, stamp) => stamp == expiry,
      );
      gateway.resumeResult = {
        'session_id': 'rt-1',
        'session_key': 'stored-1',
        'running': true,
      };
      gateway.turn = (g, sid) {
        g.serverRequest('srq-stamp', 'window.read', sid);
        g.event('message.start', sid);
      };
      final done = scoped
          .send(text: 'hi', threadId: 'stored-1', profile: 'default')
          .toList();
      await pumpEventQueue();
      expect(calls, 1);

      // The same expiry releases the cached answer without running the
      // handler again.
      gateway.serverRequest('srq-stamp', 'window.read', 'rt-1');
      await pumpEventQueue();
      expect(calls, 1);
      expect(
        gateway.responses.where(
          (response) =>
              response['id'] == 'srq-stamp' && response.containsKey('result'),
        ),
        isNotEmpty,
      );

      // The session expired and recovered under the same owner: requests are
      // allowed again, but not under the expiry the metadata was read with.
      expiry = 1;
      gateway.serverRequest('srq-stamp', 'window.read', 'rt-1');
      await pumpEventQueue();

      expect(calls, 1);
      expect(
        gateway.responses.where(
          (response) =>
              response['id'] == 'srq-stamp' &&
              (response['error'] as Map?)?['code'] ==
                  kDesktopBridgeNotShownCode,
        ),
        isNotEmpty,
      );

      gateway.event('message.complete', 'rt-1', {
        'text': 'ok',
        'status': 'complete',
      });
      await done;
    });

    test(
      'a window answer with no validator is not released on replay',
      () async {
        var calls = 0;
        final scoped = HermesGatewayTransport(
          connect: gateway.connect,
          sleep: (_) async {},
        );
        addTearDown(scoped.close);
        scoped.registerServerRequestHandler('window.read', (
          request,
          connection,
        ) async {
          calls++;
          return const {'value': '{"platform":"macos"}'};
        });
        gateway.turn = (g, sid) {
          g.serverRequest('srq-unchecked', 'window.read', sid);
          g.event('message.start', sid);
        };
        final done = scoped
            .send(text: 'hi', threadId: 'stored-1', profile: 'default')
            .toList();
        await pumpEventQueue();
        expect(calls, 1);

        gateway.resumeResult = {
          'session_id': 'rt-1',
          'running': true,
          'open_requests': [
            {
              'id': 'srq-unchecked',
              'method': 'window.read',
              'params': {'session_id': 'rt-1'},
            },
          ],
        };
        gateway.openRequests = [
          {
            'id': 'srq-unchecked',
            'method': 'window.read',
            'params': {'session_id': 'rt-1'},
          },
        ];
        gateway.drop();
        await pumpEventQueue();

        expect(calls, 1);
        expect(
          gateway.responses.where(
            (response) =>
                response['id'] == 'srq-unchecked' &&
                (response['error'] as Map?)?['code'] ==
                    kDesktopBridgeNotShownCode,
          ),
          isNotEmpty,
        );

        gateway.event('message.complete', 'rt-1', {
          'text': 'ok',
          'status': 'complete',
        });
        await done;
      },
    );

    test('the bridge answer cache holds at most 256 entries', () async {
      var calls = 0;
      final scoped = HermesGatewayTransport(
        connect: gateway.connect,
        sleep: (_) async {},
      );
      addTearDown(scoped.close);
      final release = scoped.registerServerRequestHandler('window.read', (
        request,
        connection,
      ) async {
        calls++;
        return const {'value': '{"platform":"macos"}'};
      }, stillApplies: (_, _) => true);
      final events = scoped
          .followUps('stored-1', profile: 'default')
          .listen((_) {});
      await pumpEventQueue();

      for (var i = 0; i < 257; i++) {
        gateway.serverRequest('srq-$i', 'window.read', 'rt-1');
        await pumpEventQueue();
      }
      expect(calls, 257);

      gateway.serverRequest('srq-0', 'window.read', 'rt-1');
      await pumpEventQueue();

      // The oldest answer was evicted, so the replay runs the handler again
      // instead of being served from the cache.
      expect(calls, 258);
      expect(
        gateway.responses.where(
          (response) =>
              response['id'] == 'srq-0' && response.containsKey('result'),
        ),
        hasLength(2),
      );
      release();
      await events.cancel();
    });

    test('a bridge answer is dropped when its turn ends', () async {
      var calls = 0;
      final scoped = HermesGatewayTransport(
        connect: gateway.connect,
        sleep: (_) async {},
      );
      addTearDown(scoped.close);
      final release = scoped.registerServerRequestHandler('window.read', (
        request,
        connection,
      ) async {
        calls++;
        return const {'value': '{"platform":"macos"}'};
      }, stillApplies: (_, _) => true);
      gateway.turn = (g, sid) {
        g.serverRequest('srq-ended', 'window.read', sid);
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };
      await scoped
          .send(text: 'hi', threadId: 'stored-1', profile: 'default')
          .toList();
      await pumpEventQueue();
      expect(calls, 1);

      gateway.serverRequest('srq-ended', 'window.read', 'rt-1');
      await pumpEventQueue();

      // The answer did not outlive its turn: the replay runs the handler
      // again instead of being served from the cache.
      expect(calls, 2);
      release();
    });

    test('a failed model switch does not hold later bridges', () async {
      var calls = 0;
      final scoped = HermesGatewayTransport(
        connect: gateway.connect,
        sleep: (_) async {},
      );
      addTearDown(scoped.close);
      scoped.registerServerRequestHandler('theme.pick', (
        request,
        connection,
      ) async {
        calls++;
        return const {'cancelled': true};
      });
      gateway.resumeResult = {
        'session_id': 'rt-1',
        'session_key': 'stored-1',
        'running': true,
      };
      gateway.handlers['config.set'] = (_) =>
          throw const FakeRpcError(4000, 'no model');

      await expectLater(
        scoped
            .send(
              text: 'hi',
              threadId: 'stored-1',
              profile: 'default',
              model: const ModelChoice('provider', 'model'),
            )
            .toList(),
        throwsA(isA<GatewayRpcException>()),
      );

      gateway.serverRequest('srq-late', 'theme.pick', 'rt-1');
      await pumpEventQueue();

      expect(calls, 1);
      expect(
        gateway.responses.where((response) => response['id'] == 'srq-late'),
        isNotEmpty,
      );
    });

    test(
      'a live bridge before the resume answer sees the bound runtime',
      () async {
        var calls = 0;
        final mismatches = <String>[];
        final scoped = HermesGatewayTransport(
          connect: gateway.connect,
          sleep: (_) async {},
        );
        addTearDown(scoped.close);
        scoped.registerServerRequestHandler('theme.pick', (
          request,
          connection,
        ) async {
          calls++;
          final current = scoped.runtimeSessionOf(
            'stored-1',
            profile: 'default',
          );
          if (current != request.sessionId) {
            mismatches.add('${request.sessionId} != $current');
          }
          return const {'cancelled': true};
        });
        gateway.resumeResult = {
          'session_id': 'rt-3',
          'session_key': 'stored-1',
          'running': true,
        };
        gateway.beforeResumeAnswer = (g) {
          g.beforeResumeAnswer = null;
          g.serverRequest('srq-early', 'theme.pick', 'rt-3', {
            'picker': 'mode',
          });
        };
        gateway.turn = (g, sid) {
          g.event('message.complete', sid, {
            'text': 'ok',
            'status': 'complete',
          });
        };

        await scoped
            .send(text: 'hi', threadId: 'stored-1', profile: 'default')
            .toList();
        await pumpEventQueue();

        expect(calls, 1);
        expect(mismatches, isEmpty);
      },
    );

    test('an idle pickup lets go of its runtime with the socket', () async {
      final scoped = HermesGatewayTransport(
        connect: gateway.connect,
        sleep: (_) async {},
      );
      addTearDown(scoped.close);
      gateway.resumeResult = {
        'session_id': 'rt-idle',
        'session_key': 'stored-1',
      };

      final events = scoped
          .followUps('stored-1', profile: 'default')
          .listen((_) {});
      await pumpEventQueue();
      expect(
        scoped.runtimeSessionOf('stored-1', profile: 'default'),
        'rt-idle',
      );

      gateway.drop();
      await pumpEventQueue();

      expect(scoped.runtimeSessionOf('stored-1', profile: 'default'), isNull);
      await events.cancel();
    });

    test(
      'an agent attach answers the bridge its resume left pending',
      () async {
        var calls = 0;
        final scoped = HermesGatewayTransport(
          connect: gateway.connect,
          sleep: (_) async {},
        );
        addTearDown(scoped.close);
        scoped.registerServerRequestHandler('theme.pick', (
          request,
          connection,
        ) async {
          calls++;
          return const {'cancelled': true};
        });
        gateway.resumeResult = {
          'session_id': 'rt-1',
          'session_key': 'stored-1',
          'open_requests': [
            {
              'id': 'srq-agent',
              'method': 'theme.pick',
              'params': {'session_id': 'rt-1', 'picker': 'mode'},
            },
          ],
        };
        gateway.handlers['subagent.interrupt'] = (_) => {'ok': true};

        await scoped.act(
          'stored-1',
          profile: 'default',
          method: 'subagent.interrupt',
          params: const {'subagent_id': 'sa-1'},
          timeout: const Duration(seconds: 5),
        );
        await pumpEventQueue();

        expect(calls, 1);
        expect(
          gateway.responses.where((response) => response['id'] == 'srq-agent'),
          isNotEmpty,
        );
      },
    );

    test('a registered window bridge answers for its session', () async {
      transport.registerServerRequestHandler(
        'window.read',
        (request, connection) async => {'value': '{"platform":"macos"}'},
      );
      gateway.turn = (g, sid) {
        g.serverRequest('srq-w', 'window.read', sid);
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      await transport.send(text: 'hi').toList();
      await pumpEventQueue();

      final response = gateway.responses.firstWhere(
        (response) => response['id'] == 'srq-w',
      );
      expect(response['result'], {'value': '{"platform":"macos"}'});
    });

    test('a bridge no window answers is declined as not shown', () async {
      gateway.turn = (g, sid) {
        g.serverRequest('srq-w', 'window.read', sid);
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      await transport.send(text: 'hi').toList();
      await pumpEventQueue();

      final response = gateway.responses.firstWhere(
        (response) => response['id'] == 'srq-w',
      );
      expect((response['error'] as Map)['code'], 4404);
    });

    test('the capability is announced before any session call', () async {
      gateway.turn = plainReply;

      await reply();

      expect(gateway.requests.first['method'], 'client.capabilities');
      expect(gateway.requests.first['params'], {'server_requests': true});
    });

    test('a gateway without the capability call still works', () async {
      gateway.capabilitiesUnknown = true;
      gateway.turn = plainReply;

      final events = await reply();

      expect(events.last, isA<ReplyCompleted>());
    });

    test('the capability is announced again on a new connection', () async {
      gateway.turn = plainReply;
      await reply();
      gateway.drop();
      await pumpEventQueue();
      final second = FakeGateway()..turn = plainReply;
      transport = HermesGatewayTransport(connect: () async => second.channel);

      await reply();

      expect(second.methods.first, 'client.capabilities');
    });

    test('an approval request becomes an approval, keyed by its id', () async {
      gateway.turn = (g, sid) {
        g.serverRequest('srq-1', 'approval', sid, approvalParams);
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      final events = await reply();

      final request = events.whereType<ApprovalRequested>().single.request;
      expect(request.requestId, 'srq-1');
      expect(request.command, 'rm -rf build');
      expect(request.description, 'delete files');
      expect(request.choices, ['once', 'session', 'deny']);
    });

    test('a server-request approval without choices has none', () async {
      final params = {...approvalParams}..remove('choices');
      gateway.turn = (g, sid) {
        g.serverRequest('srq-1', 'approval', sid, params);
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      final events = await reply();

      expect(
        events.whereType<ApprovalRequested>().single.request.choices,
        isEmpty,
      );
    });

    test('an approval is answered with a response frame', () async {
      final accepted = await answerWhileWaiting(
        'srq-1',
        'approval',
        approvalParams,
        () => transport.answerApproval('srq-1', 'once'),
      );

      expect(accepted, isTrue);
      expect(gateway.responses, [
        {
          'jsonrpc': '2.0',
          'id': 'srq-1',
          'result': {'choice': 'once'},
        },
      ]);
      expect(gateway.methods, isNot(contains('approval.respond')));
    });

    // The socket's listeners belong to the zone they were made in, so the
    // gateway and transport are built outside the widget test's fake clock.
    testWidgets('an approval without choices gets a card whose Allow once '
        'reaches the gateway', (tester) async {
      final params = {...approvalParams}..remove('choices');
      late FakeGateway gateway;
      late HermesGatewayTransport transport;
      final request = (await tester.runAsync(() {
        gateway = FakeGateway()
          ..turn = (g, sid) =>
              g.serverRequest('srq-1', 'approval', sid, params);
        transport = HermesGatewayTransport(
          connect: () async => gateway.channel,
        );
        final raised = Completer<ApprovalRequest>();
        transport.send(text: 'hi').listen((e) {
          if (e is ApprovalRequested) raised.complete(e.request);
        }, onError: (_) {});
        return raised.future;
      }))!;
      addTearDown(transport.close);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ApprovalCard(
              request: request,
              onAnswer: (choice) async {
                if (!await transport.answerApproval(
                  request.requestId,
                  choice,
                )) {
                  throw StateError('not accepted');
                }
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('Allow once'));
      await tester.runAsync(pumpEventQueue);

      expect(gateway.responses, [
        {
          'jsonrpc': '2.0',
          'id': 'srq-1',
          'result': {'choice': 'once'},
        },
      ]);
    });

    test('a single clarify question becomes a one-question request', () async {
      gateway.turn = (g, sid) {
        g.serverRequest('srq-2', 'clarify', sid, {
          'question': 'Which colour?',
          'choices': ['red', 'blue'],
        });
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      final events = await reply();

      final request = events.whereType<ClarifyRequested>().single.request;
      expect(request.requestId, 'srq-2');
      expect(request.batch, isFalse);
      expect(request.questions.single.question, 'Which colour?');
      expect(request.questions.single.choices, ['red', 'blue']);
    });

    test(
      'a single clarify question is answered with a response frame',
      () async {
        final accepted = await answerWhileWaiting('srq-2', 'clarify', {
          'question': 'Which colour?',
        }, () => transport.answerClarify('srq-2', ['blue']));

        expect(accepted, isTrue);
        expect(gateway.responses.single['id'], 'srq-2');
        expect(gateway.responses.single['result'], {'answer': 'blue'});
        expect(gateway.methods, isNot(contains('clarify.respond')));
      },
    );

    test('a multi-select answer is a JSON array in a string', () async {
      await answerWhileWaiting(
        'srq-2',
        'clarify',
        {'question': 'Toppings?', 'multi_select': true},
        () => transport.answerClarify('srq-2', [
          'ham',
          'olives',
        ], multiSelect: true),
      );

      expect(gateway.responses.single['result'], {
        'answer': '["ham","olives"]',
      });
    });

    test('skipping a single question answers with an empty string', () async {
      await answerWhileWaiting('srq-2', 'clarify', {
        'question': 'Which colour?',
      }, () => transport.answerClarify('srq-2', const []));

      expect(gateway.responses.single['result'], {'answer': ''});
    });

    const batchParams = {
      'questions': [
        {'qid': 'a', 'question': 'Name?', 'choices': null},
        {
          'qid': 'b',
          'question': 'Toppings?',
          'choices': ['ham'],
        },
      ],
    };

    test('a batch question is locked, not answered with a frame', () async {
      final accepted = await answerWhileWaiting(
        'srq-3',
        'clarify',
        batchParams,
        () => transport.answerClarify('srq-3', ['ham'], questionId: 'b'),
      );

      expect(accepted, isTrue);
      expect(gateway.requestOf('clarify.lock')['params'], {
        'request_id': 'srq-3',
        'question_id': 'b',
        'answer': 'ham',
      });
      expect(gateway.responses, isEmpty);
    });

    test('skipping a batch cancels it with an empty response frame', () async {
      final accepted = await answerWhileWaiting(
        'srq-3',
        'clarify',
        batchParams,
        () => transport.answerClarify('srq-3', const []),
      );

      expect(accepted, isTrue);
      expect(gateway.responses.single['id'], 'srq-3');
      expect(gateway.responses.single['result'], <String, Object?>{});
      expect(gateway.methods, isNot(contains('clarify.lock')));
    });

    test(
      'answering a clarify question twice never uses the event form',
      () async {
        await answerWhileWaiting(
          'srq-2',
          'clarify',
          {'question': 'Which colour?'},
          () async {
            await transport.answerClarify('srq-2', ['blue']);
            await transport.answerClarify('srq-2', ['blue']);
          },
        );

        expect(gateway.methods, isNot(contains('clarify.respond')));
      },
    );

    test('a batch lock on an ended request reports not accepted', () async {
      gateway.lockStatus = 'expired';

      final accepted = await answerWhileWaiting(
        'srq-3',
        'clarify',
        batchParams,
        () => transport.answerClarify('srq-3', ['ham'], questionId: 'b'),
      );

      expect(accepted, isFalse);
    });

    test('a registered handler leaves the approval, sudo and secret requests '
        'on their own path', () async {
      var handled = 0;
      transport.registerServerRequestHandler('display.install.sudo', (
        request,
        connection,
      ) async {
        handled++;
        return {'value': 'x'};
      });
      gateway.turn = (g, sid) {
        g.serverRequest('srq-1', 'approval', sid, approvalParams);
        g.serverRequest('srq-4', 'sudo', sid, {'command': 'apt install x'});
        g.serverRequest('srq-5', 'secret', sid, {'env_var': 'KEY'});
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      final events = await reply();
      await pumpEventQueue();

      expect(
        events.whereType<ApprovalRequested>().single.request.requestId,
        'srq-1',
      );
      expect(
        events.whereType<UnsupportedRequested>().map((e) => e.request.kind),
        [UnsupportedKind.sudo, UnsupportedKind.secret],
      );
      expect(handled, 0);
      expect(gateway.responses, isEmpty);
    });

    test('secret and sudo requests are shown and never answered', () async {
      gateway.turn = (g, sid) {
        g.serverRequest('srq-4', 'sudo', sid, {'command': 'apt install x'});
        g.serverRequest('srq-5', 'secret', sid, {
          'env_var': 'SERVICE_API_KEY',
          'prompt': 'Enter the key',
        });
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      final events = await reply();

      final requests = events
          .whereType<UnsupportedRequested>()
          .map((e) => e.request)
          .toList();
      expect(requests.map((r) => r.requestId), ['srq-4', 'srq-5']);
      expect(requests.map((r) => r.kind), [
        UnsupportedKind.sudo,
        UnsupportedKind.secret,
      ]);
      await pumpEventQueue();
      expect(gateway.responses, isEmpty);
    });

    test('a save-login request becomes a vault request', () async {
      gateway.turn = (g, sid) {
        g.serverRequest('srq-6', 'vault.save_login', sid, {
          'origin': 'https://www.example.com',
          'site': 'www.example.com',
        });
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      final events = await reply();

      final request = events.whereType<VaultRequested>().single.request;
      expect(request.requestId, 'srq-6');
      expect(request.kind, VaultKind.saveLogin);
      expect(request.origin, 'https://www.example.com');
      expect(request.site, 'www.example.com');
    });

    test('an unlock prompt carries the manager it is for', () async {
      gateway.turn = (g, sid) {
        g.serverRequest('srq-6', 'vault.unlock_prompt', sid, {
          'backend': 'onepassword',
          'display_name': '1Password',
        });
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      final events = await reply();

      final request = events.whereType<VaultRequested>().single.request;
      expect(request.kind, VaultKind.unlock);
      expect(request.backend, 'onepassword');
      expect(request.displayName, '1Password');
    });

    test('a code request carries the site and the hint', () async {
      gateway.turn = (g, sid) {
        g.serverRequest('srq-6', 'vault.code', sid, {
          'site': 'example.com',
          'hint': 'The 6-digit code.',
        });
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      final events = await reply();

      final request = events.whereType<VaultRequested>().single.request;
      expect(request.kind, VaultKind.code);
      expect(request.site, 'example.com');
      expect(request.hint, 'The 6-digit code.');
    });

    test('a save-login answer round-trips as JSON under value', () async {
      final accepted = await answerWhileWaiting(
        'srq-6',
        'vault.save_login',
        {'origin': 'https://www.example.com', 'site': 'www.example.com'},
        () => transport.answerVault(
          'srq-6',
          VaultKind.saveLogin,
          identifier: 'ada@example.com',
          password: 's3cret',
        ),
      );

      expect(accepted, isTrue);
      expect(gateway.responses, [
        {
          'jsonrpc': '2.0',
          'id': 'srq-6',
          'result': {
            'value': {'identifier': 'ada@example.com', 'password': 's3cret'},
          },
        },
      ]);
    });

    test('an unlock answer sends the master password', () async {
      final accepted = await answerWhileWaiting(
        'srq-6',
        'vault.unlock_prompt',
        {'backend': 'onepassword', 'display_name': '1Password'},
        () => transport.answerVault('srq-6', VaultKind.unlock, password: 'pw'),
      );

      expect(accepted, isTrue);
      expect(gateway.responses.single['result'], {'value': 'pw'});
    });

    test('a code answer sends the code', () async {
      final accepted = await answerWhileWaiting('srq-6', 'vault.code', {
        'site': 'example.com',
      }, () => transport.answerVault('srq-6', VaultKind.code, code: '123456'));

      expect(accepted, isTrue);
      expect(gateway.responses.single['result'], {'value': '123456'});
    });

    test('a vault prompt answered empty declines it', () async {
      final accepted = await answerWhileWaiting('srq-6', 'vault.save_login', {
        'origin': 'https://www.example.com',
        'site': 'www.example.com',
      }, () => transport.answerVault('srq-6', VaultKind.saveLogin));

      expect(accepted, isTrue);
      expect(gateway.responses.single['result'], {
        'value': {'identifier': '', 'password': ''},
      });
    });

    test('a request the app has no handler for is refused at once', () async {
      gateway.turn = (g, sid) {
        g.serverRequest('srq-7', 'setup_beat', sid);
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      final events = await reply();
      await pumpEventQueue();

      expect(events.map((e) => e.runtimeType), [ThreadBound, ReplyCompleted]);
      expect(gateway.responses, [
        {
          'jsonrpc': '2.0',
          'id': 'srq-7',
          'error': {'code': -32601, 'message': 'Method not found'},
        },
      ]);
    });

    test('an unhandled request of a session nobody here replies in is left '
        'alone', () async {
      gateway.turn = (g, sid) {
        g.serverRequest('srq-9', 'setup_beat', 'someone-else');
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      await reply();
      await pumpEventQueue();

      expect(gateway.responses, isEmpty);
    });

    test('a bridge after the reply ended is declined as not shown', () async {
      gateway.turn = plainReply;
      await reply();

      gateway.serverRequest('srq-9', 'terminal.read', 'rt-1');
      await pumpEventQueue();

      expect(gateway.responses.single['error'], {
        'code': 4404,
        'message': 'No window here shows this chat',
      });
    });

    test('another request after the reply ended is left alone', () async {
      gateway.turn = plainReply;
      await reply();

      gateway.serverRequest('srq-9', 'setup_beat', 'rt-1');
      await pumpEventQueue();

      expect(gateway.responses, isEmpty);
    });

    test('a request of another session is left alone', () async {
      gateway.turn = (g, sid) {
        g.serverRequest('srq-8', 'approval', 'someone-else', approvalParams);
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      final events = await reply();
      await pumpEventQueue();

      expect(events.whereType<ApprovalRequested>(), isEmpty);
      expect(gateway.responses, isEmpty);
    });

    test('a withdrawn request expires its card', () async {
      gateway.turn = (g, sid) {
        g.serverRequest('srq-1', 'approval', sid, approvalParams);
        g.event('request.cancel', sid, {
          'id': 'srq-1',
          'method': 'approval',
          'reason': 'timeout',
        });
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      final events = await reply();

      expect(events.whereType<InputRequestExpired>().single.requestId, 'srq-1');
    });

    test('an answer after the turn ended sends nothing', () async {
      gateway.turn = (g, sid) {
        g.serverRequest('srq-1', 'approval', sid, approvalParams);
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };
      await reply();

      expect(await transport.answerApproval('srq-1', 'once'), isFalse);
      expect(gateway.responses, isEmpty);
    });

    test('the event form still works beside it', () async {
      gateway.turn = (g, sid) {
        g.event('approval.request', sid, {
          ...approvalParams,
          'request_id': 'r1',
        });
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };

      final events = await reply();

      expect(
        events.whereType<ApprovalRequested>().single.request.requestId,
        'r1',
      );
    });
  });

  group('skipping a request the app cannot answer', () {
    test('a sudo server request is skipped with an empty value', () async {
      final accepted = await answerWhileRaising(
        (g, sid) => g.serverRequest('srq-4', 'sudo', sid, {'command': 'x'}),
        () => transport.skipUnsupported('srq-4', UnsupportedKind.sudo),
      );

      expect(accepted, isTrue);
      expect(gateway.responses, [
        {
          'jsonrpc': '2.0',
          'id': 'srq-4',
          'result': {'value': ''},
        },
      ]);
      expect(gateway.methods, isNot(contains('sudo.respond')));
    });

    test('a secret server request is skipped with an empty value', () async {
      await answerWhileRaising(
        (g, sid) => g.serverRequest('srq-5', 'secret', sid, {
          'env_var': 'SERVICE_API_KEY',
          'prompt': 'Enter the key',
        }),
        () => transport.skipUnsupported('srq-5', UnsupportedKind.secret),
      );

      expect(gateway.responses.single['id'], 'srq-5');
      expect(gateway.responses.single['result'], {'value': ''});
    });

    test('a sudo event is skipped with an empty password', () async {
      final accepted = await answerWhileRaising(
        (g, sid) => g.event('sudo.request', sid, {'request_id': 'r6'}),
        () => transport.skipUnsupported('r6', UnsupportedKind.sudo),
      );

      expect(accepted, isTrue);
      expect(gateway.requestOf('sudo.respond')['params'], {
        'request_id': 'r6',
        'password': '',
      });
      expect(gateway.responses, isEmpty);
    });

    test('a secret event is skipped with an empty value', () async {
      await answerWhileRaising(
        (g, sid) => g.event('secret.request', sid, {'request_id': 'r5'}),
        () => transport.skipUnsupported('r5', UnsupportedKind.secret),
      );

      expect(gateway.requestOf('secret.respond')['params'], {
        'request_id': 'r5',
        'value': '',
      });
    });

    test(
      'an event skip the gateway reports as expired is not accepted',
      () async {
        gateway.skipStatus = 'expired';

        final accepted = await answerWhileRaising(
          (g, sid) => g.event('sudo.request', sid, {'request_id': 'r6'}),
          () => transport.skipUnsupported('r6', UnsupportedKind.sudo),
        );

        expect(accepted, isFalse);
      },
    );

    test('a request nothing is waiting on sends nothing', () async {
      expect(
        await transport.skipUnsupported('nope', UnsupportedKind.sudo),
        isFalse,
      );
      expect(gateway.requests, isEmpty);
      expect(gateway.responses, isEmpty);
    });

    test('a skip after the turn ended sends nothing', () async {
      gateway.turn = (g, sid) {
        g.serverRequest('srq-4', 'sudo', sid);
        g.event('message.complete', sid, {'text': 'ok', 'status': 'complete'});
      };
      await reply();

      expect(
        await transport.skipUnsupported('srq-4', UnsupportedKind.sudo),
        isFalse,
      );
      expect(gateway.responses, isEmpty);
      expect(gateway.methods, isNot(contains('sudo.respond')));
    });
  });

  group('attachments', () {
    final photo = OutgoingAttachment(
      name: 'photo.png',
      kind: AttachmentKind.image,
      mimeType: 'image/png',
      read: () async => Uint8List.fromList([1, 2, 3]),
    );
    final report = OutgoingAttachment(
      name: 'report.pdf',
      kind: AttachmentKind.file,
      mimeType: 'application/pdf',
      read: () async => Uint8List.fromList([4, 5, 6, 7]),
    );

    Future<Object?> failure(List<OutgoingAttachment> attachments) async {
      try {
        await reply(attachments: attachments);
      } on Object catch (error) {
        return error;
      }
      return null;
    }

    test('an image is attached to the session before the prompt', () async {
      gateway.turn = plainReply;

      await reply(text: 'what is this?', attachments: [photo]);

      expect(
        gateway.methods.where((method) => method != 'session.control.read'),
        [
          'client.capabilities',
          'session.create',
          'image.attach_bytes',
          'prompt.submit',
        ],
      );
      expect(gateway.requestOf('image.attach_bytes')['params'], {
        'session_id': 'rt-1',
        'content_base64': base64Encode([1, 2, 3]),
        'filename': 'photo.png',
      });
      expect(gateway.requestOf('prompt.submit')['params'], {
        'session_id': 'rt-1',
        'text': 'what is this?',
      });
    });

    test('an image sent without text submits no text', () async {
      gateway.turn = plainReply;

      await reply(text: '', attachments: [photo]);

      expect(gateway.requestOf('prompt.submit')['params'], {
        'session_id': 'rt-1',
        'text': '',
      });
    });

    test('a file is attached as a data URL and its reference sent', () async {
      gateway.turn = plainReply;

      await reply(text: '', attachments: [report]);

      expect(
        gateway.methods.where((method) => method != 'session.control.read'),
        [
          'client.capabilities',
          'session.create',
          'file.attach',
          'prompt.submit',
        ],
      );
      expect(gateway.requestOf('file.attach')['params'], {
        'session_id': 'rt-1',
        'name': 'report.pdf',
        'data_url': 'data:application/pdf;base64,${base64Encode([4, 5, 6, 7])}',
      });
      expect(gateway.requestOf('prompt.submit')['params'], {
        'session_id': 'rt-1',
        'text': '@file:attachments/report.pdf',
      });
    });

    test('a file with no known type goes up as a binary stream', () async {
      gateway.turn = plainReply;
      final unknown = OutgoingAttachment(
        name: 'blob',
        kind: AttachmentKind.file,
        read: () async => Uint8List.fromList([9]),
      );

      await reply(attachments: [unknown]);

      expect(
        (gateway.requestOf('file.attach')['params'] as Map)['data_url'],
        startsWith('data:application/octet-stream;base64,'),
      );
    });

    test('the references of files follow the typed text', () async {
      gateway.turn = plainReply;

      await reply(text: 'summarise', attachments: [photo, report]);

      expect(gateway.requestOf('prompt.submit')['params'], {
        'session_id': 'rt-1',
        'text': 'summarise\n@file:attachments/report.pdf',
      });
    });

    test('attachments go to the resumed session', () async {
      gateway.turn = plainReply;

      await reply(threadId: 'stored-2', attachments: [photo]);

      expect(
        (gateway.requestOf('image.attach_bytes')['params']
            as Map)['session_id'],
        'rt-2',
      );
    });

    test(
      'an image the server does not take as one goes up as a file',
      () async {
        gateway.turn = plainReply;
        gateway.attachFailures['image.attach_bytes photo.heic'] = (
          4016,
          'unsupported image',
        );
        final heic = OutgoingAttachment(
          name: 'photo.heic',
          kind: AttachmentKind.image,
          mimeType: 'image/heic',
          read: () async => Uint8List.fromList([1]),
        );

        await reply(text: 'see', attachments: [heic]);

        expect(
          gateway.methods.where((method) => method != 'session.control.read'),
          [
            'client.capabilities',
            'session.create',
            'image.attach_bytes',
            'file.attach',
            'prompt.submit',
          ],
        );
        expect(gateway.requestOf('prompt.submit')['params'], {
          'session_id': 'rt-1',
          'text': 'see\n@file:attachments/photo.heic',
        });
      },
    );

    test('the thread is bound before an attachment fails', () async {
      gateway.attachFailures['file.attach report.pdf'] = (5028, 'disk full');

      await expectLater(
        transport.send(text: 'x', attachments: [report]),
        emitsInOrder([isA<ThreadBound>(), emitsError(anything)]),
      );
    });

    test('a rejected attachment ends the send and submits nothing', () async {
      gateway.attachFailures['file.attach report.pdf'] = (5028, 'disk full');

      final error = await failure([report]);

      expect(error, isA<AttachmentException>());
      expect(
        (error! as AttachmentException).message,
        'Could not attach report.pdf: disk full',
      );
      expect(gateway.methods, isNot(contains('prompt.submit')));
    });

    test('images queued before a failure are detached again', () async {
      gateway.attachFailures['file.attach report.pdf'] = (5028, 'disk full');

      await failure([photo, report]);

      expect(gateway.methods, contains('image.detach'));
      expect(gateway.requestOf('image.detach')['params'], {
        'session_id': 'rt-1',
        'path': '/home/u/.hermes/images/upload_1.png',
      });
      expect(gateway.queuedImages, isEmpty);
    });

    test('a failure with nothing queued detaches nothing', () async {
      gateway.attachFailures['file.attach report.pdf'] = (5028, 'disk full');

      await failure([report]);

      expect(gateway.methods, isNot(contains('image.detach')));
    });

    test('a rejected prompt detaches the images it would have taken', () async {
      gateway.rejectSubmit = true;

      final error = await failure([photo]);

      expect(error, isA<GatewayRpcException>());
      expect(gateway.queuedImages, isEmpty);
    });

    test('a server without the attach methods says so', () async {
      gateway.unknownMethods.add('image.attach_bytes');

      final error = await failure([photo]);

      expect(error, isA<AttachmentException>());
      expect(
        (error! as AttachmentException).message,
        "This Hermes server can't receive attachments. "
        'Update Hermes to attach files.',
      );
      expect(gateway.methods, isNot(contains('prompt.submit')));
    });

    test('a server without file.attach says so', () async {
      gateway.unknownMethods.add('file.attach');

      final error = await failure([report]);

      expect(error, isA<AttachmentException>());
      expect(
        (error! as AttachmentException).message,
        contains('Update Hermes'),
      );
    });

    test('a file over the limit is refused without going up', () async {
      final huge = OutgoingAttachment(
        name: 'huge.bin',
        kind: AttachmentKind.file,
        read: () async => Uint8List(kMaxAttachmentBytes + 1),
      );

      final error = await failure([huge]);

      expect(
        (error! as AttachmentException).message,
        "huge.bin is larger than 25 MB and can't be sent.",
      );
      expect(gateway.methods, isNot(contains('file.attach')));
      expect(gateway.methods, isNot(contains('prompt.submit')));
    });

    test('a file that cannot be read is named', () async {
      final broken = OutgoingAttachment(
        name: 'gone.txt',
        kind: AttachmentKind.file,
        read: () async => throw const FileSystemException('gone'),
      );

      final error = await failure([broken]);

      expect(
        (error! as AttachmentException).message,
        'Could not attach gone.txt: the file could not be read.',
      );
    });

    test(
      'a dropped socket during an upload is not blamed on the file',
      () async {
        final slow = OutgoingAttachment(
          name: 'slow.pdf',
          kind: AttachmentKind.file,
          read: () async {
            gateway.drop();
            return Uint8List.fromList([1]);
          },
        );

        expect(await failure([slow]), isA<GatewayConnectionClosed>());
      },
    );

    test('a send without attachments makes no attach call', () async {
      gateway.turn = plainReply;

      await reply();

      expect(
        gateway.methods.where((method) => method != 'session.control.read'),
        ['client.capabilities', 'session.create', 'prompt.submit'],
      );
    });
  });

  group('undoing the last turn', () {
    test('resumes a stored thread and drops its last turn', () async {
      final removed = await transport.undoLastTurn(
        'stored-2',
        profile: 'work',
        retry: true,
      );

      expect(removed, 2);
      expect(gateway.requestOf('session.resume')['params'], {
        'session_id': 'stored-2',
        'profile': 'work',
        'source': 'hermes_app',
      });
      expect(gateway.requestOf('session.undo')['params'], {
        'session_id': 'rt-2',
        'intent': 'retry',
      });
    });

    test('undoes in the session a finished reply left open', () async {
      gateway.turn = plainReply;
      await reply();

      await transport.undoLastTurn('stored-1');

      expect(gateway.methods, isNot(contains('session.resume')));
      expect(gateway.requestOf('session.undo')['params'], {
        'session_id': 'rt-1',
        'intent': 'undo',
      });
    });

    test('a gateway without intent undoes without it', () async {
      gateway.undoRejectsIntent = true;
      gateway.undoRemoved = 2;

      expect(await transport.undoLastTurn('stored-2', retry: true), 2);
      expect(
        gateway.requests
            .where((r) => r['method'] == 'session.undo')
            .map((r) => r['params']),
        [
          {'session_id': 'rt-2', 'intent': 'retry'},
          {'session_id': 'rt-2'},
        ],
      );
    });

    test('a gateway without session.undo reports null', () async {
      gateway.unknownMethods.add('session.undo');

      expect(await transport.undoLastTurn('stored-2'), isNull);
    });
  });

  group('branching a chat', () {
    test('copies the whole chat without echoing its transcript', () async {
      final branch = await transport.branchThread('stored-2', profile: 'work');

      expect(branch?.id, 'stored-branch');
      expect(branch?.parent, 'stored-2');
      expect(gateway.requestOf('session.resume')['params'], {
        'session_id': 'stored-2',
        'profile': 'work',
        'source': 'hermes_app',
      });
      expect(gateway.requestOf('session.branch_whole')['params'], {
        'session_id': 'rt-2',
      });
      expect(gateway.methods, isNot(contains('session.undo')));
    });

    test('a result without a usable parent names none', () async {
      for (final parent in [null, '', '  ']) {
        gateway.branchParent = parent;

        final branch = await transport.branchThread('stored-2');

        expect(branch?.id, 'stored-branch');
        expect(branch?.parent, isNull, reason: 'parent: "$parent"');
      }
    });

    test('takes back the turns after the branch point in the copy', () async {
      await transport.branchThread('stored-2', dropTurns: 2);

      expect(
        gateway.requests
            .where((r) => r['method'] == 'session.undo')
            .map((r) => r['params']),
        [
          {'session_id': 'rt-branch'},
          {'session_id': 'rt-branch'},
        ],
      );
    });

    test('a copy with fewer prompts than counted is incomplete', () async {
      gateway.undoRemoved = 0;

      await expectLater(
        transport.branchThread('stored-2', dropTurns: 3),
        throwsA(isA<BranchIncomplete>()),
      );
      expect(gateway.methods.where((m) => m == 'session.undo'), hasLength(1));
    });

    test("closes the copy's live session once it is cut back", () async {
      await transport.branchThread('stored-2', dropTurns: 1);
      await pumpEventQueue();

      expect(gateway.requestOf('session.close')['params'], {
        'session_id': 'rt-branch',
      });
    });

    test('a gateway without branch_whole uses session.branch', () async {
      gateway.unknownMethods.add('session.branch_whole');

      final branch = await transport.branchThread('stored-2');

      expect(branch?.id, 'stored-branch');
      expect(gateway.requestOf('session.branch')['params'], {
        'session_id': 'rt-2',
      });
    });

    test('a gateway that cannot branch reports null', () async {
      gateway.unknownMethods.addAll(['session.branch_whole', 'session.branch']);

      expect(await transport.branchThread('stored-2'), isNull);
    });

    test(
      'sends the idempotency key with the branch, none without one',
      () async {
        await transport.branchThread('stored-2', idempotencyKey: 'key-1');
        await transport.branchThread('stored-2');

        final sent = gateway.requests
            .where((r) => r['method'] == 'session.branch_whole')
            .map((r) => (r['params'] as Map).containsKey('idempotency_key'));
        expect(sent, [true, false]);
        expect(
          (gateway.requestOf('session.branch_whole')['params']
              as Map)['idempotency_key'],
          'key-1',
        );
      },
    );

    test('the fallback to session.branch carries the same key', () async {
      gateway.unknownMethods.add('session.branch_whole');

      await transport.branchThread('stored-2', idempotencyKey: 'key-1');

      for (final method in ['session.branch_whole', 'session.branch']) {
        expect(
          (gateway.requestOf(method)['params'] as Map)['idempotency_key'],
          'key-1',
          reason: method,
        );
      }
    });

    test('a gateway that rejects the key branches without it', () async {
      gateway.branchRejectsIdempotencyKey = true;

      final branch = await transport.branchThread(
        'stored-2',
        idempotencyKey: 'key-1',
      );

      expect(branch?.id, 'stored-branch');
      final sent = gateway.requests
          .where((r) => r['method'] == 'session.branch_whole')
          .map((r) => r['params'])
          .toList();
      expect(sent, [
        {'session_id': 'rt-2', 'idempotency_key': 'key-1'},
        {'session_id': 'rt-2'},
      ]);
    });

    test('a refusal that does not name the key is final, sent once', () async {
      for (final failure in [
        (4000, 'invalid params for session.branch_whole: name: too long'),
        (5008, 'could not write idempotency_key'),
      ]) {
        gateway
          ..requests.clear()
          ..branchFailure = failure;

        await expectLater(
          transport.branchThread('stored-2', idempotencyKey: 'key-1'),
          throwsA(
            isA<GatewayRpcException>().having(
              (e) => e.code,
              'code',
              failure.$1,
            ),
          ),
        );

        expect(gateway.methods.where((m) => m.startsWith('session.branch')), [
          'session.branch_whole',
        ], reason: '${failure.$1}');
      }
    });

    test(
      'a new connection forgets what the old one said of branching',
      () async {
        final gateways = <FakeGateway>[];
        final reconnecting = HermesGatewayTransport(
          connect: () async {
            final next = FakeGateway();
            gateways.add(next);
            return next.channel;
          },
          requestTimeout: const Duration(milliseconds: 50),
          probeTimeout: const Duration(milliseconds: 50),
        );
        addTearDown(reconnecting.close);
        gateways.clear();
        await reconnecting.slashCommands();
        gateways.single.unknownMethods.addAll([
          'session.branch_whole',
          'session.branch',
        ]);
        expect(await reconnecting.branchThread('stored-2'), isNull);
        expect(reconnecting.branchSupported, isFalse);

        gateways.single.deaf = true;
        await reconnecting.checkConnection();
        await gateways.single.closedByClient;
        await reconnecting.slashCommands();

        expect(gateways, hasLength(2));
        expect(reconnecting.branchSupported, isNull);
      },
    );

    test('a branch that gets no answer is sent once and not resent', () async {
      final quick = HermesGatewayTransport(
        connect: () async => gateway.channel,
        requestTimeout: const Duration(milliseconds: 50),
      );
      addTearDown(quick.close);
      gateway.silent.add('session.branch_whole');

      await expectLater(
        quick.branchThread('stored-2', idempotencyKey: 'key-1'),
        throwsA(isA<GatewayCallTimedOut>()),
      );

      expect(gateway.methods.where((m) => m.startsWith('session.branch')), [
        'session.branch_whole',
      ]);
    });

    test(
      'the server is known to branch or not only once it has said',
      () async {
        expect(transport.branchSupported, isNull);

        gateway.unknownMethods.addAll([
          'session.branch_whole',
          'session.branch',
        ]);
        await transport.branchThread('stored-2');
        expect(transport.branchSupported, isFalse);
      },
    );

    test('a branch that worked says the server can', () async {
      await transport.branchThread('stored-2');

      expect(transport.branchSupported, isTrue);
    });

    test(
      'a copy that could not be cut back still says the server can branch',
      () async {
        gateway.branchUndoFails = true;
        await expectLater(
          transport.branchThread('stored-2', dropTurns: 1),
          throwsA(isA<BranchIncomplete>()),
        );

        expect(transport.branchSupported, isTrue);
      },
    );

    test('a copy whose turns cannot be taken back is incomplete', () async {
      gateway.branchUndoFails = true;

      await expectLater(
        transport.branchThread('stored-2', dropTurns: 1),
        throwsA(
          isA<BranchIncomplete>()
              .having((e) => e.thread.id, 'thread', 'stored-branch')
              .having((e) => e.cause, 'cause', isA<GatewayRpcException>()),
        ),
      );
    });
  });

  group('stopping a reply', () {
    /// Starts a turn that never completes on its own, calls [stop] while it
    /// runs, then completes it.
    Future<T> stopWhileReplying<T>(
      Future<T> Function() stop, {
      String? threadId,
    }) async {
      gateway.turn = (g, sid) => g.event('message.start', sid);
      final done = Completer<void>();
      late T result;
      transport.send(threadId: threadId, text: 'hi').listen((e) async {
        if (e is ReplyStarted) {
          result = await stop();
          gateway.event('message.complete', gateway.lastSessionId, {
            'text': '',
            'status': 'interrupted',
          });
        }
      }, onDone: done.complete);
      await done.future;
      return result;
    }

    test('interrupts the runtime session of a thread it created', () async {
      final stopped = await stopWhileReplying(
        () => transport.stopReply('stored-1'),
      );

      expect(stopped, isTrue);
      expect(gateway.requestOf('session.interrupt')['params'], {
        'session_id': 'rt-1',
      });
    });

    test('interrupts the runtime session of a thread it resumed', () async {
      await stopWhileReplying(
        () => transport.stopReply('stored-2'),
        threadId: 'stored-2',
      );

      expect(gateway.requestOf('session.interrupt')['params'], {
        'session_id': 'rt-2',
      });
    });

    test('nothing running reports not stopped', () async {
      gateway.interruptStatus = 'not_interrupted';

      final stopped = await stopWhileReplying(
        () => transport.stopReply('stored-1'),
      );

      expect(stopped, isFalse);
    });

    test('a thread with no reply in flight sends nothing', () async {
      expect(await transport.stopReply('stored-1'), isFalse);
      expect(gateway.requests, isEmpty);
    });

    test('a reply that ended can no longer be stopped', () async {
      gateway.turn = plainReply;
      await reply();

      expect(await transport.stopReply('stored-1'), isFalse);
      expect(gateway.methods, isNot(contains('session.interrupt')));
    });

    test('an interrupted turn completes as stopped, not failed', () async {
      gateway.turn = (g, sid) => g.event('message.complete', sid, {
        'text': '',
        'status': 'interrupted',
      });

      final completed = (await reply()).last as ReplyCompleted;

      expect(completed.stopped, isTrue);
      expect(completed.failed, isFalse);
    });
  });

  group('follow-up turns', () {
    test(
      'handoff attaches an existing reply without sending or interrupting',
      () async {
        gateway.resumeResult = {'session_id': 'rt-1', 'running': true};
        final followed = transport
            .followUps('stored-1', profile: 'work')
            .toList();
        await pumpEventQueue();
        gateway.event('message.complete', 'rt-1', {
          'text': 'Continued reply',
          'status': 'complete',
        });
        await pumpEventQueue();
        gateway.drop();
        expect(
          (await followed).whereType<ReplyCompleted>().single.text,
          'Continued reply',
        );
        expect(gateway.requestOf('session.resume')['params'], {
          'session_id': 'stored-1',
          'profile': 'work',
          'source': 'hermes_app',
        });
        expect(gateway.methods, isNot(contains('prompt.submit')));
        expect(gateway.methods, isNot(contains('session.interrupt')));
      },
    );

    test('a picked-up turn can be stopped under its profile', () async {
      gateway.resumeResult = {'session_id': 'rt-1', 'running': true};
      final followed = transport
          .followUps('stored-1', profile: 'work')
          .toList();
      await pumpEventQueue();

      expect(gateway.requestOf('session.resume')['params'], {
        'session_id': 'stored-1',
        'profile': 'work',
        'source': 'hermes_app',
      });
      expect(await transport.stopReply('stored-1'), isTrue);
      gateway.event('message.complete', 'rt-1', {
        'text': 'Done',
        'status': 'complete',
      });
      await pumpEventQueue();
      gateway.drop();

      expect((await followed).map((event) => event.runtimeType), [
        ReplyStarted,
        ReplyCompleted,
      ]);
    });

    test('a turn Hermes chains after the reply is followed', () async {
      gateway.turn = plainReply;
      await reply();

      final followed = transport.followUps('stored-1').toList();
      gateway.event('message.start', 'rt-1');
      gateway.event('message.delta', 'rt-1', {'text': 'Checking'});
      gateway.event('message.complete', 'rt-1', {
        'text': 'Checked',
        'status': 'complete',
      });
      await pumpEventQueue();
      gateway.drop();

      final events = await followed;
      expect(events.map((e) => e.runtimeType), [
        ReplyStarted,
        ReplyDelta,
        ReplyCompleted,
      ]);
      expect((events.last as ReplyCompleted).text, 'Checked');
    });

    test('after the connection was dropped a follow-up resumes the thread '
        'and delivers a turn running elsewhere', () async {
      final first = FakeGateway()..turn = plainReply;
      final second = FakeGateway()
        ..resumeResult = {'session_id': 'rt-1', 'running': true};
      final sockets = [first, second];
      var connects = 0;
      final dropping = HermesGatewayTransport(
        connect: () async => sockets[connects++].connect(),
        probeTimeout: const Duration(milliseconds: 50),
      );
      addTearDown(dropping.close);
      await dropping.send(text: 'hi').toList();

      // The parked watch's socket is found dead and dropped.
      first.deaf = true;
      await dropping.checkConnection();

      final followed = dropping.followUps('stored-1').toList();
      await pumpEventQueue();
      expect(connects, 2);
      second.event('message.complete', 'rt-1', {
        'text': 'Elsewhere',
        'status': 'complete',
      });
      await pumpEventQueue();
      second.drop();

      final events = await followed;
      expect(events.first, isA<ReplyStarted>());
      expect(events.last, isA<ReplyCompleted>());
    });

    test('a turn that started before the listener came is not lost', () async {
      gateway.turn = (g, sid) {
        plainReply(g, sid);
        g.event('message.start', sid);
        g.event('message.delta', sid, {'text': 'More'});
      };
      await reply();

      final followed = transport.followUps('stored-1').toList();
      await pumpEventQueue();
      gateway.event('message.complete', 'rt-1', {
        'text': 'More',
        'status': 'complete',
      });
      await pumpEventQueue();
      gateway.drop();

      expect((await followed).map((e) => e.runtimeType), [
        ReplyStarted,
        ReplyDelta,
        ReplyCompleted,
      ]);
    });

    test('a title that arrives after the reply is forwarded', () async {
      gateway.turn = plainReply;
      await reply();

      final followed = transport.followUps('stored-1').toList();
      gateway.event('session.title', 'rt-1', {'title': 'Late'});
      await pumpEventQueue();
      gateway.drop();

      expect((await followed).single, isA<ThreadTitled>());
    });

    test('a follow-up turn can be stopped and its approval answered', () async {
      gateway.turn = plainReply;
      await reply();

      final events = <ChatEvent>[];
      final subscription = transport.followUps('stored-1').listen(events.add);
      gateway.event('message.start', 'rt-1');
      gateway.event('approval.request', 'rt-1', {
        'request_id': 'ap-1',
        'command': 'ls',
      });
      await pumpEventQueue();

      expect(await transport.stopReply('stored-1'), isTrue);
      expect(await transport.answerApproval('ap-1', 'once'), isTrue);
      await subscription.cancel();
    });

    test('a connection lost mid-turn is an error', () async {
      // A server that never answers again: the reconnect waits out its window.
      transport = HermesGatewayTransport(
        connect: () async {
          connects++;
          return gateway.channel;
        },
        reconnectWindow: const Duration(milliseconds: 200),
      );
      gateway.turn = plainReply;
      await reply();

      final followed = transport.followUps('stored-1').toList();
      gateway.event('message.start', 'rt-1');
      await pumpEventQueue();
      gateway.drop();

      await expectLater(followed, throwsA(isA<GatewayConnectionClosed>()));
    });

    test('a connection lost between turns just ends the stream', () async {
      gateway.turn = plainReply;
      await reply();

      final followed = transport.followUps('stored-1').toList();
      gateway.drop();

      expect(await followed, isEmpty);
    });

    test('an idle thread observes controls without opening a reply', () async {
      final seen = <ChatEvent>[];
      final subscription = transport.followUps('stored-1').listen(seen.add);
      await pumpEventQueue();
      gateway.event('session.control.update', 'rt-2', {
        'control': {
          'revision': 'idle',
          'goal': {'status': 'paused'},
        },
      });
      await pumpEventQueue();
      expect(seen.whereType<SessionControlUpdated>(), hasLength(1));
      expect(seen.whereType<ReplyStarted>(), isEmpty);
      await subscription.cancel();
    });

    test('the next send takes over from the follow-up listener', () async {
      gateway.turn = plainReply;
      await reply();
      final followed = transport.followUps('stored-1').toList();

      final events = await reply(threadId: 'stored-1');
      await pumpEventQueue();

      expect(events.last, isA<ReplyCompleted>());
      expect(await followed, isEmpty);
    });
  });

  group('after the app slept', () {
    late List<FakeGateway> gateways;
    late HermesGatewayTransport sleeper;
    late void Function(FakeGateway, String) turn;

    setUp(() {
      gateways = [];
      turn = _reply;
      sleeper = HermesGatewayTransport(
        connect: () async {
          final next = FakeGateway()..turn = turn;
          gateways.add(next);
          return next.channel;
        },
        requestTimeout: const Duration(milliseconds: 50),
        probeTimeout: const Duration(milliseconds: 50),
      );
    });

    tearDown(() => sleeper.close());

    Future<List<ChatEvent>> send() => sleeper.send(text: 'hi').toList();

    test('a connection that still answers is kept', () async {
      await send();

      await sleeper.checkConnection();
      await send();

      expect(gateways, hasLength(1));
    });

    test(
      'a connection that no longer answers is dropped and reopened',
      () async {
        await send();
        gateways.single.deaf = true;

        await sleeper.checkConnection();
        await gateways.single.closedByClient;
        await send();

        expect(gateways, hasLength(2));
      },
    );

    test('checking with no connection open opens none', () async {
      await sleeper.checkConnection();

      expect(gateways, isEmpty);
    });

    test('a gateway that predates the probe still counts as alive', () async {
      await send();
      gateways.single.capabilitiesUnknown = true;

      await sleeper.checkConnection();
      await send();

      expect(gateways, hasLength(1));
    });

    test(
      'a reply in flight ends when the dead connection is dropped',
      () async {
        turn = (_, _) {};
        final outcome = sleeper.send(text: 'hi').toList();
        await pumpEventQueue();
        gateways.single.deaf = true;

        await sleeper.checkConnection();

        await expectLater(outcome, throwsA(isA<GatewayConnectionClosed>()));
      },
    );

    test(
      'a send the gateway never answers fails and the next reconnects',
      () async {
        await send();
        gateways.single.silent.add('prompt.submit');

        await expectLater(send(), throwsA(isA<GatewayConnectionClosed>()));
        await send();

        expect(gateways, hasLength(2));
      },
    );

    test(
      'a session the gateway never answers is opened on a new connection',
      () async {
        await send();
        gateways.single.silent.add('session.create');

        await send();

        expect(gateways, hasLength(2));
      },
    );
  });

  group('reattaching to a running turn', () {
    late List<FakeGateway> gateways;
    late HermesGatewayTransport reattaching;

    /// The first connection drops right after submitting, as a socket the OS
    /// killed while the app slept does; later ones answer `session.resume`
    /// as a server that is still running the turn does.
    setUp(() {
      gateways = [];
      reattaching = HermesGatewayTransport(
        connect: () async {
          final next = FakeGateway();
          if (gateways.isEmpty) {
            next.turn = (g, sid) {
              g.event('message.start', sid);
              g.event('message.delta', sid, {'text': 'Thinking'});
              g.drop();
            };
          } else {
            next.resumeResult = {'session_id': 'rt-1', 'running': true};
          }
          gateways.add(next);
          return next.channel;
        },
        requestTimeout: const Duration(milliseconds: 50),
      );
    });

    tearDown(() => reattaching.close());

    test(
      'a reply picks back up once the resumed session says it is still running',
      () async {
        final result = reattaching.send(text: 'hi').toList();
        await pumpEventQueue();

        expect(gateways, hasLength(2));
        gateways[1].event('message.delta', 'rt-1', {'text': ' more'});
        gateways[1].event('message.complete', 'rt-1', {
          'text': 'Thinking more',
          'status': 'complete',
        });

        expect((await result).map((e) => e.runtimeType), [
          ThreadBound,
          ReplyStarted,
          ReplyDelta,
          // No seq to replay from, so the gap is read from the thread.
          WarningScopeDiscarded,
          ThreadNeedsRefetch,
          ReplyDelta,
          ReplyCompleted,
        ]);
      },
    );

    test('a follow-up turn picks back up the same way', () async {
      gateways.add(FakeGateway()..turn = plainReply);
      reattaching = HermesGatewayTransport(
        connect: () async => gateways.length == 1
            ? gateways.single.channel
            : gateways.last.channel,
        requestTimeout: const Duration(milliseconds: 50),
      );
      await reattaching.send(text: 'hi').toList();
      final follow = reattaching.followUps('stored-1').toList();
      gateways.single.event('message.start', 'rt-1');
      gateways.single.event('message.delta', 'rt-1', {'text': 'Checking'});
      gateways.add(
        FakeGateway()..resumeResult = {'session_id': 'rt-1', 'running': true},
      );
      gateways[0].drop();
      await pumpEventQueue();

      expect(gateways, hasLength(2));
      // Resuming a running turn may replay its start; it is still one reply.
      gateways.last.event('message.start', 'rt-1');
      gateways.last.event('message.complete', 'rt-1', {
        'text': 'Checking done',
        'status': 'complete',
      });
      await pumpEventQueue();
      gateways.last.drop();

      expect((await follow).map((e) => e.runtimeType), [
        ReplyStarted,
        ReplyDelta,
        WarningScopeDiscarded,
        ThreadNeedsRefetch,
        ReplyCompleted,
      ]);
    });

    test(
      'gives up when the resumed session says the turn already ended',
      () async {
        // The default setUp already answers a resume with `running: true`;
        // override the second connection to say the turn ended instead.
        reattaching = HermesGatewayTransport(
          connect: () async {
            final next = FakeGateway();
            if (gateways.isEmpty) {
              next.turn = (g, sid) => g.drop();
            } else {
              next.resumeResult = {'running': false};
            }
            gateways.add(next);
            return next.channel;
          },
          requestTimeout: const Duration(milliseconds: 50),
        );

        await expectLater(
          reattaching.send(text: 'hi').toList(),
          throwsA(isA<GatewayConnectionClosed>()),
        );
      },
    );

    test(
      'a turn that finished while disconnected completes with the stored reply',
      () async {
        reattaching = HermesGatewayTransport(
          connect: () async {
            final next = FakeGateway();
            if (gateways.isEmpty) {
              next.turn = (g, sid) {
                g.event('message.start', sid);
                g.event('message.delta', sid, {'text': 'Shall I'});
                g.drop();
              };
            } else {
              next.resumeResult = {
                'session_id': 'rt-1',
                'running': false,
                'messages': [
                  {'role': 'user', 'text': 'hi'},
                  {'role': 'tool', 'name': 'cronjob_manage'},
                  {'role': 'assistant', 'text': 'Shall I run it now?'},
                ],
              };
            }
            gateways.add(next);
            return next.channel;
          },
          requestTimeout: const Duration(milliseconds: 50),
        );

        final events = await reattaching.send(text: 'hi').toList();

        expect(
          events.whereType<ReplyCompleted>().single,
          isA<ReplyCompleted>()
              .having((e) => e.text, 'text', 'Shall I run it now?')
              .having((e) => e.failed, 'failed', isFalse),
        );
      },
    );

    test(
      'a follow-up turn that finished while disconnected completes too',
      () async {
        gateways.add(FakeGateway()..turn = plainReply);
        reattaching = HermesGatewayTransport(
          connect: () async => gateways.length == 1
              ? gateways.single.channel
              : gateways.last.channel,
          requestTimeout: const Duration(milliseconds: 50),
        );
        await reattaching.send(text: 'hi').toList();
        final followed = <ChatEvent>[];
        final follow = reattaching.followUps('stored-1').listen(followed.add);
        gateways.single.event('message.start', 'rt-1');
        gateways.single.event('message.delta', 'rt-1', {'text': 'Checking'});
        gateways.add(
          FakeGateway()
            ..resumeResult = {
              'session_id': 'rt-1',
              'running': false,
              'messages': [
                {'role': 'assistant', 'text': 'Checking done'},
              ],
            },
        );
        gateways[0].drop();
        await pumpEventQueue();
        // The stream stays open on the idle watch for the next chained turn.
        await follow.cancel();

        expect(
          followed.last,
          isA<ReplyCompleted>().having((e) => e.text, 'text', 'Checking done'),
        );
      },
    );

    test('the runtime session after a reattach can still be stopped', () async {
      final result = reattaching.send(text: 'hi').toList();
      await pumpEventQueue();
      gateways[1].interruptStatus = 'interrupted';

      expect(await reattaching.stopReply('stored-1'), isTrue);
      expect(gateways[1].methods, contains('session.interrupt'));

      gateways[1].event('message.complete', 'rt-1', {
        'text': 'Thinking',
        'status': 'interrupted',
      });
      await result;
    });

    test(
      'Stop resumes a disconnected reply under its original profile',
      () async {
        final first = FakeGateway()
          ..turn = (g, sid) => g.event('message.start', sid);
        final next = FakeGateway()
          ..resumeResult = {'session_id': 'rt-1', 'running': true};
        final connections = [first.channel, next.channel].iterator;
        reattaching = HermesGatewayTransport(
          connect: () async {
            connections.moveNext();
            return connections.current;
          },
        );
        final started = Completer<void>();
        late final StreamSubscription<ChatEvent> subscription;
        subscription = reattaching.send(text: 'hi', profile: 'work').listen((
          event,
        ) {
          if (event is ReplyStarted) {
            subscription.pause();
            started.complete();
          }
        });
        await started.future;
        first.drop();
        await pumpEventQueue();

        final stopped = await reattaching.stopReply('stored-1');
        final resumed = next.requestOf('session.resume')['params'];
        final canceled = subscription.cancel();
        next.drop();
        await canceled;

        expect(stopped, isTrue);
        expect(resumed, {
          'session_id': 'stored-1',
          'profile': 'work',
          'source': 'hermes_app',
        });
      },
    );
  });

  group('the app asks for the reasoning it shows', () {
    HermesGatewayTransport withReasoning(
      Future<bool> Function() showReasoning, {
      Future<StreamChannel<String>> Function()? connect,
    }) {
      final owned = HermesGatewayTransport(
        connect: connect ?? () async => gateway.channel,
        showReasoning: showReasoning,
      );
      addTearDown(owned.close);
      return owned;
    }

    Iterable<Map<String, Object?>> sets() => gateway.requests
        .where((r) => r['method'] == 'config.set')
        .map((r) => r['params'] as Map<String, Object?>)
        .where((params) => params['key'] == 'reasoning');

    test('a send asks for the display, with the chat profile', () async {
      gateway.turn = plainReply;
      final app = withReasoning(() async => true);

      await app.send(text: 'hi', profile: 'work').toList();

      expect(sets().single, {
        'session_id': 'rt-1',
        'profile': 'work',
        'key': 'reasoning',
        'value': 'show',
      });
      final methods = gateway.methods.toList();
      expect(
        methods.indexOf('config.set'),
        lessThan(methods.indexOf('prompt.submit')),
      );
    });

    test('a turned-off app hides the display', () async {
      gateway.turn = plainReply;
      final app = withReasoning(() async => false);

      await app.send(text: 'hi').toList();

      expect(sets().single['value'], 'hide');
    });

    test('the same session is asked once, and again when it changes', () async {
      gateway
        ..turn = plainReply
        ..resumeResult = {'session_id': 'rt-1', 'session_key': 'stored-1'};
      var show = true;
      final app = withReasoning(() async => show);

      await app.send(text: 'hi').toList();
      await app.send(threadId: 'stored-1', text: 'again').toList();
      expect(sets(), hasLength(1));

      show = false;
      await app.send(threadId: 'stored-1', text: 'off once').toList();
      show = true;
      await app.send(threadId: 'stored-1', text: 'on again').toList();
      expect(sets().map((params) => params['value']), ['show', 'hide', 'show']);
    });

    test('a new connection asks again', () async {
      gateway
        ..turn = plainReply
        ..resumeResult = {'session_id': 'rt-1', 'session_key': 'stored-1'};
      final app = withReasoning(() async => true, connect: gateway.connect);

      await app.send(text: 'hi').toList();
      expect(sets(), hasLength(1));

      gateway.drop();
      await pumpEventQueue();
      await app.send(threadId: 'stored-1', text: 'again').toList();

      expect(sets(), hasLength(2));
    });

    test('a write nobody answers does not hold the prompt', () async {
      gateway
        ..turn = plainReply
        ..silent.add('config.set');
      final app = HermesGatewayTransport(
        connect: () async => gateway.channel,
        reasoningTimeout: const Duration(milliseconds: 50),
        showReasoning: () async => true,
      );
      addTearDown(app.close);

      final events = await app.send(text: 'hi').toList();

      expect(events.whereType<ReplyCompleted>().single.text, 'Hello');
      expect(gateway.methods, contains('prompt.submit'));
    });

    test('a refused display write does not fail the send', () async {
      gateway
        ..turn = plainReply
        ..handlers['config.set'] = (params) {
          if (params['key'] == 'reasoning') {
            throw const FakeRpcError(4002, 'unknown config key: reasoning');
          }
          return <String, Object?>{};
        };
      final app = withReasoning(() async => true);

      final events = await app.send(text: 'hi').toList();

      expect(events.whereType<ReplyCompleted>().single.text, 'Hello');
    });

    test('a transport with no opinion leaves the display alone', () async {
      gateway.turn = plainReply;

      await transport.send(text: 'hi').toList();

      expect(sets(), isEmpty);
    });
  });
}

void _reply(FakeGateway g, String sid) {
  g.event('message.start', sid);
  g.event('message.complete', sid, {'text': 'Hello', 'status': 'complete'});
}
