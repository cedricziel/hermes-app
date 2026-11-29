import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hermes_app/src/agent_messages/agent_delivery.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/hermes_chat_repository.dart';

import 'support/fake_hermes_server.dart';

void main() {
  late FakeHermesServer server;
  late HermesChatRepository repository;

  setUp(() {
    server = FakeHermesServer();
    repository = HermesChatRepository(server.client().raw);
  });

  test('backend display metadata preserves attributed delivery text', () async {
    server.on(
      'GET',
      '/api/sessions/bot/messages',
      messageListBody('bot', [
        {
          ...messageRow(
            id: 1,
            role: 'user',
            content: 'internal process payload',
          ),
          'display_kind': 'process_complete',
          'display_metadata': {
            'display_text': 'Writer (@writer): delivery reply',
          },
        },
      ]),
    );
    final messages = await repository.loadMessages('bot', profile: 'research');
    expect(messages.single.displayText, 'Writer (@writer): delivery reply');
    expect(messages.single.content, 'internal process payload');
  });

  group('working folder', () {
    test('keeps cwd next to the git root a row also holds', () async {
      server.on(
        'GET',
        '/api/sessions',
        sessionListBody([
          sessionRow(id: 's1', title: 'Both')
            ..['cwd'] = '/srv/project/app'
            ..['git_repo_root'] = '/srv/project',
          sessionRow(id: 's2', title: 'Only cwd')..['cwd'] = '/srv/other/',
          sessionRow(id: 's3', title: 'Blank')..['cwd'] = '  ',
          sessionRow(id: 's5', title: 'Spaces')..['cwd'] = '/srv/a b ',
          sessionRow(id: 's4', title: 'Neither'),
        ]),
      );

      final threads = await repository.loadThreads();

      expect(threads.map((t) => t.workingDirectory), [
        '/srv/project/app',
        '/srv/other/',
        null,
        '/srv/a b ',
        null,
      ]);
      expect(threads.first.folderPath, '/srv/project');
    });
  });

  group('branch parent', () {
    test('a list row names its parent by the _branched_from marker', () async {
      server.on(
        'GET',
        '/api/sessions',
        sessionListBody([
          sessionRow(id: 'branch', title: 'Branch')..['_branched_from'] = 'p1',
          sessionRow(id: 'plain', title: 'Plain'),
        ]),
      );

      final threads = await repository.loadThreads();

      expect(threads.map((t) => t.branchParentId), ['p1', null]);
    });

    test('the single row names it too', () async {
      server.on(
        'GET',
        '/api/sessions/branch',
        sessionDetailRow(id: 'branch', title: 'Branch')
          ..['_branched_from'] = 'p1',
      );

      final thread = await repository.loadThread('branch');

      expect(thread?.branchParentId, 'p1');
    });

    test('a reset is not a branch', () async {
      server.on(
        'GET',
        '/api/sessions',
        sessionListBody([
          sessionRow(id: 'reset', title: 'Reset')
            ..['_branched_from'] = 'p1'
            ..['_reset_from'] = 'p0',
          sessionRow(id: 'reset-only', title: 'Reset only')
            ..['_reset_from'] = 'p0',
        ]),
      );

      final threads = await repository.loadThreads();

      expect(threads.map((t) => t.branchParentId), [null, null]);
    });

    test('parent_session_id alone is a compression or a sub-agent', () async {
      server.on(
        'GET',
        '/api/sessions',
        sessionListBody([
          sessionRow(id: 'tip', title: 'Tip')
            ..['parent_session_id'] = 'root'
            ..['continuation_kind'] = 'compression',
          sessionRow(id: 'sub', title: 'Sub-agent')
            ..['parent_session_id'] = 'root',
        ]),
      );

      final threads = await repository.loadThreads();

      expect(threads.map((t) => t.branchParentId), [null, null]);
      expect(threads.map((t) => t.title), ['Tip', 'Sub-agent']);
    });

    test('a blank or malformed marker leaves the row a plain chat', () async {
      server.on(
        'GET',
        '/api/sessions',
        sessionListBody([
          sessionRow(id: 'empty', title: 'Empty')..['_branched_from'] = '',
          sessionRow(id: 'blank', title: 'Blank')..['_branched_from'] = '  ',
          sessionRow(id: 'number', title: 'Number')..['_branched_from'] = 7,
          sessionRow(id: 'map', title: 'Map')
            ..['_branched_from'] = {'id': 'p1'},
          sessionRow(id: 'null', title: 'Null')..['_branched_from'] = null,
        ]),
      );

      final threads = await repository.loadThreads();

      expect(threads.map((t) => t.id), [
        'empty',
        'blank',
        'number',
        'map',
        'null',
      ]);
      expect(threads.map((t) => t.branchParentId), everyElement(isNull));
    });
  });

  group('loadThreads', () {
    test('asks the dashboard for the most recently active sessions', () async {
      server.on('GET', '/api/sessions', sessionListBody([]));

      await repository.loadThreads();

      final request = server.requestsTo('GET', '/api/sessions').single;
      expect(request.queryParameters['order'], 'recent');
    });

    test('lists the sessions of the profile it was asked for', () async {
      server.on('GET', '/api/sessions', sessionListBody([]));

      await repository.loadThreads(profile: 'work');

      final request = server.requestsTo('GET', '/api/sessions').single;
      expect(request.queryParameters['profile'], 'work');
    });

    test('leaves the profile to the dashboard when none is given', () async {
      server.on('GET', '/api/sessions', sessionListBody([]));

      await repository.loadThreads();

      final request = server.requestsTo('GET', '/api/sessions').single;
      expect(request.queryParameters.containsKey('profile'), isFalse);
    });

    test(
      'maps each session row to a thread, keeping the server order',
      () async {
        server.on(
          'GET',
          '/api/sessions',
          sessionListBody([
            sessionRow(id: 's-new', title: 'Newest', lastActive: 1780000600),
            sessionRow(id: 's-old', title: 'Oldest', lastActive: 1780000100),
          ]),
        );

        final threads = await repository.loadThreads();

        expect(threads.map((t) => t.id), ['s-new', 's-old']);
        expect(threads.map((t) => t.title), ['Newest', 'Oldest']);
        expect(
          threads.first.updatedAt,
          DateTime.fromMillisecondsSinceEpoch(1780000600 * 1000),
        );
      },
    );

    test('falls back to the preview when a session has no title', () async {
      server.on(
        'GET',
        '/api/sessions',
        sessionListBody([
          sessionRow(id: 's1', preview: 'What broke at 02:14?'),
        ]),
      );

      final threads = await repository.loadThreads();

      expect(threads.single.title, 'What broke at 02:14?');
    });

    test(
      'titles a session with neither title nor preview "Untitled chat"',
      () async {
        server.on(
          'GET',
          '/api/sessions',
          sessionListBody([sessionRow(id: 's1')]),
        );

        final threads = await repository.loadThreads();

        expect(threads.single.title, 'Untitled chat');
      },
    );

    test('returns threads without messages; those load on demand', () async {
      server.on(
        'GET',
        '/api/sessions',
        sessionListBody([sessionRow(id: 's1', title: 'A')]),
      );

      final threads = await repository.loadThreads();

      expect(threads.single.messages, isEmpty);
      expect(
        server.requests.where((r) => r.path.endsWith('/messages')),
        isEmpty,
      );
    });

    test('surfaces a server error as a DioException', () async {
      server.on('GET', '/api/sessions', {'detail': 'boom'}, status: 500);

      expect(repository.loadThreads(), throwsA(isA<DioException>()));
    });

    test('a profile whose store is not initialized lists no chats', () async {
      server.on('GET', '/api/sessions', {
        'detail':
            "Session store is not initialized. Start this profile's "
            'gateway to initialize it.',
      }, status: 503);

      expect(await repository.loadThreads(), isEmpty);
    });

    test('another 503 still surfaces as a DioException', () async {
      server.on('GET', '/api/sessions', {
        'detail': 'storage_unavailable',
      }, status: 503);

      expect(repository.loadThreads(), throwsA(isA<DioException>()));
    });
  });

  group('loadThreadPage', () {
    test('asks for the first page without archived sessions', () async {
      server.on('GET', '/api/sessions', sessionListBody([]));

      await repository.loadThreadPage();

      final query = server
          .requestsTo('GET', '/api/sessions')
          .single
          .queryParameters;
      expect(query['limit'], 50);
      expect(query['offset'], 0);
      expect(query['archived'], 'exclude');
    });

    test('reports whether more sessions follow and where they start', () async {
      server.on(
        'GET',
        '/api/sessions',
        sessionListBody([sessionRow(id: 's1')], total: 120, limit: 1),
      );

      final page = await repository.loadThreadPage(limit: 1);

      expect(page.hasMore, isTrue);
      expect(page.nextOffset, 1);
    });

    test('has no more sessions once the page reaches the total', () async {
      server.on(
        'GET',
        '/api/sessions',
        sessionListBody([sessionRow(id: 's2')], total: 2, limit: 1, offset: 1),
      );

      final page = await repository.loadThreadPage(limit: 1, offset: 1);

      expect(server.requests.single.queryParameters['offset'], 1);
      expect(page.hasMore, isFalse);
    });

    test('marks pinned sessions and every thread as server-backed', () async {
      server.on(
        'GET',
        '/api/sessions',
        sessionListBody([
          sessionRow(id: 's1', pinned: true),
          sessionRow(id: 's2'),
        ]),
      );

      final page = await repository.loadThreadPage();

      expect(page.threads.map((t) => t.pinned), [true, false]);
      expect(page.threads.every((t) => t.remote), isTrue);
    });

    test('guesses from the row count when the total is missing', () async {
      server.on('GET', '/api/sessions', {
        'sessions': [sessionRow(id: 's1'), sessionRow(id: 's2')],
      });

      final page = await repository.loadThreadPage(limit: 2);

      expect(page.hasMore, isTrue);
    });
  });

  group('renameThread', () {
    test('patches the title and returns the stored one', () async {
      server.on(
        'PATCH',
        '/api/sessions/s1',
        sessionPatchBody(title: 'Release notes'),
      );

      final stored = await repository.renameThread('s1', 'Release notes');

      expect(stored.title, 'Release notes');
      final body = (jsonBody(
        server.requestsTo('PATCH', '/api/sessions/s1').single,
      ) as Map).cast<String, Object?>();
      expect(body['title'], 'Release notes');
    });

    test(
      'a mutation hands back the revision it left, for the next one',
      () async {
        server.on('PATCH', '/api/sessions/s1', {
          'ok': true,
          'revision': 6,
          'execution_generation': 2,
        });

        final written = await repository.setPinned(
          's1',
          true,
          revision: 5,
          generation: 2,
        );

        expect(written.revision, 6);
        expect(written.generation, 2);
        // The counter the answer named is what the next mutation must send.
        server.on('PATCH', '/api/sessions/s1', sessionPatchBody());
        await repository.setPinned('s1', false, revision: written.revision);
        expect(
          (jsonBody(server.requestsTo('PATCH', '/api/sessions/s1').last)
              as Map)['expected_revision'],
          6,
        );
      },
    );

    test('surfaces a rejected title as a DioException', () async {
      server.on('PATCH', '/api/sessions/s1', {
        'detail': 'Title already in use',
      }, status: 400);

      expect(
        repository.renameThread('s1', 'Taken'),
        throwsA(isA<DioException>()),
      );
    });
  });

  group('setPinned', () {
    for (final pinned in [true, false]) {
      test('patches only the pinned flag to $pinned', () async {
        server.on(
          'PATCH',
          '/api/sessions/s1',
          sessionPatchBody(flags: {'pinned': pinned}),
        );

        await repository.setPinned('s1', pinned);

        final body = (jsonBody(
          server.requestsTo('PATCH', '/api/sessions/s1').single,
        ) as Map).cast<String, Object?>();
        expect(body['pinned'], pinned);
      });
    }
  });

  group('archiveThread', () {
    test('patches only the archived flag', () async {
      server.on(
        'PATCH',
        '/api/sessions/s1',
        sessionPatchBody(flags: {'archived': true}),
      );

      await repository.archiveThread('s1');

      final body = (jsonBody(
        server.requestsTo('PATCH', '/api/sessions/s1').single,
      ) as Map).cast<String, Object?>();
      expect(body['archived'], true);
    });

    test('surfaces a missing session as a DioException', () async {
      server.on('PATCH', '/api/sessions/s1', {
        'detail': 'Session not found',
      }, status: 404);

      expect(repository.archiveThread('s1'), throwsA(isA<DioException>()));
    });
  });

  group('unread', () {
    Future<ChatThread> listed(Map<String, Object?> row) async {
      server.on('GET', '/api/sessions', sessionListBody([row]));
      return (await repository.loadThreads()).single;
    }

    test('a listed chat is unread only when the dashboard says so', () async {
      expect((await listed(sessionRow(id: 's1', unread: true))).unread, isTrue);
      expect(
        (await listed(sessionRow(id: 's1', unread: false))).unread,
        isFalse,
      );
      expect((await listed(sessionRow(id: 's1'))).unread, isFalse);
    });

    Future<ChatThread?> fetched(Map<String, Object?> row) async {
      server.on('GET', '/api/sessions/s1', row);
      return repository.loadThread('s1');
    }

    test('a fetched chat is unread when active after it was read', () async {
      final active = await fetched(
        sessionDetailRow(
          id: 's1',
          lastActivityAt: 1780000100,
          lastReadAt: 1780000050,
        ),
      );
      expect(active!.unread, isTrue);
      final marked = await fetched(sessionDetailRow(id: 's1', lastReadAt: 0));
      expect(marked!.unread, isTrue);
    });

    test('a fetched chat never tracked or read since is not unread', () async {
      final never = await fetched(sessionDetailRow(id: 's1'));
      expect(never!.unread, isFalse);
      final read = await fetched(
        sessionDetailRow(
          id: 's1',
          lastActivityAt: 1780000100,
          lastReadAt: 1780000200,
        ),
      );
      expect(read!.unread, isFalse);
    });
  });

  group('loadDeliveries', () {
    test(
      'asks for the profile\'s messages from Hermes, newest first',
      () async {
        server.on('GET', '/api/sessions', sessionListBody([]));

        await repository.loadDeliveries(profile: 'work', offset: 20);

        expect(
          server.requestsTo('GET', '/api/sessions').single.queryParameters,
          allOf([
            for (final entry in {
              'source': 'hermes_app',
              'order': 'created',
              'archived': 'exclude',
              'limit': 20,
              'offset': 20,
              'profile': 'work',
            }.entries)
              containsPair(entry.key, entry.value),
          ]),
        );
      },
    );

    test('reads the fields a look needs and skips unusable rows', () async {
      server.on(
        'GET',
        '/api/sessions',
        sessionListBody([
          sessionRow(
            id: 'hermes-app-a',
            title: 'Message: Report',
            startedAt: 1780000100.5,
            messageCount: 1,
            unread: true,
          ),
          sessionRow(id: 'hermes-app-b', messageCount: 0),
          {...sessionRow(id: 'hermes-app-e')}..remove('message_count'),
          sessionRow(id: 'cli-chat', unread: true),
          {...sessionRow(id: 'hermes-app-c'), 'started_at': null},
          {...sessionRow(id: 'hermes-app-d')}..remove('id'),
        ]),
      );

      final rows = (await repository.loadDeliveries()).deliveries;

      expect(
        [for (final row in rows) row.id],
        ['hermes-app-a', 'hermes-app-b', 'hermes-app-e'],
      );
      expect(rows.first.title, 'Message: Report');
      expect(rows.first.startedAt, 1780000100.5);
      expect(rows.first.messageCount, 1);
      expect(rows.first.unread, isTrue);
      expect(rows[1].unread, isFalse);
      expect(rows[1].messageCount, 0);
      expect(rows.last.messageCount, 1);
    });

    group('the page', () {
      List<Map<String, Object?>> rows(int count, {int appChatEvery = 2}) => [
        for (var i = 0; i < count; i++)
          sessionRow(
            id: i % appChatEvery == 0 ? 'hermes-app-$i' : 'chat-$i',
            startedAt: 1780000000.0 - i,
          ),
      ];

      Future<DeliveryPage> page(
        List<Map<String, Object?>> rows, {
        int? total,
        int offset = 0,
      }) {
        server.on('GET', '/api/sessions', sessionListBody(rows, total: total));
        return repository.loadDeliveries(offset: offset);
      }

      test(
        'is judged by the rows listed, not by the deliveries among them',
        () async {
          final result = await page(rows(20), total: 100);

          expect(result.deliveries, hasLength(10));
          expect(result.full, isTrue);
          expect(result.oldestStartedAt, 1780000000.0 - 19);
        },
      );

      test('counts a pinned row inside the window', () async {
        final listed = rows(20, appChatEvery: 20)
          ..[5] = sessionRow(id: 'hermes-app-pinned', pinned: true);

        final result = await page(listed, total: 100);

        expect(result.full, isTrue);
        expect(
          result.deliveries.map((d) => d.id),
          contains('hermes-app-pinned'),
        );
      });

      test(
        'measures the window, not the pinned rows added behind it',
        () async {
          final listed = [
            ...rows(20),
            sessionRow(id: 'hermes-app-pinned', startedAt: 1.0, pinned: true),
          ];

          final result = await page(listed, total: 100);

          expect(result.oldestStartedAt, 1780000000.0 - 19);
          expect(result.deliveries, hasLength(11));
        },
      );

      test('lists the start time of every row in the window', () async {
        final listed = [
          ...rows(20),
          sessionRow(id: 'hermes-app-pinned', startedAt: 1.0, pinned: true),
        ];

        final result = await page(listed, total: 100);

        expect(result.listed, hasLength(20));
        expect(result.listed.first, 1780000000.0);
      });

      test('skips an archived delivery the pinned rows bring back', () async {
        final listed = [
          ...rows(3),
          {
            ...sessionRow(id: 'hermes-app-archived', pinned: true),
            'archived': true,
          },
        ];

        final result = await page(listed);

        expect(
          result.deliveries.map((d) => d.id),
          isNot(contains('hermes-app-archived')),
        );
        expect(result.listed, hasLength(3));
      });

      test(
        'is the last when fewer rows came back than were asked for',
        () async {
          final result = await page(rows(7), total: 7);

          expect(result.full, isFalse);
        },
      );

      test('is the last when the list ends with it', () async {
        final result = await page(rows(20), total: 40, offset: 20);

        expect(result.full, isFalse);
      });
    });
  });

  group('markRead', () {
    test('patches only the unread flag, under its profile', () async {
      server.on(
        'PATCH',
        '/api/sessions/s1',
        sessionPatchBody(flags: {'unread': false}),
      );

      await repository.markRead('s1', profile: 'work');

      final body = (jsonBody(
        server.requestsTo('PATCH', '/api/sessions/s1').single,
      ) as Map).cast<String, Object?>();
      expect(body['unread'], false);
      expect(body['profile'], 'work');
    });
  });

  group('deleteThread', () {
    test('deletes the session', () async {
      server.on('DELETE', '/api/sessions/s1', {'ok': true});

      await repository.deleteThread('s1');

      expect(server.requestsTo('DELETE', '/api/sessions/s1'), hasLength(1));
    });

    test('surfaces a server error as a DioException', () async {
      server.on('DELETE', '/api/sessions/s1', {'detail': 'boom'}, status: 500);

      expect(repository.deleteThread('s1'), throwsA(isA<DioException>()));
    });
  });

  group('the mutation fence', () {
    void snapshot(int revision, int generation) =>
        server.on('GET', '/api/sessions/s1/mutation-snapshot', {
          'session_id': 's1',
          'exists': true,
          'runtime_revision': revision,
          'runtime_generation': generation,
        });

    Map<String, Object?> patched() =>
        (jsonBody(server.requestsTo('PATCH', '/api/sessions/s1').single) as Map)
            .cast<String, Object?>();

    test('a patch names the row the snapshot reported', () async {
      snapshot(7, 3);
      server.on(
        'PATCH',
        '/api/sessions/s1',
        sessionPatchBody(flags: {'pinned': true}),
      );

      await repository.setPinned('s1', true);

      expect(patched()['expected_revision'], 7);
      expect(patched()['expected_generation'], 3);
      expect(patched()['request_id'], isA<String>());
    });

    test('a delete names the same row in its query', () async {
      snapshot(7, 3);
      server.on('DELETE', '/api/sessions/s1', {'ok': true});

      await repository.deleteThread('s1');

      final query = server
          .requestsTo('DELETE', '/api/sessions/s1')
          .single
          .queryParameters;
      expect(query['expected_revision'], 7);
      expect(query['expected_generation'], 3);
    });

    test('a stale counter reads the snapshot once and sends again', () async {
      snapshot(9, 2);
      var calls = 0;
      server.onRequest('PATCH', '/api/sessions/s1', (request) {
        calls++;
        return calls == 1
            ? (status: 409, body: {'detail': 'revision_conflict'})
            : (status: 200, body: sessionPatchBody(flags: {'pinned': true}));
      });

      await repository.setPinned('s1', true, revision: 5);

      expect(calls, 2);
      expect(
        (jsonBody(server.requestsTo('PATCH', '/api/sessions/s1').last)
            as Map)['expected_revision'],
        9,
      );
    });

    test('a second conflict surfaces after one retry', () async {
      snapshot(9, 2);
      var calls = 0;
      server.onRequest('PATCH', '/api/sessions/s1', (request) {
        calls++;
        return (status: 409, body: {'detail': 'revision_conflict'});
      });

      await expectLater(
        repository.setPinned('s1', true, revision: 5),
        throwsA(isA<DioException>()),
      );
      expect(calls, 2);
      expect(
        server.requestsTo('GET', '/api/sessions/s1/mutation-snapshot'),
        hasLength(1),
      );
    });

    for (final detail in ['session_busy', 'client_upgrade_required: old app']) {
      test('a $detail 409 is not retried', () async {
        var calls = 0;
        server.onRequest('PATCH', '/api/sessions/s1', (request) {
          calls++;
          return (status: 409, body: {'detail': detail});
        });

        await expectLater(
          repository.setPinned('s1', true, revision: 5),
          throwsA(isA<DioException>()),
        );
        expect(calls, 1);
        expect(
          server.requestsTo('GET', '/api/sessions/s1/mutation-snapshot'),
          isEmpty,
        );
      });
    }

    test('a delete retry names the snapshot revision and generation', () async {
      snapshot(9, 3);
      var calls = 0;
      server.onRequest('DELETE', '/api/sessions/s1', (request) {
        calls++;
        return calls == 1
            ? (status: 409, body: {'detail': 'stale_generation'})
            : (status: 200, body: {'ok': true});
      });

      await repository.deleteThread('s1', revision: 5);

      final query = server
          .requestsTo('DELETE', '/api/sessions/s1')
          .last
          .queryParameters;
      expect(query['expected_revision'], 9);
      expect(query['expected_generation'], 3);
      expect(calls, 2);
    });

    test('a listed row carries its counters, so no snapshot is read', () async {
      server
        ..on(
          'GET',
          '/api/sessions',
          sessionListBody([
            {
              ...sessionRow(id: 's1'),
              'runtime_revision': 5,
              'runtime_generation': 2,
            },
          ]),
        )
        ..on('PATCH', '/api/sessions/s1', sessionPatchBody());
      final thread = (await repository.loadThreads()).single;
      expect(thread.runtimeRevision, 5);
      expect(thread.runtimeGeneration, 2);

      await repository.markRead(
        's1',
        revision: thread.runtimeRevision,
        generation: thread.runtimeGeneration,
      );

      expect(
        server.requestsTo('GET', '/api/sessions/s1/mutation-snapshot'),
        isEmpty,
      );
      expect(patched()['expected_revision'], 5);
    });

    test('a session the snapshot does not hold is revision zero', () async {
      server.on('GET', '/api/sessions/s1/mutation-snapshot', {
        'session_id': 's1',
        'exists': false,
        'runtime_revision': 0,
        'runtime_generation': null,
      });
      server.on('DELETE', '/api/sessions/s1', {
        'ok': true,
        'already_absent': true,
      });

      await repository.deleteThread('s1');

      expect(
        server
            .requestsTo('DELETE', '/api/sessions/s1')
            .single
            .queryParameters['expected_revision'],
        0,
      );
    });
  });

  group('under a profile', () {
    setUp(() {
      server
        ..on('GET', '/api/sessions', sessionListBody([]))
        ..on('PATCH', '/api/sessions/s1', sessionPatchBody())
        ..on('DELETE', '/api/sessions/s1', {'ok': true});
    });

    test('a page is listed from that profile', () async {
      await repository.loadThreadPage(profile: 'work');

      final request = server.requestsTo('GET', '/api/sessions').single;
      expect(request.queryParameters['profile'], 'work');
    });

    test('renaming names it in the body', () async {
      await repository.renameThread('s1', 'New', profile: 'work');

      final body = (jsonBody(
        server.requestsTo('PATCH', '/api/sessions/s1').single,
      ) as Map).cast<String, Object?>();
      expect(body['title'], 'New');
      expect(body['profile'], 'work');
    });

    test('pinning names it in the body', () async {
      await repository.setPinned('s1', true, profile: 'work');

      final body = (jsonBody(
        server.requestsTo('PATCH', '/api/sessions/s1').single,
      ) as Map).cast<String, Object?>();
      expect(body['pinned'], true);
      expect(body['profile'], 'work');
    });

    test('archiving names it in the body', () async {
      await repository.archiveThread('s1', profile: 'work');

      final body = (jsonBody(
        server.requestsTo('PATCH', '/api/sessions/s1').single,
      ) as Map).cast<String, Object?>();
      expect(body['archived'], true);
      expect(body['profile'], 'work');
    });

    test('deleting names it in the query', () async {
      await repository.deleteThread('s1', profile: 'work');

      final request = server.requestsTo('DELETE', '/api/sessions/s1').single;
      expect(request.queryParameters['profile'], 'work');
    });
  });

  group('loadMessagePage', () {
    List<Map<String, Object?>> rows(int from, int to) => [
      for (var id = from; id <= to; id++)
        messageRow(id: id, role: 'user', content: 'm$id'),
    ];

    test('asks for the latest rows, newest end first', () async {
      server.on('GET', '/api/sessions/s1/messages', messageListBody('s1', []));

      await repository.loadMessagePage('s1', limit: 40);

      final query = server
          .requestsTo('GET', '/api/sessions/s1/messages')
          .single
          .queryParameters;
      expect(query['order'], 'latest');
      expect(query['limit'], 40);
      expect(query['offset'], 0);
    });

    test('says more remain when the page came back full', () async {
      server.on(
        'GET',
        '/api/sessions/s1/messages',
        messageListBody('s1', rows(61, 100)),
      );

      final page = await repository.loadMessagePage('s1', limit: 40);

      expect(page.messages, hasLength(40));
      expect(page.rows, 40);
      expect(page.hasMore, isTrue);
    });

    test('skips a message row without an id', () async {
      server.on(
        'GET',
        '/api/sessions/s1/messages',
        messageListBody('s1', [
          messageRow(id: 1, role: 'user', content: 'kept'),
          {...messageRow(id: 2, role: 'user', content: 'no id')}..remove('id'),
          {...messageRow(id: 3, role: 'user', content: 'also none')}
            ..remove('id'),
        ]),
      );

      final page = await repository.loadMessagePage('s1', limit: 40);

      expect(page.messages.map((m) => m.content), ['kept']);
      expect(page.rows, 3);
    });

    test('says nothing remains when the page came back short', () async {
      server.on(
        'GET',
        '/api/sessions/s1/messages',
        messageListBody('s1', rows(1, 10)),
      );

      final page = await repository.loadMessagePage('s1', limit: 40);

      expect(page.hasMore, isFalse);
    });

    test('rereads a few newer rows so a call keeps its result', () async {
      server.on(
        'GET',
        '/api/sessions/s1/messages',
        messageListBody('s1', [
          messageRow(
            id: 40,
            role: 'assistant',
            toolCalls: [functionCall('terminal', '{"command":"ls"}')],
          ),
          messageRow(
            id: 41,
            role: 'tool',
            toolCallId: 'call_terminal',
            content: 'a.txt',
          ),
        ]),
      );

      final page = await repository.loadMessagePage(
        's1',
        limit: 40,
        offset: 40,
      );

      final query = server
          .requestsTo('GET', '/api/sessions/s1/messages')
          .single
          .queryParameters;
      expect(query['offset'], lessThan(40));
      expect(query['limit'], greaterThan(40));
      expect(page.messages.single.toolCalls.single.result, 'a.txt');
    });

    test('counts only the rows beyond the reread', () async {
      server.on(
        'GET',
        '/api/sessions/s1/messages',
        messageListBody('s1', rows(1, 60)),
      );

      final page = await repository.loadMessagePage(
        's1',
        limit: 40,
        offset: 40,
      );

      expect(page.rows, 40);
      expect(page.hasMore, isTrue);
    });
  });

  group('loadMessages', () {
    Future<List<ChatMessage>> load(List<Map<String, Object?>> rows) {
      server.on(
        'GET',
        '/api/sessions/s1/messages',
        messageListBody('s1', rows),
      );
      return repository.loadMessages('s1');
    }

    test('reads how Hermes typed a row and which rows are prompts', () async {
      final messages = await load([
        messageRow(id: 1, role: 'user', content: 'Fix the build'),
        {
          ...messageRow(id: 2, role: 'user', content: '[System: nudge]'),
          'display_kind': 'hidden',
        },
        {
          ...messageRow(id: 3, role: 'user', content: '<steer marker>'),
          'display_kind': 'steer',
          'display_content': 'use the cache',
        },
        {
          ...messageRow(id: 4, role: 'user', content: '[System note: …]'),
          'display_kind': 'auto_continue',
        },
        {
          ...messageRow(
            id: 5,
            role: 'user',
            content: '[CONTEXT COMPACTION] summary\n\nAnd the tests?',
          ),
          'display_content': 'And the tests?',
        },
        {
          ...messageRow(id: 6, role: 'user', content: '[CONTEXT COMPACTION] x'),
          'display_content': [
            {'type': 'text', 'text': 'And the docs?'},
          ],
        },
      ]);

      expect(messages.map((m) => (m.content, m.displayKind, m.isPrompt)), [
        ('Fix the build', null, true),
        ('use the cache', 'steer', true),
        ('[System note: …]', 'auto_continue', false),
        ('And the tests?', null, true),
        ('And the docs?', null, true),
      ]);
    });

    test('maps user and assistant rows to chat messages in order', () async {
      final messages = await load([
        messageRow(id: 1, role: 'user', content: 'Why did it fail?'),
        messageRow(id: 2, role: 'assistant', content: 'A reset connection.'),
      ]);

      expect(messages.map((m) => m.role), [ChatRole.user, ChatRole.assistant]);
      expect(messages.map((m) => m.content), [
        'Why did it fail?',
        'A reset connection.',
      ]);
      expect(messages.every((m) => m.status == MessageStatus.sent), isTrue);
    });

    test('gives each message a distinct id derived from its row id', () async {
      final messages = await load([
        messageRow(id: 11, role: 'user', content: 'a'),
        messageRow(id: 12, role: 'assistant', content: 'b'),
      ]);

      expect(messages.map((m) => m.id), ['s1-11', 's1-12']);
    });

    test('reads timestamps as epoch seconds', () async {
      final messages = await load([
        messageRow(id: 1, role: 'user', content: 'a', timestamp: 1780000123.5),
      ]);

      expect(
        messages.single.createdAt,
        DateTime.fromMillisecondsSinceEpoch(1780000123500),
      );
    });

    test('requests the messages of the session it was asked for', () async {
      await load([]);

      expect(
        server.requestsTo('GET', '/api/sessions/s1/messages'),
        hasLength(1),
      );
    });

    test('reads the session from the profile it was asked for', () async {
      server.on('GET', '/api/sessions/s1/messages', messageListBody('s1', []));

      await repository.loadMessages('s1', profile: 'work');

      final request = server
          .requestsTo('GET', '/api/sessions/s1/messages')
          .single;
      expect(request.queryParameters['profile'], 'work');
    });

    test('leaves the profile to the dashboard when none is given', () async {
      await load([]);

      final request = server
          .requestsTo('GET', '/api/sessions/s1/messages')
          .single;
      expect(request.queryParameters.containsKey('profile'), isFalse);
    });

    test('omits system rows from the transcript', () async {
      final messages = await load([
        messageRow(id: 1, role: 'system', content: 'You are Hermes.'),
        messageRow(id: 2, role: 'user', content: 'hi'),
      ]);

      expect(messages.map((m) => m.content), ['hi']);
    });

    test(
      'keeps an assistant turn\'s reasoning and ignores a non-string',
      () async {
        final messages = await load([
          messageRow(
            id: 1,
            role: 'assistant',
            content: 'a',
            reasoning: 'Because.',
          ),
          messageRow(id: 2, role: 'assistant', content: 'b', reasoning: 7),
          messageRow(id: 3, role: 'assistant', content: 'c'),
        ]);

        expect(messages.map((m) => m.reasoning), ['Because.', '', '']);
      },
    );

    test('attaches an assistant turn\'s tool calls to that message', () async {
      final messages = await load([
        messageRow(id: 1, role: 'user', content: 'check the logs'),
        messageRow(
          id: 2,
          role: 'assistant',
          content: 'Looking.',
          toolCalls: [functionCall('search_logs', '{"query":"02:14"}')],
        ),
      ]);

      final call = messages.last.toolCalls.single;
      expect(call.name, 'search_logs');
      expect(call.summary, '02:14');
      expect(call.args, {'query': '02:14'});
      expect(call.status, ToolCallStatus.completed);
    });

    test('keeps arguments that are not a JSON object as the summary', () async {
      final messages = await load([
        messageRow(
          id: 1,
          role: 'assistant',
          content: 'a',
          toolCalls: [functionCall('shell', 'ls -la')],
        ),
      ]);

      final call = messages.single.toolCalls.single;
      expect(call.summary, 'ls -la');
      expect(call.args, isNull);
    });

    test('reads arguments stored as a JSON object', () async {
      final messages = await load([
        messageRow(
          id: 1,
          role: 'assistant',
          content: 'a',
          toolCalls: [
            {
              'id': 'call_1',
              'type': 'function',
              'function': {
                'name': 'search_logs',
                'arguments': {'query': '02:14'},
              },
            },
          ],
        ),
      ]);

      final call = messages.single.toolCalls.single;
      expect(call.name, 'search_logs');
      expect(call.args, {'query': '02:14'});
    });

    test('loads a call whose arguments are neither text nor object', () async {
      final messages = await load([
        messageRow(
          id: 1,
          role: 'assistant',
          content: 'a',
          toolCalls: [
            {
              'id': 'call_1',
              'type': 'function',
              'function': {'name': 'shell', 'arguments': 42},
            },
          ],
        ),
      ]);

      final call = messages.single.toolCalls.single;
      expect(call.name, 'shell');
      expect(call.args, isNull);
    });

    test('reads how a call ended from its result', () async {
      final messages = await load([
        messageRow(
          id: 1,
          role: 'assistant',
          toolCalls: [
            functionCall('ok', '{}'),
            functionCall('exit', '{}'),
            functionCall('blocked', '{}'),
            functionCall('stopped', '{}'),
            functionCall('unanswered', '{}'),
          ],
        ),
        messageRow(
          id: 2,
          role: 'tool',
          toolCallId: 'call_ok',
          content: '{"output":"a","exit_code":0,"error":null}',
        ),
        messageRow(
          id: 3,
          role: 'tool',
          toolCallId: 'call_exit',
          content: '{"output":"failing","exit_code":3,"error":null}',
        ),
        messageRow(
          id: 4,
          role: 'tool',
          toolCallId: 'call_blocked',
          content: '{"output":"","exit_code":-1,"error":"BLOCKED: denied"}',
        ),
        messageRow(
          id: 5,
          role: 'tool',
          toolCallId: 'call_stopped',
          content:
              '{"output":"[Command interrupted]","exit_code":130,"error":null}',
        ),
      ]);

      expect(messages.single.toolCalls.map((c) => c.status), [
        ToolCallStatus.completed,
        ToolCallStatus.error,
        ToolCallStatus.error,
        ToolCallStatus.cancelled,
        ToolCallStatus.completed,
      ]);
    });

    test('puts text a turn wrote ahead of the calls it made', () async {
      final messages = await load([
        messageRow(
          id: 1,
          role: 'assistant',
          content: 'Checking first.',
          toolCalls: [functionCall('terminal', '{"command":"ls"}')],
        ),
      ]);

      final m = messages.single;
      expect(m.content, isEmpty);
      expect(m.sealedProse.map((p) => (p.text, p.beforeToolCall)), [
        ('Checking first.', 0),
      ]);
    });

    test('renders attributed tool-call prose once before the call', () async {
      final messages = await load([
        {
          ...messageRow(
            id: 1,
            role: 'assistant',
            content: 'Stored tool preface',
            toolCalls: [functionCall('terminal', '{"command":"ls"}')],
          ),
          'display_metadata': {'display_text': 'Writer: attributed preface'},
        },
      ]);

      final message = messages.single;
      expect(message.sealedProse.single.text, 'Writer: attributed preface');
      expect(message.displayText, isNull);
    });

    test('puts a tool result row on the call it answers', () async {
      final messages = await load([
        messageRow(
          id: 1,
          role: 'assistant',
          toolCalls: [functionCall('a', '{}'), functionCall('b', '{}')],
        ),
        messageRow(
          id: 2,
          role: 'tool',
          toolCallId: 'call_b',
          content: '3 matches',
        ),
      ]);

      expect(messages.single.toolCalls.map((c) => c.result), ['', '3 matches']);
    });

    test('keeps a tool turn\'s reasoning ahead of its first call', () async {
      final messages = await load([
        messageRow(
          id: 1,
          role: 'assistant',
          reasoning: 'Look first.',
          toolCalls: [functionCall('a', '{}'), functionCall('b', '{}')],
        ),
      ]);

      expect(messages.single.reasoning, isEmpty);
      expect(messages.single.toolCalls.map((c) => c.reasoning), [
        'Look first.',
        '',
      ]);
    });

    test(
      'folds tool result rows into the call instead of showing them',
      () async {
        final messages = await load([
          messageRow(
            id: 1,
            role: 'assistant',
            toolCalls: [functionCall('search_logs', '{}')],
          ),
          messageRow(
            id: 2,
            role: 'tool',
            toolName: 'search_logs',
            content: '3 matches',
          ),
          messageRow(id: 3, role: 'assistant', content: 'Found 3.'),
        ]);

        expect(messages.map((m) => m.content), ['', 'Found 3.']);
      },
    );

    test(
      'treats a tool-calling turn with null content as empty text',
      () async {
        final messages = await load([
          messageRow(
            id: 1,
            role: 'assistant',
            content: null,
            toolCalls: [functionCall('run_shell', '{"cmd":"ls"}')],
          ),
        ]);

        expect(messages.single.content, isEmpty);
        expect(messages.single.toolCalls.single.name, 'run_shell');
      },
    );

    test(
      'reads the attachments of a user message back from its text',
      () async {
        final messages = await load([
          messageRow(
            id: 1,
            role: 'user',
            content: 'look\n@image:/home/u/.hermes/images/a.png\n@file:r.pdf',
          ),
        ]);

        final message = messages.single;
        expect(message.content, 'look');
        expect(message.attachments.map((a) => (a.name, a.kind)), [
          ('a.png', AttachmentKind.image),
          ('r.pdf', AttachmentKind.file),
        ]);
      },
    );

    test('loads a message whose content is a list of parts', () async {
      final messages = await load([
        messageRow(
          id: 1,
          role: 'user',
          content: [
            {'type': 'text', 'text': 'what is this?\n@image:/x/pic.png'},
            {
              'type': 'image_url',
              'image_url': {'url': 'data:image/png;base64,iVBORw0KGgo='},
            },
          ],
        ),
        messageRow(id: 2, role: 'assistant', content: 'A picture.'),
      ]);

      expect(messages.map((m) => m.content), ['what is this?', 'A picture.']);
      expect(messages.first.attachments.single.name, 'pic.png');
      expect(messages.first.attachments.single.bytes, isNotNull);
    });

    test('leaves an assistant message that names a file as it is', () async {
      final messages = await load([
        messageRow(id: 1, role: 'assistant', content: 'Saved.\n@file:out.txt'),
      ]);

      expect(messages.single.content, 'Saved.\n@file:out.txt');
      expect(messages.single.attachments, isEmpty);
    });

    test('skips a row it cannot read and keeps the rest', () async {
      final messages = await load([
        messageRow(id: 1, role: 'user', content: 'before'),
        messageRow(id: 2, role: 'user', content: 42),
        messageRow(id: 3, role: 'assistant', content: 'after'),
      ]);

      expect(messages.map((m) => m.content), ['before', 'after']);
    });

    test('surfaces a missing session as a DioException', () async {
      server.on('GET', '/api/sessions/gone/messages', {
        'detail': 'Session not found',
      }, status: 404);

      expect(repository.loadMessages('gone'), throwsA(isA<DioException>()));
    });
  });

  group('searchThreads', () {
    test('searches the profile it was asked for', () async {
      server.on('GET', '/api/sessions/search', {'results': []});

      await repository.searchThreads('backup', profile: 'work');

      final request = server.requestsTo('GET', '/api/sessions/search').single;
      expect(request.queryParameters['q'], 'backup');
      expect(request.queryParameters['profile'], 'work');
      expect(request.queryParameters['limit'], 20);
    });

    test('tags each hit with the profile it was found in', () async {
      server.on('GET', '/api/sessions/search', {
        'results': [
          {'session_id': 's1', 'title': 'Backup'},
        ],
      });

      final hits = await repository.searchThreads('backup', profile: 'work');

      expect(hits.single.profile, 'work');
    });

    test('maps each row to a hit with its title and matched text', () async {
      server.on('GET', '/api/sessions/search', {
        'results': [
          {
            'session_id': 's-tip',
            'id': 's-tip',
            'lineage_root': 's-root',
            'title': 'Nightly backup',
            'snippet': 'the >>>backup<<< failed at >>>02<<<:14',
            'role': 'user',
            'last_active': 1780000600,
            'session_started': 1780000000,
          },
        ],
      });

      final hits = await repository.searchThreads('backup');

      final hit = hits.single;
      expect(hit.id, 's-tip');
      expect(hit.title, 'Nightly backup');
      expect(hit.snippet, [
        (text: 'the ', match: false),
        (text: 'backup', match: true),
        (text: ' failed at ', match: false),
        (text: '02', match: true),
        (text: ':14', match: false),
      ]);
      expect(
        hit.updatedAt,
        DateTime.fromMillisecondsSinceEpoch(1780000600 * 1000),
      );
    });

    test('reads a row without id, title or recency leniently', () async {
      server.on('GET', '/api/sessions/search', {
        'results': [
          {
            'session_id': 's1',
            'preview': 'What broke?',
            'snippet': 'Session ID: s1',
            'session_started': 1780000000,
          },
          {'snippet': 'no id'},
          'not a row',
        ],
      });

      final hits = await repository.searchThreads('s1');

      final hit = hits.single;
      expect(hit.id, 's1');
      expect(hit.title, 'What broke?');
      expect(hit.snippet, [(text: 'Session ID: s1', match: false)]);
      expect(
        hit.updatedAt,
        DateTime.fromMillisecondsSinceEpoch(1780000000 * 1000),
      );
    });

    test('sends nothing for a blank query', () async {
      final hits = await repository.searchThreads('  ');

      expect(hits, isEmpty);
      expect(server.requests, isEmpty);
    });
  });
}
