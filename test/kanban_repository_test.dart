import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';

import 'package:hermes_app/src/kanban/kanban_models.dart';
import 'package:hermes_app/src/kanban/kanban_repository.dart';
import 'package:hermes_app/src/models/model_provider_option.dart';

import 'support/fake_hermes_server.dart';
import 'support/kanban_fixtures.dart';

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  late FakeHermesServer server;
  late KanbanRepository repository;

  setUp(() {
    server = FakeHermesServer();
    repository = KanbanRepository(server.client());
  });

  test('reads a task with its comments, links and history', () async {
    server.on(
      'GET',
      '/api/plugins/kanban/tasks/t1',
      kanbanTaskDetailBody(
        kanbanTaskRow(id: 't1', title: 'Ship it', status: 'blocked'),
        comments: [
          {'author': 'coder', 'body': 'On it', 'created_at': 1780000000},
        ],
        parents: ['t0'],
        events: [
          {'kind': 'created', 'created_at': 1780000000},
        ],
      ),
    );

    final detail = await repository.loadTask('t1');

    expect(detail.task.title, 'Ship it');
    expect(detail.comments.single.author, 'coder');
    expect(detail.parents, ['t0']);
    expect(detail.events.single.kind, 'created');
  });

  test('creates a task and hands back the dispatcher warning', () async {
    server.on('POST', '/api/plugins/kanban/tasks', {
      'task': {'id': 't9', 'status': 'triage'},
      'warning': 'No dispatcher is running',
    });

    final result = await repository.createTask(
      title: 'Add dark mode',
      assignee: 'coder',
      priority: 2,
      triage: true,
      board: 'ops',
    );

    expect(result.taskId, 't9');
    expect(result.status, 'triage');
    expect(result.warning, 'No dispatcher is running');
    final request = server
        .requestsTo('POST', '/api/plugins/kanban/tasks')
        .single;
    expect(request.queryParameters['board'], 'ops');
    expect(jsonBody(request), containsPair('title', 'Add dark mode'));
    expect(jsonBody(request), containsPair('triage', true));
    expect(jsonBody(request), containsPair('priority', 2));
  });

  test('sends the workspace, skills, parent and goal mode', () async {
    server.on('POST', '/api/plugins/kanban/tasks', {
      'task': {'id': 't9', 'status': 'ready'},
    });

    await repository.createTask(
      title: 'Ship the docs',
      workspaceKind: 'worktree',
      workspacePath: '/srv/app',
      skills: ['docs', 'release'],
      parents: ['t0'],
      goalMode: true,
    );
    await repository.createTask(title: 'Plain');

    final bodies = [
      for (final r in server.requestsTo('POST', '/api/plugins/kanban/tasks'))
        jsonBody(r) as Map,
    ];
    expect(bodies[0], containsPair('workspace_kind', 'worktree'));
    expect(bodies[0], containsPair('workspace_path', '/srv/app'));
    expect(bodies[0], containsPair('skills', ['docs', 'release']));
    expect(bodies[0], containsPair('parents', ['t0']));
    expect(bodies[0], containsPair('goal_mode', true));
    expect(bodies[1].containsKey('skills'), isFalse);
    expect(bodies[1].containsKey('workspace_kind'), isFalse);
  });

  test('creates a task on a chosen model and effort', () async {
    server.on('POST', '/api/plugins/kanban/tasks', {
      'task': {'id': 't9'},
    });

    await repository.createTask(
      title: 'Refactor',
      model: const ModelChoice('anthropic', 'claude-opus-4', effort: 'high'),
    );
    await repository.createTask(title: 'Typo', modelName: 'gpt-5');
    await repository.createTask(title: 'Plain');

    final bodies = [
      for (final r in server.requestsTo('POST', '/api/plugins/kanban/tasks'))
        jsonBody(r) as Map,
    ];
    expect(bodies[0], containsPair('model_override', 'claude-opus-4'));
    expect(bodies[0], containsPair('provider_override', 'anthropic'));
    expect(bodies[0], containsPair('reasoning_effort', 'high'));
    expect(bodies[1], containsPair('model_override', 'gpt-5'));
    expect(bodies[1].containsKey('provider_override'), isFalse);
    expect(bodies[1].containsKey('reasoning_effort'), isFalse);
    for (final key in [
      'model_override',
      'provider_override',
      'reasoning_effort',
    ]) {
      expect(bodies[2].containsKey(key), isFalse, reason: key);
    }
  });

  test('reads the model options, and a failure as none', () async {
    server.on('GET', '/api/plugins/kanban/model-options', {
      'providers': [
        {
          'slug': 'anthropic',
          'label': 'Anthropic',
          'models': ['claude-opus-4'],
        },
      ],
    });

    final options = await repository.loadModelOptions();

    expect(options.providers.single.displayLabel, 'Anthropic');
    expect(options.providers.single.models.single.id, 'claude-opus-4');

    server.on('GET', '/api/plugins/kanban/model-options', {
      'detail': 'Not Found',
    }, status: 404);
    expect((await repository.loadModelOptions()).providers, isEmpty);
  });

  test('reads a task\'s model override, also after a move', () async {
    server.on(
      'GET',
      '/api/plugins/kanban/tasks/t1',
      kanbanTaskDetailBody(
        kanbanTaskRow(id: 't1')
          ..['model_override'] = 'claude-opus-4'
          ..['provider_override'] = 'anthropic'
          ..['reasoning_effort'] = 'high',
      ),
    );

    final task = (await repository.loadTask('t1')).task.withStatus('ready');

    expect(task.modelOverride, 'claude-opus-4');
    expect(task.providerOverride, 'anthropic');
    expect(task.reasoningEffort, 'high');
  });

  test('sets and clears a task\'s model and effort', () async {
    server.on('PATCH', '/api/plugins/kanban/tasks/t1', {'ok': true});

    await repository.updateTask(
      't1',
      model: const ModelChoice('anthropic', 'claude-opus-4', effort: 'high'),
    );
    await repository.updateTask('t1', modelName: 'gpt-5');
    await repository.updateTask('t1', clearModel: true, clearEffort: true);

    final bodies = [
      for (final r in server.requestsTo(
        'PATCH',
        '/api/plugins/kanban/tasks/t1',
      ))
        jsonBody(r) as Map,
    ];
    expect(bodies[0], containsPair('model_override', 'claude-opus-4'));
    expect(bodies[0], containsPair('provider_override', 'anthropic'));
    expect(bodies[0], containsPair('reasoning_effort', 'high'));
    expect(bodies[0], containsPair('clear_model_override', false));
    expect(bodies[1], containsPair('model_override', 'gpt-5'));
    expect(bodies[1].containsKey('provider_override'), isFalse);
    expect(bodies[2], containsPair('clear_model_override', true));
    expect(bodies[2], containsPair('clear_reasoning_effort', true));
    expect(bodies[2].containsKey('model_override'), isFalse);
  });

  test('sets or clears the effort of many tasks', () async {
    server.on('POST', '/api/plugins/kanban/tasks/bulk', {'results': []});

    await repository.bulkUpdate(['t1', 't2'], effort: 'high');
    await repository.bulkUpdate(['t1'], clearEffort: true);

    final bodies = [
      for (final r in server.requestsTo(
        'POST',
        '/api/plugins/kanban/tasks/bulk',
      ))
        jsonBody(r) as Map,
    ];
    expect(bodies[0], containsPair('ids', ['t1', 't2']));
    expect(bodies[0], containsPair('reasoning_effort', 'high'));
    expect(bodies[0], containsPair('clear_reasoning_effort', false));
    expect(bodies[1], containsPair('clear_reasoning_effort', true));
    expect(bodies[1].containsKey('reasoning_effort'), isFalse);
  });

  test('sends only the fields that change', () async {
    server.on('PATCH', '/api/plugins/kanban/tasks/t1', {'ok': true});

    await repository.updateTask(
      't1',
      status: 'blocked',
      blockReason: 'Waiting',
    );

    final body = jsonBody(
      server.requestsTo('PATCH', '/api/plugins/kanban/tasks/t1').single,
    );
    expect(body, containsPair('status', 'blocked'));
    expect(body, containsPair('block_reason', 'Waiting'));
    expect(body, isNot(contains('title')));
  });

  test('says why the plugin refused', () async {
    server.on('PATCH', '/api/plugins/kanban/tasks/t1', {
      'detail': "Cannot move to 'ready': blocked by parent(s) not done",
    }, status: 409);

    expect(
      repository.updateTask('t1', status: 'ready'),
      throwsA(
        isA<KanbanException>().having(
          (e) => e.message,
          'message',
          contains('blocked by parent'),
        ),
      ),
    );
  });

  test('comments, links, archives and deletes', () async {
    server
      ..on('POST', '/api/plugins/kanban/tasks/t1/comments', {'ok': true})
      ..on('POST', '/api/plugins/kanban/links', {'ok': true})
      ..on('DELETE', '/api/plugins/kanban/links', {'ok': true})
      ..on('POST', '/api/plugins/kanban/tasks/bulk', {'results': []})
      ..on('DELETE', '/api/plugins/kanban/tasks/t1', {'ok': true});

    await repository.addComment('t1', 'Please cover refunds');
    await repository.addLink('t0', 't1');
    await repository.removeLink('t0', 't1');
    await repository.archiveTask('t1');
    await repository.deleteTask('t1');

    expect(
      jsonBody(
        server
            .requestsTo('POST', '/api/plugins/kanban/tasks/t1/comments')
            .single,
      ),
      {'body': 'Please cover refunds'},
    );
    expect(
      jsonBody(server.requestsTo('POST', '/api/plugins/kanban/links').single),
      {'parent_id': 't0', 'child_id': 't1'},
    );
    final unlink = server
        .requestsTo('DELETE', '/api/plugins/kanban/links')
        .single;
    expect(unlink.queryParameters, {'parent_id': 't0', 'child_id': 't1'});
    expect(
      jsonBody(
        server.requestsTo('POST', '/api/plugins/kanban/tasks/bulk').single,
      ),
      containsPair('archive', true),
    );
  });

  test(
    'reads a triage helper that declined as an answer, not an error',
    () async {
      server
        ..on('POST', '/api/plugins/kanban/tasks/t1/decompose', {
          'ok': true,
          'fanout': true,
          'child_ids': ['t2', 't3'],
        })
        ..on('POST', '/api/plugins/kanban/tasks/t1/specify', {
          'ok': false,
          'reason': 'No auxiliary model configured',
        });

      final decomposed = await repository.decomposeTask('t1');
      final specified = await repository.specifyTask('t1');

      expect(decomposed.ok, isTrue);
      expect(decomposed.childIds, ['t2', 't3']);
      expect(specified.ok, isFalse);
      expect(specified.reason, 'No auxiliary model configured');
    },
  );

  test('reclaims a running task and says why it cannot', () async {
    server.on('POST', '/api/plugins/kanban/tasks/t1/reclaim', {'ok': true});
    await repository.reclaimTask('t1', reason: 'stuck');
    expect(
      jsonBody(
        server
            .requestsTo('POST', '/api/plugins/kanban/tasks/t1/reclaim')
            .single,
      ),
      {'reason': 'stuck'},
    );

    server.on('POST', '/api/plugins/kanban/tasks/t1/reclaim', {
      'detail': 'cannot reclaim t1: not running',
    }, status: 409);
    expect(repository.reclaimTask('t1'), throwsA(isA<KanbanException>()));
  });

  test('a bulk change reports only the tasks it could not change', () async {
    server.on('POST', '/api/plugins/kanban/tasks/bulk', {
      'results': [
        {'id': 't1', 'ok': true},
        {'id': 't2', 'ok': false, 'error': 'archive refused'},
      ],
    });

    final failures = await repository.bulkUpdate(['t1', 't2'], archive: true);

    expect(failures.single.id, 't2');
    expect(failures.single.error, 'archive refused');
    final body = jsonBody(
      server.requestsTo('POST', '/api/plugins/kanban/tasks/bulk').single,
    ) as Map;
    expect(body['ids'], ['t1', 't2']);
    expect(body['archive'], true);
  });

  test('nudges the dispatcher', () async {
    server.on('POST', '/api/plugins/kanban/dispatch', {'spawned': []});

    await repository.dispatch(board: 'ops');

    expect(
      server
          .requestsTo('POST', '/api/plugins/kanban/dispatch')
          .single
          .queryParameters['board'],
      'ops',
    );
  });

  test('reads and saves the orchestration settings', () async {
    server
      ..on('GET', '/api/plugins/kanban/orchestration', {
        'orchestrator_profile': 'lead',
        'default_assignee': '',
        'auto_decompose': false,
        'auto_promote_children': true,
        'active_profile': 'default',
      })
      ..on('PUT', '/api/plugins/kanban/orchestration', {
        'orchestrator_profile': '',
        'auto_decompose': true,
        'auto_promote_children': true,
        'active_profile': 'default',
      });

    final loaded = await repository.loadOrchestration();
    final saved = await repository.saveOrchestration(
      orchestratorProfile: '',
      autoDecompose: true,
    );

    expect(loaded.orchestratorProfile, 'lead');
    expect(loaded.autoDecompose, isFalse);
    expect(saved.autoDecompose, isTrue);
    expect(
      jsonBody(
        server.requestsTo('PUT', '/api/plugins/kanban/orchestration').single,
      ),
      {'orchestrator_profile': '', 'auto_decompose': true},
    );
  });

  test('creates, renames and removes boards', () async {
    server
      ..on('POST', '/api/plugins/kanban/boards', {
        'board': {'slug': 'ops'},
      })
      ..on('PATCH', '/api/plugins/kanban/boards/ops', {'board': {}})
      ..on('DELETE', '/api/plugins/kanban/boards/ops', {'result': {}});

    await repository.createBoard(slug: 'ops', name: 'Ops team');
    await repository.renameBoard('ops', name: 'Operations');
    await repository.removeBoard('ops');
    await repository.removeBoard('ops', hardDelete: true);

    expect(
      jsonBody(server.requestsTo('POST', '/api/plugins/kanban/boards').single),
      containsPair('slug', 'ops'),
    );
    expect(
      jsonBody(
        server.requestsTo('PATCH', '/api/plugins/kanban/boards/ops').single,
      ),
      containsPair('name', 'Operations'),
    );
    final deletes = server.requestsTo(
      'DELETE',
      '/api/plugins/kanban/boards/ops',
    );
    expect(deletes.map((r) => r.queryParameters['delete']), [false, true]);
  });

  test('creates, renames and removes boards', () async {
    server
      ..on('POST', '/api/plugins/kanban/boards', {
        'board': {'slug': 'ops'},
      })
      ..on('PATCH', '/api/plugins/kanban/boards/ops', {'board': {}})
      ..on('DELETE', '/api/plugins/kanban/boards/ops', {'result': {}});

    await repository.createBoard(slug: 'ops', name: 'Ops');
    await repository.renameBoard('ops', name: 'Operations');
    await repository.removeBoard('ops');
    await repository.removeBoard('ops', hardDelete: true);

    expect(
      jsonBody(server.requestsTo('POST', '/api/plugins/kanban/boards').single),
      containsPair('slug', 'ops'),
    );
    expect(
      jsonBody(
        server.requestsTo('PATCH', '/api/plugins/kanban/boards/ops').single,
      ),
      containsPair('name', 'Operations'),
    );
    final deletes = server.requestsTo(
      'DELETE',
      '/api/plugins/kanban/boards/ops',
    );
    expect(deletes.map((r) => r.queryParameters['delete']), [false, true]);
  });

  test('a board list answer without the list is an error, not empty', () async {
    server.on('GET', '/api/plugins/kanban/boards', {});

    expect(repository.listBoards(), throwsA(isA<KanbanException>()));
  });

  test('a board row without a slug makes the list unreadable', () async {
    server.on('GET', '/api/plugins/kanban/boards', {
      'boards': [
        {'name': 'Default'},
      ],
    });

    expect(repository.listBoards(), throwsA(isA<KanbanException>()));
  });

  test('an empty board list is unreadable', () async {
    server.on('GET', '/api/plugins/kanban/boards', {'boards': <Object>[]});

    expect(repository.listBoards(), throwsA(isA<KanbanException>()));
  });

  test('a padded board slug makes the list unreadable', () async {
    server.on('GET', '/api/plugins/kanban/boards', {
      'boards': [
        {'slug': ' default '},
      ],
    });

    expect(repository.listBoards(), throwsA(isA<KanbanException>()));
  });

  test('the menu reserved value is not a board slug', () async {
    server.on('GET', '/api/plugins/kanban/boards', {
      'boards': [
        {'slug': '\u0000new'},
      ],
    });

    expect(repository.listBoards(), throwsA(isA<KanbanException>()));
  });

  test('a 64-character slug loads and a 65-character one does not', () async {
    server.on('GET', '/api/plugins/kanban/boards', {
      'boards': [
        {'slug': 'a' * 64},
        {'slug': 'default'},
      ],
    });
    expect((await repository.listBoards()).map((b) => b.slug), [
      'a' * 64,
      'default',
    ]);

    server.on('GET', '/api/plugins/kanban/boards', {
      'boards': [
        {'slug': 'a' * 65},
      ],
    });
    expect(repository.listBoards(), throwsA(isA<KanbanException>()));
  });

  test('reads runs, attachments and diagnostics with the task', () async {
    server.on(
      'GET',
      '/api/plugins/kanban/tasks/t1',
      kanbanTaskDetailBody(
        kanbanTaskRow(id: 't1')
          ..['diagnostics'] = [
            {
              'kind': 'stale',
              'severity': 'error',
              'title': 'Worker stalled',
              'detail': 'No heartbeat',
            },
          ],
        runs: [
          {
            'id': 7,
            'status': 'running',
            'profile': 'coder',
            'started_at': 1780000000,
          },
          {
            'id': 6,
            'status': 'done',
            'outcome': 'completed',
            'started_at': 1779990000,
            'ended_at': 1779999000,
          },
        ],
        attachments: [
          {'id': 3, 'filename': 'spec.pdf', 'size': 2048},
        ],
      ),
    );

    final detail = await repository.loadTask('t1');

    expect(detail.runs.first.active, isTrue);
    expect(detail.runs.last.active, isFalse);
    expect(detail.attachments.single.filename, 'spec.pdf');
    expect(detail.diagnostics.single.title, 'Worker stalled');
  });

  test(
    'reads the worker log, terminates a run and removes an attachment',
    () async {
      server
        ..on('GET', '/api/plugins/kanban/tasks/t1/log', {
          'exists': true,
          'content': 'hello',
          'truncated': true,
        })
        ..on('POST', '/api/plugins/kanban/runs/7/terminate', {'ok': true})
        ..on('DELETE', '/api/plugins/kanban/attachments/3', {'ok': true});

      final log = await repository.loadTaskLog('t1', tail: 500);
      await repository.terminateRun(7, reason: 'stuck');
      await repository.removeAttachment(3);

      expect(log.content, 'hello');
      expect(log.truncated, isTrue);
      expect(
        server
            .requestsTo('GET', '/api/plugins/kanban/tasks/t1/log')
            .single
            .queryParameters['tail'],
        500,
      );
      expect(
        jsonBody(
          server
              .requestsTo('POST', '/api/plugins/kanban/runs/7/terminate')
              .single,
        ),
        {'reason': 'stuck'},
      );
    },
  );

  test('says why a run cannot be terminated', () async {
    server.on('POST', '/api/plugins/kanban/runs/7/terminate', {
      'detail': 'run 7 already ended',
    }, status: 409);

    expect(repository.terminateRun(7), throwsA(isA<KanbanException>()));
  });

  test(
    'reads the reason from a validation error that lists what is wrong',
    () async {
      server.on('POST', '/api/plugins/kanban/boards', {
        'detail': [
          {
            'loc': ['body', 'slug'],
            'msg': 'String should have at least 1 character',
          },
        ],
      }, status: 422);

      expect(
        repository.createBoard(slug: ''),
        throwsA(
          isA<KanbanException>().having(
            (e) => e.message,
            'message',
            contains('at least 1 character'),
          ),
        ),
      );
    },
  );

  test('a refused archive is an error, not a success', () async {
    server.on('POST', '/api/plugins/kanban/tasks/bulk', {
      'results': [
        {'id': 't1', 'ok': false, 'error': 'archive refused'},
      ],
    });

    expect(
      repository.archiveTask('t1'),
      throwsA(
        isA<KanbanException>().having(
          (e) => e.message,
          'message',
          'archive refused',
        ),
      ),
    );
  });

  test('uploads a file as a multipart form', () async {
    server.on('POST', '/api/plugins/kanban/tasks/t1/attachments', {
      'attachment': {'id': 3, 'filename': 'spec.pdf'},
    });

    await repository.uploadAttachment(
      't1',
      'spec.pdf',
      Uint8List.fromList([1, 2, 3, 4]),
      board: 'ops',
    );

    final request = server
        .requestsTo('POST', '/api/plugins/kanban/tasks/t1/attachments')
        .single;
    final form = request.data as FormData;
    expect(form.files.single.value.filename, 'spec.pdf');
    expect(form.files.single.value.length, 4);
    expect(request.queryParameters['board'], 'ops');
  });

  test('says why the plugin refused an upload', () async {
    server.on('POST', '/api/plugins/kanban/tasks/t1/attachments', {
      'detail': 'attachment exceeds 25 MB limit',
    }, status: 413);

    expect(
      repository.uploadAttachment('t1', 'big.bin', Uint8List(1)),
      throwsA(
        isA<KanbanException>().having(
          (e) => e.message,
          'message',
          contains('25 MB'),
        ),
      ),
    );
  });

  test(
    'downloads a file byte for byte, including bytes that are not text',
    () async {
      final bytes = Uint8List.fromList([0, 255, 128, 10, 13, 200]);
      server.on('GET', '/api/plugins/kanban/attachments/3', bytes);
      final withClient = KanbanRepository(server.client());

      final downloaded = await withClient.downloadAttachment(3, board: 'ops');

      expect(downloaded, bytes);
      expect(
        server
            .requestsTo('GET', '/api/plugins/kanban/attachments/3')
            .single
            .queryParameters['board'],
        'ops',
      );
    },
  );

  test('says why a download was refused', () async {
    server.on('GET', '/api/plugins/kanban/attachments/3', {
      'detail': 'attachment file missing on disk',
    }, status: 404);
    final withClient = KanbanRepository(server.client());

    expect(
      withClient.downloadAttachment(3),
      throwsA(
        isA<KanbanException>().having(
          (e) => e.message,
          'message',
          contains('missing on disk'),
        ),
      ),
    );
  });

  test('reads an estimate, and a helper that could not give one', () async {
    server
      ..on('POST', '/api/plugins/kanban/tasks/t1/estimate', {
        'ok': true,
        'est_tokens': 12500,
        'complexity': 'M',
        'rationale': 'Touches several files.',
      })
      ..on('POST', '/api/plugins/kanban/estimate', {
        'ok': false,
        'reason': 'auxiliary client unavailable',
      });

    final task = await repository.estimateTask('t1');
    final draft = await repository.estimateText(
      'Add dark mode',
      body: 'Settings',
    );

    expect(task.ok, isTrue);
    expect(kanbanEstimateSummary(en, task), 'about 13k tokens · medium');
    expect(task.rationale, 'Touches several files.');
    expect(draft.ok, isFalse);
    expect(kanbanEstimateSummary(en, draft), 'auxiliary client unavailable');
    expect(
      jsonBody(
        server.requestsTo('POST', '/api/plugins/kanban/estimate').single,
      ),
      {'title': 'Add dark mode', 'body': 'Settings'},
    );
  });

  test('lists home channels and switches a task on and off', () async {
    server
      ..on('GET', '/api/plugins/kanban/home-channels', {
        'home_channels': [
          {
            'platform': 'telegram',
            'name': 'Ops chat',
            'chat_id': '1',
            'subscribed': true,
          },
          {'platform': 'slack', 'chat_id': '2', 'subscribed': false},
        ],
      })
      ..on('POST', '/api/plugins/kanban/tasks/t1/home-subscribe/slack', {
        'ok': true,
      })
      ..on('DELETE', '/api/plugins/kanban/tasks/t1/home-subscribe/telegram', {
        'ok': true,
      });

    final channels = await repository.loadHomeChannels('t1', board: 'ops');
    await repository.setHomeSubscription('t1', 'slack', subscribed: true);
    await repository.setHomeSubscription('t1', 'telegram', subscribed: false);

    expect(channels.map((c) => (c.platform, c.name, c.subscribed)), [
      ('telegram', 'Ops chat', true),
      ('slack', 'slack', false),
    ]);
    final query = server
        .requestsTo('GET', '/api/plugins/kanban/home-channels')
        .single
        .queryParameters;
    expect(query, {'task_id': 't1', 'board': 'ops'});
  });

  test('says why a home channel could not be subscribed', () async {
    server.on('POST', '/api/plugins/kanban/tasks/t1/home-subscribe/slack', {
      'detail': "No home channel configured for platform 'slack'.",
    }, status: 404);

    expect(
      repository.setHomeSubscription('t1', 'slack', subscribed: true),
      throwsA(isA<KanbanException>()),
    );
  });

  test('an estimate with nothing in it says so instead of showing nothing', () {
    expect(
      kanbanEstimateSummary(
        en,
        KanbanEstimate.fromJson({'ok': true, 'rationale': 'x'}),
      ),
      'No estimate available.',
    );
  });

  test('drops a home channel that names no platform', () async {
    server.on('GET', '/api/plugins/kanban/home-channels', {
      'home_channels': [
        {'name': 'Nameless'},
        {'platform': 5},
        {'platform': 'slack'},
      ],
    });

    final channels = await repository.loadHomeChannels('t1');

    expect(channels.map((c) => c.platform), ['slack']);
  });

  test('reads the active workers and inspects one', () async {
    server
      ..on('GET', '/api/plugins/kanban/workers/active', {
        'workers': [
          {
            'run_id': 7,
            'task_id': 't1',
            'task_title': 'Migrate webhooks',
            'task_assignee': 'coder',
            'profile': 'coder',
            'worker_pid': 4242,
            'started_at': 1780000000,
            'last_heartbeat_at': 1780000300,
          },
          {'oops': true},
        ],
        'count': 1,
      })
      ..on('GET', '/api/plugins/kanban/runs/7/inspect', {
        'alive': true,
        'pid': 4242,
        'cpu_percent': 12.5,
        'memory_rss_bytes': 104857600,
        'num_threads': 9,
        'status': 'sleeping',
      })
      ..on('GET', '/api/plugins/kanban/runs/8/inspect', {
        'alive': false,
        'reason': 'process not found',
      });

    final workers = await repository.loadActiveWorkers(board: 'ops');
    final alive = await repository.inspectRun(7);
    final gone = await repository.inspectRun(8);

    expect(workers.first.taskTitle, 'Migrate webhooks');
    expect(workers.first.pid, 4242);
    expect(
      server
          .requestsTo('GET', '/api/plugins/kanban/workers/active')
          .single
          .queryParameters['board'],
      'ops',
    );
    expect(alive.memoryBytes, 104857600);
    expect(gone.alive, isFalse);
    expect(gone.note, 'process not found');
  });

  test('exports a board and imports it under a new name', () async {
    server
      ..on('POST', '/api/plugins/kanban/boards/ops/export', {
        'board': 'ops',
        'archive': '/srv/hermes/exports/ops.tar.gz',
        'size': 2048,
      })
      ..on('POST', '/api/plugins/kanban/boards/import', {
        'board': 'ops-2',
        'requested_board': 'ops',
        'renamed': true,
      });

    final exported = await repository.exportBoard('ops', logs: true);
    final imported = await repository.importBoard(
      exported.archive,
      slug: 'ops',
      switchToIt: true,
    );

    expect(exported.archive, '/srv/hermes/exports/ops.tar.gz');
    expect(exported.size, 2048);
    expect(imported.board, 'ops-2');
    expect(imported.renamed, isTrue);
    expect(
      jsonBody(
        server
            .requestsTo('POST', '/api/plugins/kanban/boards/ops/export')
            .single,
      ),
      {'output': '', 'attachments': true, 'logs': true},
    );
    expect(
      jsonBody(
        server.requestsTo('POST', '/api/plugins/kanban/boards/import').single,
      ),
      {
        'archive': '/srv/hermes/exports/ops.tar.gz',
        'slug': 'ops',
        'switch': true,
      },
    );
  });

  test('says why an import was refused', () async {
    server.on('POST', '/api/plugins/kanban/boards/import', {
      'detail': 'archive not found: /nope.tar.gz',
    }, status: 404);

    expect(
      repository.importBoard('/nope.tar.gz'),
      throwsA(
        isA<KanbanException>().having(
          (e) => e.message,
          'message',
          contains('not found'),
        ),
      ),
    );
  });
}
