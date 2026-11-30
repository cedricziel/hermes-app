import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hermes_app/src/plugins/hermes_plugin_manager_repository.dart';
import 'package:hermes_app/src/plugins/plugin_updates.dart';

import 'support/fake_hermes_server.dart';

const _autoUpdate = '/api/dashboard/plugins/auto-update';
const _updateAll = '/api/dashboard/agent-plugins/update-all';

void main() {
  late FakeHermesServer server;
  late HermesPluginManagerRepository repository;

  setUp(() {
    server = FakeHermesServer();
    repository = HermesPluginManagerRepository(server.client().raw);
  });

  group('auto-update read', () {
    test('reads auto_apply and check_hours', () async {
      server.on('GET', _autoUpdate, {'auto_apply': false, 'check_hours': 24});

      final state = await repository.loadAutoUpdate();

      expect(state?.enabled, isFalse);
      expect(state?.checkHours, 24);
      expect(
        server.requestsTo('GET', _autoUpdate).single.queryParameters,
        isEmpty,
      );
    });

    test('on, with no usable interval', () async {
      server.on('GET', _autoUpdate, {
        'auto_apply': true,
        'check_hours': 'soon',
      });

      final state = await repository.loadAutoUpdate();

      expect(state?.enabled, isTrue);
      expect(state?.checkHours, isNull);
    });

    test('a body without a boolean auto_apply is no value', () async {
      server.on('GET', _autoUpdate, {'auto_apply': 'yes', 'check_hours': 24});

      expect(await repository.loadAutoUpdate(), isNull);
    });

    test('a 404 is an old server', () async {
      server.on('GET', _autoUpdate, {'detail': 'Not Found'}, status: 404);

      await expectLater(
        repository.loadAutoUpdate(),
        throwsA(isA<PluginsUnsupported>()),
      );
    });

    test('a 405 is an old server too', () async {
      server.on('GET', _autoUpdate, {
        'detail': 'Method Not Allowed',
      }, status: 405);

      await expectLater(
        repository.loadAutoUpdate(),
        throwsA(isA<PluginsUnsupported>()),
      );
    });
  });

  group('auto-update write', () {
    test('sends the flag once and adopts the answer', () async {
      server.on('PUT', _autoUpdate, {'auto_apply': true, 'check_hours': 6});

      final result = await repository.setAutoUpdate(true);

      final request = server.requestsTo('PUT', _autoUpdate).single;
      expect(jsonBody(request), {'enabled': true});
      expect(request.queryParameters, isEmpty);
      expect(result, isA<PluginAutoUpdateWritten>());
      expect((result as PluginAutoUpdateWritten).state.enabled, isTrue);
      expect(result.state.checkHours, 6);
    });

    test('a refusal carries the server\'s reason', () async {
      server.on('PUT', _autoUpdate, {
        'detail': "This Hermes install's configuration is managed by a package manager",
      }, status: 400);

      final result = await repository.setAutoUpdate(true);

      expect(result, isA<PluginAutoUpdateRefused>());
      expect(
        (result as PluginAutoUpdateRefused).message,
        contains('package manager'),
      );
    });

    test('a refusal without a reason keeps none', () async {
      server.on('PUT', _autoUpdate, {}, status: 400);

      final result = await repository.setAutoUpdate(true);

      expect((result as PluginAutoUpdateRefused).message, isNull);
    });

    test('a timeout is unconfirmed', () async {
      server.onRequest(
        'PUT',
        _autoUpdate,
        (request) => throw DioException.receiveTimeout(
          timeout: const Duration(seconds: 30),
          requestOptions: request,
        ),
      );

      expect(
        await repository.setAutoUpdate(true),
        isA<PluginAutoUpdateUnconfirmed>(),
      );
    });

    test('a 5xx is unconfirmed', () async {
      server.on('PUT', _autoUpdate, {'detail': 'boom'}, status: 503);

      expect(
        await repository.setAutoUpdate(true),
        isA<PluginAutoUpdateUnconfirmed>(),
      );
    });

    test('a local throw is unconfirmed', () async {
      server.onRequest('PUT', _autoUpdate, (_) => throw StateError('boom'));

      expect(
        await repository.setAutoUpdate(true),
        isA<PluginAutoUpdateUnconfirmed>(),
      );
    });

    test('an answer without the flag is unconfirmed', () async {
      server.on('PUT', _autoUpdate, {'ok': true});

      expect(
        await repository.setAutoUpdate(true),
        isA<PluginAutoUpdateUnconfirmed>(),
      );
    });
  });

  group('update all', () {
    test('sends one POST and parses the run', () async {
      server.on('POST', _updateAll, {
        'results': [
          {'name': 'netbox', 'status': 'updated', 'detail': ''},
          {'name': 'snap', 'status': 'current', 'detail': ''},
          {'name': 'git-thing', 'status': 'needs_review', 'detail': 'caution'},
          {'name': 'broken', 'status': 'failed', 'detail': 'no such repo'},
          {'name': 'future', 'status': 'sideways', 'detail': ''},
          {'status': 'updated', 'detail': ''},
          'nope',
        ],
        'skipped': [
          {'name': 'pinned', 'reason': 'pinned with --ref'},
          {'reason': 'no name'},
        ],
        'current': 2,
      });

      final answer = await repository.updateAll();

      expect(server.requestsTo('POST', _updateAll), hasLength(1));
      expect(
        server.requestsTo('POST', _updateAll).single.queryParameters,
        isEmpty,
      );
      expect(answer, isA<PluginUpdateAllDone>());
      final summary = (answer as PluginUpdateAllDone).summary;
      expect(summary.results.map((r) => r.name), [
        'netbox',
        'snap',
        'git-thing',
        'broken',
        'future',
      ]);
      expect(summary.results.last.status, PluginUpdateStatus.finished);
      expect(summary.updated, 1);
      expect(summary.alreadyCurrent, 3);
      expect(summary.needsReview, 1);
      expect(summary.failed, 1);
      expect(summary.skipped.single.name, 'pinned');
      expect(summary.skipped.single.reason, 'pinned with --ref');
      expect(summary.skippedCount, 1);
    });

    test('missing lists read as an empty run', () async {
      server.on('POST', _updateAll, <String, Object?>{});

      final answer = await repository.updateAll();

      final summary = (answer as PluginUpdateAllDone).summary;
      expect(summary.results, isEmpty);
      expect(summary.skipped, isEmpty);
      expect(summary.namesAnything, isFalse);
    });

    test('a body that is not an object is unconfirmed', () async {
      server.on('POST', _updateAll, ['not', 'a', 'summary']);

      expect(await repository.updateAll(), isA<PluginUpdateAllUnconfirmed>());
    });

    test('a timeout is unconfirmed and sends nothing else', () async {
      server.onRequest(
        'POST',
        _updateAll,
        (request) => throw DioException.receiveTimeout(
          timeout: const Duration(minutes: 10),
          requestOptions: request,
        ),
      );

      expect(await repository.updateAll(), isA<PluginUpdateAllUnconfirmed>());
      expect(server.requestsTo('POST', _updateAll), hasLength(1));
    });

    test('a 5xx is unconfirmed', () async {
      server.on('POST', _updateAll, {'detail': 'boom'}, status: 500);

      expect(await repository.updateAll(), isA<PluginUpdateAllUnconfirmed>());
    });

    test('a 404 means the server has no update-all route', () async {
      server.on('POST', _updateAll, {'detail': 'Not Found'}, status: 404);

      expect(await repository.updateAll(), isA<PluginUpdateAllUnsupported>());
    });

    test('a 405 means the same', () async {
      server.on('POST', _updateAll, {
        'detail': 'Method Not Allowed',
      }, status: 405);

      expect(await repository.updateAll(), isA<PluginUpdateAllUnsupported>());
    });

    test('a refusal carries the server\'s reason', () async {
      server.on('POST', _updateAll, {
        'detail': 'Plugins are locked.',
      }, status: 400);

      final answer = await repository.updateAll();

      expect(answer, isA<PluginUpdateAllRefused>());
      expect((answer as PluginUpdateAllRefused).message, 'Plugins are locked.');
    });

    test('a refusal without a reason keeps none', () async {
      server.on('POST', _updateAll, {}, status: 409);

      expect(
        (await repository.updateAll() as PluginUpdateAllRefused).message,
        isNull,
      );
    });
  });
}
