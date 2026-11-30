import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hermes_app/src/plugins/hermes_plugin_manager_repository.dart';
import 'package:hermes_app/src/plugins/installed_plugin.dart';
import 'package:hermes_app/src/plugins/plugin_updates.dart';
import 'package:hermes_app/src/plugins/plugins_controller.dart';

import 'hermes_plugin_manager_repository_test.dart' show hubBody, hubRow;
import 'support/fake_hermes_server.dart';

void main() {
  late FakeHermesServer server;
  late List<(String, Map<String, Object>)> events;
  late PluginsController controller;

  const hub = '/api/dashboard/plugins/hub';

  setUp(() {
    server = FakeHermesServer()
      ..on(
        'GET',
        hub,
        hubBody([hubRow('netbox'), hubRow('kanban', source: 'bundled')]),
      );
    events = [];
    controller = PluginsController(
      HermesPluginManagerRepository(server.client().raw),
      events: (name, [attributes = const {}]) => events.add((name, attributes)),
    );
  });

  tearDown(() => controller.dispose());

  group('loading', () {
    test('is loading until the first answer, then lists the rows', () async {
      final load = controller.load();
      expect(controller.loading, isTrue);

      await load;

      expect(controller.loading, isFalse);
      expect(controller.plugins.map((p) => p.name), ['netbox', 'kanban']);
      expect(controller.failure, isNull);
    });

    test('a failed first load says so and can be retried', () async {
      server.on('GET', hub, {'detail': 'boom'}, status: 500);
      await controller.load();
      expect(controller.failure, PluginsFailure.failed);

      server.on('GET', hub, hubBody([hubRow('netbox')]));
      await controller.load();

      expect(controller.failure, isNull);
      expect(controller.plugins, hasLength(1));
    });

    test('a server without the hub is unsupported', () async {
      server.on('GET', hub, {'detail': 'Not Found'}, status: 404);

      await controller.load();

      expect(controller.failure, PluginsFailure.unsupported);
    });

    test('a refresh keeps the rows while it runs', () async {
      await controller.load();
      final gate = Completer<void>();
      server.onRequest('GET', hub, (_) async {
        await gate.future;
        return (status: 200, body: hubBody([hubRow('only')]));
      });

      final refresh = controller.refresh();
      expect(controller.plugins.map((p) => p.name), ['netbox', 'kanban']);
      expect(controller.loading, isFalse);

      gate.complete();
      expect(await refresh, isTrue);
      expect(controller.plugins.map((p) => p.name), ['only']);
    });

    test('a failed refresh keeps the rows and reports it', () async {
      await controller.load();
      server.on('GET', hub, {'detail': 'boom'}, status: 500);

      expect(await controller.refresh(), isFalse);

      expect(controller.plugins, hasLength(2));
      expect(controller.failure, isNull);
    });
  });

  group('changes', () {
    const enable = '/api/dashboard/agent-plugins/netbox/enable';

    setUp(() => controller.load());

    test(
      'marks the plugin busy, then reloads and reports the outcome',
      () async {
        final gate = Completer<void>();
        server.onRequest('POST', enable, (_) async {
          await gate.future;
          return (status: 200, body: {'ok': true, 'name': 'netbox'});
        });
        server.on('GET', hub, hubBody([hubRow('netbox', status: 'disabled')]));

        final change = controller.setEnabled('netbox', true);
        await Future<void>.delayed(Duration.zero);
        expect(controller.isBusy('netbox'), isTrue);
        expect(controller.isBusy('kanban'), isFalse);

        gate.complete();
        final result = await change;

        expect(result.ok, isTrue);
        expect(controller.isBusy('netbox'), isFalse);
        expect(controller.plugins.single.status, PluginStatus.disabled);
      },
    );

    test('leaves the list alone when the server refuses', () async {
      server.on('POST', enable, {'detail': 'No.'}, status: 400);
      final before = server.requestsTo('GET', hub).length;

      final result = await controller.setEnabled('netbox', true);

      expect(result.ok, isFalse);
      expect(result.message, 'No.');
      expect(server.requestsTo('GET', hub), hasLength(before));
      expect(controller.isBusy('netbox'), isFalse);
    });

    test('routes each action to its call', () async {
      server
        ..on('POST', '/api/dashboard/agent-plugins/netbox/disable', {
          'ok': true,
        })
        ..on('POST', '/api/dashboard/agent-plugins/netbox/update', {
          'ok': true,
          'unchanged': true,
        })
        ..on('DELETE', '/api/dashboard/agent-plugins/netbox', {'ok': true})
        ..on('POST', '/api/dashboard/plugins/netbox/visibility', {'ok': true});

      await controller.setEnabled('netbox', false);
      final update = await controller.update('netbox');
      await controller.remove('netbox');
      await controller.setHidden('netbox', true);

      expect(update.unchanged, isTrue);
      expect(
        server.requests.where((r) => r.method != 'GET').map((r) => r.path),
        [
          '/api/dashboard/agent-plugins/netbox/disable',
          '/api/dashboard/agent-plugins/netbox/update',
          '/api/dashboard/agent-plugins/netbox',
          '/api/dashboard/plugins/netbox/visibility',
        ],
      );
    });
  });

  group('selection', () {
    setUp(() => controller.load());

    test('follows the selected plugin through a reload', () async {
      controller.select('netbox');
      expect(controller.selected?.name, 'netbox');

      server.on('GET', hub, hubBody([hubRow('netbox', status: 'disabled')]));
      await controller.refresh();

      expect(controller.selected?.status, PluginStatus.disabled);
    });

    test('is cleared when the plugin is gone', () async {
      controller.select('netbox');
      server.on('GET', hub, hubBody([hubRow('kanban')]));

      await controller.refresh();

      expect(controller.selected, isNull);
      expect(controller.selectedName, isNull);
    });
  });

  group('telemetry', () {
    setUp(() => controller.load());

    test('logs one event per action without the plugin name', () async {
      server
        ..on('POST', '/api/dashboard/agent-plugins/netbox/enable', {'ok': true})
        ..on('POST', '/api/dashboard/agent-plugins/netbox/disable', {
          'detail': 'secret /home/x',
        }, status: 400)
        ..on('POST', '/api/dashboard/agent-plugins/netbox/update', {
          'ok': true,
          'unchanged': true,
        })
        ..on('DELETE', '/api/dashboard/agent-plugins/netbox', {'ok': true})
        ..on('POST', '/api/dashboard/plugins/netbox/visibility', {'ok': true});

      await controller.setEnabled('netbox', true);
      await controller.setEnabled('netbox', false);
      await controller.update('netbox');
      await controller.remove('netbox');
      await controller.setHidden('netbox', true);

      expect(events.map((e) => e.$1), [
        'plugins.enable.ok',
        'plugins.disable.error',
        'plugins.update.unchanged',
        'plugins.remove.ok',
        'plugins.hide.ok',
      ]);
      for (final (_, attributes) in events) {
        expect(attributes, isEmpty);
      }
    });

    test('logs an updated plugin as ok', () async {
      server.on('POST', '/api/dashboard/agent-plugins/netbox/update', {
        'ok': true,
      });

      await controller.update('netbox');

      expect(events.single.$1, 'plugins.update.ok');
    });
  });

  group('auto-update', () {
    const auto = '/api/dashboard/plugins/auto-update';

    test('is not shown until a read carries a boolean', () async {
      server.on('GET', auto, {'auto_apply': false, 'check_hours': 24});

      expect(controller.autoUpdateLoad, PluginsAutoUpdateLoad.loading);
      expect(controller.autoUpdate, isNull);

      await controller.loadAutoUpdate();

      expect(controller.autoUpdateLoad, PluginsAutoUpdateLoad.ready);
      expect(controller.autoUpdate?.enabled, isFalse);
      expect(controller.autoUpdate?.checkHours, 24);
    });

    test('a read without the flag is a failure, not a guess', () async {
      server.on('GET', auto, {'check_hours': 24});

      await controller.loadAutoUpdate();

      expect(controller.autoUpdateLoad, PluginsAutoUpdateLoad.failed);
      expect(controller.autoUpdate, isNull);
    });

    test('a 404 hides the switch', () async {
      server.on('GET', auto, {'detail': 'Not Found'}, status: 404);

      await controller.loadAutoUpdate();

      expect(controller.autoUpdateLoad, PluginsAutoUpdateLoad.unsupported);
    });

    test('adopts the answer from the write', () async {
      server.on('GET', auto, {'auto_apply': false, 'check_hours': 24});
      await controller.loadAutoUpdate();
      server.on('PUT', auto, {'auto_apply': true, 'check_hours': 24});

      final result = await controller.setAutoUpdate(true);

      expect(result, isA<PluginAutoUpdateWritten>());
      expect(controller.autoUpdate?.enabled, isTrue);
      expect(controller.autoUpdateSaving, isFalse);
      expect(events.map((e) => e.$1), ['plugins.auto_update.on']);
    });

    test('a refusal rolls the switch back with the reason', () async {
      server.on('GET', auto, {'auto_apply': false, 'check_hours': 24});
      await controller.loadAutoUpdate();
      server.on('PUT', auto, {
        'detail': 'Managed by a package manager.',
      }, status: 400);

      await controller.setAutoUpdate(true);

      expect(controller.autoUpdate?.enabled, isFalse);
      expect(controller.autoUpdateProblem, 'Managed by a package manager.');
      expect(controller.autoUpdateLost, isFalse);
      expect(events.single.$1, 'plugins.auto_update.error');
    });

    test('a lost write rolls back, reads once and never resends', () async {
      server.on('GET', auto, {'auto_apply': false, 'check_hours': 24});
      await controller.loadAutoUpdate();
      server.onRequest(
        'PUT',
        auto,
        (request) => throw DioException.receiveTimeout(
          timeout: const Duration(seconds: 30),
          requestOptions: request,
        ),
      );
      server.on('GET', auto, {'auto_apply': true, 'check_hours': 24});

      await controller.setAutoUpdate(true);

      expect(server.requestsTo('PUT', auto), hasLength(1));
      expect(server.requestsTo('GET', auto), hasLength(2));
      expect(controller.autoUpdate?.enabled, isTrue);
      expect(controller.autoUpdateLost, isTrue);
      expect(events.map((e) => e.$1), ['plugins.auto_update.lost']);
    });

    test('a lost write whose read fails keeps the last value', () async {
      server.on('GET', auto, {'auto_apply': false, 'check_hours': 24});
      await controller.loadAutoUpdate();
      server.onRequest(
        'PUT',
        auto,
        (request) => throw DioException.receiveTimeout(
          timeout: const Duration(seconds: 30),
          requestOptions: request,
        ),
      );
      server.on('GET', auto, {'detail': 'boom'}, status: 500);

      await controller.setAutoUpdate(true);

      expect(controller.autoUpdate?.enabled, isFalse);
      expect(controller.autoUpdateLost, isTrue);
    });

    test('a second change while saving sends nothing', () async {
      server.on('GET', auto, {'auto_apply': false, 'check_hours': 24});
      await controller.loadAutoUpdate();
      final gate = Completer<FakeResponse>();
      server.onRequest('PUT', auto, (_) => gate.future);

      final first = controller.setAutoUpdate(true);
      final second = await controller.setAutoUpdate(false);
      gate.complete((
        status: 200,
        body: {'auto_apply': true, 'check_hours': 24},
      ));
      await first;

      expect(second, isNull);
      expect(server.requestsTo('PUT', auto), hasLength(1));
      expect(controller.autoUpdate?.enabled, isTrue);
    });
  });

  group('update all', () {
    const updateAll = '/api/dashboard/agent-plugins/update-all';

    setUp(() async {
      await controller.load();
      expect(controller.updateCandidateCount, 0);
    });

    test('names the plugins the server can update', () async {
      server.on(
        'GET',
        hub,
        hubBody([
          hubRow('netbox', canUpdate: true),
          hubRow('second', canUpdate: true),
          hubRow('removable-only', canRemove: true, canUpdate: false),
          hubRow('bundled', source: 'bundled', canRemove: false),
        ]),
      );

      await controller.refresh();

      expect(controller.updateCandidateCount, 2);
    });

    test('runs one POST, then refreshes once and keeps the summary', () async {
      final gate = Completer<FakeResponse>();
      server.onRequest('POST', updateAll, (_) => gate.future);

      final run = controller.updateAll();
      expect(controller.updateRunPhase, PluginsUpdateRunPhase.running);
      expect(await controller.updateAll(), isNull);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(server.requestsTo('POST', updateAll), hasLength(1));

      server.on('GET', hub, hubBody([hubRow('netbox', canUpdate: true)]));
      gate.complete((
        status: 200,
        body: {
          'results': [
            {'name': 'netbox', 'status': 'updated', 'detail': ''},
            {'name': 'snap', 'status': 'needs_review', 'detail': 'review it'},
          ],
          'skipped': [
            {'name': 'pinned', 'reason': 'pinned with --ref'},
          ],
          'current': 1,
        },
      ));
      final answer = await run;

      expect(answer, isA<PluginUpdateAllDone>());
      expect(controller.updateRunPhase, PluginsUpdateRunPhase.done);
      expect(controller.updateSummary?.updated, 1);
      expect(controller.updateSummary?.needsReview, 1);
      expect(controller.updateSummary?.skippedCount, 1);
      expect(server.requestsTo('GET', hub), hasLength(2));
      expect(events.last.$1, 'plugins.update_all.ok');
      expect(events.last.$2, {
        'updated': 1,
        'needs_review': 1,
        'skipped': 1,
        'failed': 0,
      });
    });

    test('a lost answer refreshes once and never resends', () async {
      server.onRequest(
        'POST',
        updateAll,
        (request) => throw DioException.receiveTimeout(
          timeout: const Duration(minutes: 10),
          requestOptions: request,
        ),
      );

      await controller.updateAll();

      expect(controller.updateRunPhase, PluginsUpdateRunPhase.unconfirmed);
      expect(controller.updateSummary, isNull);
      expect(server.requestsTo('POST', updateAll), hasLength(1));
      expect(server.requestsTo('GET', hub), hasLength(2));
      expect(events.single.$1, 'plugins.update_all.lost');
    });

    test('a refusal keeps the server text and does not refresh', () async {
      server.on('POST', updateAll, {
        'detail': 'Plugins are locked.',
      }, status: 400);

      await controller.updateAll();

      expect(controller.updateRunPhase, PluginsUpdateRunPhase.refused);
      expect(controller.updateProblem, 'Plugins are locked.');
      expect(server.requestsTo('GET', hub), hasLength(1));
      expect(events.single.$1, 'plugins.update_all.error');
    });

    test('a 404 hides the action for this visit', () async {
      server.on('POST', updateAll, {'detail': 'Not Found'}, status: 404);

      await controller.updateAll();

      expect(controller.updateRunPhase, PluginsUpdateRunPhase.unsupported);
      expect(controller.updateAllOffered, isFalse);
      expect(events.single.$1, 'plugins.update_all.unsupported');
    });
  });

  test('a change finishing after dispose does not notify', () async {
    const enable = '/api/dashboard/agent-plugins/netbox/enable';
    final gate = Completer<FakeResponse>();
    server.onRequest('POST', enable, (_) => gate.future);
    final c = PluginsController(
      HermesPluginManagerRepository(server.client().raw),
    );
    final change = c.setEnabled('netbox', true);
    c.dispose();
    gate.complete((status: 200, body: {'ok': true}));

    expect((await change).ok, isTrue);
  });

  test('a change that throws still clears the busy mark', () async {
    final c = PluginsController(_Throwing(server.client().raw));
    var heard = 0;
    c.addListener(() => heard++);

    await expectLater(c.setEnabled('netbox', true), throwsStateError);

    expect(c.isBusy('netbox'), isFalse);
    expect(heard, 2);
    c.dispose();
  });

  test(
    'a bug while loading shows a failure and reaches the reporter',
    () async {
      final previous = FlutterError.onError;
      final reported = <FlutterErrorDetails>[];
      FlutterError.onError = reported.add;
      addTearDown(() => FlutterError.onError = previous);
      final c = PluginsController(_Throwing(server.client().raw));

      await c.load();

      expect(c.failure, PluginsFailure.failed);
      expect(reported.single.exception, isA<StateError>());
      c.dispose();
    },
  );
}

class _Throwing extends HermesPluginManagerRepository {
  _Throwing(super.api);

  @override
  Future<PluginActionResult> setEnabled(String name, bool enabled) =>
      Future.error(StateError('boom'));

  @override
  Future<List<InstalledPlugin>> load() => Future.error(StateError('boom'));
}
