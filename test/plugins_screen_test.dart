import 'dart:async';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/api/hermes_repositories.dart';
import 'package:hermes_app/src/plugins/hermes_plugin_manager_repository.dart';
import 'package:hermes_app/src/telemetry/telemetry.dart';
import 'package:hermes_app/src/plugins/plugins_screen.dart';
import 'package:hermes_app/src/widgets/grouped_action_row.dart';
import 'package:hermes_app/src/widgets/grouped_list.dart';
import 'package:provider/provider.dart';

import 'hermes_plugin_manager_repository_test.dart' show hubBody, hubRow;
import 'support/accessibility.dart';
import 'support/fake_hermes_server.dart';

const _hub = '/api/dashboard/plugins/hub';
const _agent = '/api/dashboard/agent-plugins';
const _autoUpdate = '/api/dashboard/plugins/auto-update';
const _updateAll = '$_agent/update-all';

Finder _row(String name) => find.byKey(ValueKey('plugin-row-$name'));

Finder _switch(String key) =>
    find.descendant(of: find.byKey(Key(key)), matching: find.byType(Switch));

void main() {
  late FakeHermesServer server;
  setUp(() {
    server = FakeHermesServer()
      ..on(
        'GET',
        _hub,
        hubBody([
          hubRow('netbox', description: 'Query NetBox'),
          hubRow('kanban', source: 'bundled', canRemove: false),
        ]),
      )
      ..on('GET', _autoUpdate, {'auto_apply': false, 'check_hours': 24});
  });

  Future<void> pump(
    WidgetTester tester, {
    double width = 400,
    bool settle = true,
  }) async {
    tester.view
      ..physicalSize = Size(width, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: PluginsScreen(
          repository: HermesPluginManagerRepository(server.client().raw),
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  Finder inDetail(Finder finder) => find.descendant(
    of: find.byKey(const Key('plugin-detail')),
    matching: finder,
  );

  group('list', () {
    testWidgets('shows a spinner, then the plugins in the server\'s order', (
      tester,
    ) async {
      final gate = Completer<void>();
      server.onRequest('GET', _hub, (_) async {
        await gate.future;
        return (status: 200, body: hubBody([hubRow('zeta'), hubRow('alpha')]));
      });

      await pump(tester, settle: false);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      gate.complete();
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(
        tester.getTopLeft(_row('zeta')).dy,
        lessThan(tester.getTopLeft(_row('alpha')).dy),
      );
    });

    testWidgets('says so when there are no plugins', (tester) async {
      server.on('GET', _hub, hubBody([]));

      await pump(tester);

      expect(find.text('No plugins installed'), findsOneWidget);
    });

    testWidgets('offers Retry after a failed first load', (tester) async {
      server.on('GET', _hub, {'detail': 'boom'}, status: 500);
      await pump(tester);
      expect(find.text('Could not load plugins'), findsOneWidget);

      server.on('GET', _hub, hubBody([hubRow('netbox')]));
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(_row('netbox'), findsOneWidget);
      expect(find.text('Could not load plugins'), findsNothing);
    });

    testWidgets('says the list is unavailable on an old server', (
      tester,
    ) async {
      server.on('GET', _hub, {'detail': 'Not Found'}, status: 404);

      await pump(tester);

      expect(
        find.text('The plugin list is not available on this server'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('marks status, source, login and removal on each row', (
      tester,
    ) async {
      server.on(
        'GET',
        _hub,
        hubBody([
          hubRow('on', status: 'enabled'),
          hubRow('off', status: 'disabled'),
          hubRow('idle', status: 'inactive'),
          hubRow('kanban', source: 'bundled'),
          hubRow('spotify', authRequired: true),
          hubRow('old', removedReason: 'unsafe network call'),
        ]),
      );

      await pump(tester);

      expect(find.text('On'), findsNWidgets(4));
      expect(find.text('Off'), findsOneWidget);
      expect(find.text('Inactive'), findsOneWidget);
      expect(find.textContaining('Bundled'), findsOneWidget);
      expect(find.text('Needs login'), findsOneWidget);
      expect(find.text('Removed: unsafe network call'), findsOneWidget);
    });

    testWidgets('shortens a long description in the list, not in the details', (
      tester,
    ) async {
      final long = List.filled(40, 'word').join(' ');
      server.on('GET', _hub, hubBody([hubRow('netbox', description: long)]));

      await pump(tester, width: 1000);
      expect(tester.widget<Text>(find.text(long)).maxLines, 1);

      await tester.tap(_row('netbox'));
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(inDetail(find.text(long))).maxLines, isNull);
    });

    testWidgets('pull to refresh loads again and keeps the rows', (
      tester,
    ) async {
      await pump(tester);

      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(server.requestsTo('GET', _hub), hasLength(2));
      expect(_row('netbox'), findsOneWidget);
    });

    testWidgets('tells the user when a refresh fails', (tester) async {
      await pump(tester);
      server.on('GET', _hub, {'detail': 'boom'}, status: 500);

      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(find.text('Could not refresh plugins'), findsOneWidget);
      expect(_row('netbox'), findsOneWidget);
    });
  });

  group('updates', () {
    Finder updateAllRow() => find.byKey(const Key('plugins-update-all'));

    Future<void> confirmUpdateAll(WidgetTester tester) async {
      await tester.tap(updateAllRow());
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Update all'));
      await tester.pumpAndSettle();
    }

    testWidgets('shows no switch before the auto-update read answers', (
      tester,
    ) async {
      final gate = Completer<FakeResponse>();
      server.onRequest('GET', _autoUpdate, (_) => gate.future);

      await pump(tester, settle: false);
      for (var i = 0; i < 20 && _row('netbox').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }

      expect(_row('netbox'), findsOneWidget);
      expect(find.byKey(const Key('plugins-auto-update')), findsNothing);

      gate.complete((
        status: 200,
        body: {'auto_apply': false, 'check_hours': 24},
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('plugins-auto-update')), findsOneWidget);
    });

    testWidgets('shows the auto-update switch only after its read', (
      tester,
    ) async {
      await pump(tester);

      expect(find.byKey(const Key('plugins-auto-update')), findsOneWidget);
      expect(
        tester.widget<Switch>(_switch('plugins-auto-update')).value,
        isFalse,
      );
      expect(
        find.textContaining('Hermes checks every 24 hours'),
        findsOneWidget,
      );
      expect(find.text('Update all'), findsOneWidget);
    });

    testWidgets('does not guess a value the read did not carry', (
      tester,
    ) async {
      server.on('GET', _autoUpdate, {'check_hours': 24});

      await pump(tester);

      expect(find.byKey(const Key('plugins-auto-update')), findsNothing);
      expect(
        find.byKey(const Key('plugins-auto-update-retry')),
        findsOneWidget,
      );
      expect(find.text("Couldn't read this setting."), findsOneWidget);
    });

    testWidgets('retries a failed auto-update read', (tester) async {
      server.on('GET', _autoUpdate, {'detail': 'boom'}, status: 500);
      await pump(tester);

      expect(find.text('Try again'), findsOneWidget);
      server.on('GET', _autoUpdate, {'auto_apply': true, 'check_hours': 6});
      await tester.tap(find.byKey(const Key('plugins-auto-update-retry')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('plugins-auto-update')), findsOneWidget);
      expect(
        tester.widget<Switch>(_switch('plugins-auto-update')).value,
        isTrue,
      );
      expect(
        find.textContaining('Hermes checks every 6 hours'),
        findsOneWidget,
      );
    });

    testWidgets('hides both controls on a server without the routes', (
      tester,
    ) async {
      server
        ..on('GET', _autoUpdate, {'detail': 'Not Found'}, status: 404)
        ..on('POST', _updateAll, {'detail': 'Not Found'}, status: 404);
      await pump(tester);

      expect(find.byKey(const Key('plugins-auto-update')), findsNothing);
      await confirmUpdateAll(tester);

      expect(updateAllRow(), findsNothing);
      expect(find.text('PLUGIN UPDATES'), findsNothing);
    });

    testWidgets('names the count and sends nothing when cancelled', (
      tester,
    ) async {
      server.on(
        'GET',
        _hub,
        hubBody([
          hubRow('netbox', canUpdate: true),
          hubRow('removable-only', canRemove: true, canUpdate: false),
          hubRow('bundled', source: 'bundled', canRemove: false),
        ]),
      );
      await pump(tester);

      await tester.tap(updateAllRow());
      await tester.pumpAndSettle();

      expect(find.text('Update all plugins?'), findsOneWidget);
      expect(
        find.textContaining('1 plugin can update. Hermes also checks the rest'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(server.requestsTo('POST', _updateAll), isEmpty);
      expect(find.text('Update all plugins?'), findsNothing);
    });

    testWidgets('sends one POST, shows progress and then the summary', (
      tester,
    ) async {
      final gate = Completer<FakeResponse>();
      server
        ..on('GET', _hub, hubBody([hubRow('netbox', canUpdate: true)]))
        ..onRequest('POST', _updateAll, (_) => gate.future);
      await pump(tester);

      await tester.tap(updateAllRow());
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Update all'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Updating plugins…'), findsOneWidget);
      expect(server.requestsTo('POST', _updateAll), hasLength(1));

      server.on(
        'GET',
        _hub,
        hubBody([hubRow('netbox', canUpdate: true, status: 'enabled')]),
      );
      gate.complete((
        status: 200,
        body: {
          'results': [
            {'name': 'netbox', 'status': 'updated', 'detail': ''},
          ],
          'skipped': <Object?>[],
          'current': 0,
        },
      ));
      await tester.pumpAndSettle();

      expect(find.text('Updated 1 plugin'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('plugin-update-result-netbox')),
        findsOneWidget,
      );
      expect(find.text('Updated'), findsOneWidget);
      expect(server.requestsTo('GET', _hub), hasLength(2));
    });

    testWidgets('summarises held back, skipped and failed plugins', (
      tester,
    ) async {
      server
        ..on('GET', _hub, hubBody([hubRow('netbox', canUpdate: true)]))
        ..on('POST', _updateAll, {
          'results': [
            {'name': 'netbox', 'status': 'updated', 'detail': ''},
            {
              'name': 'snap',
              'status': 'needs_review',
              'detail': 'Widens access',
            },
            {'name': 'broken', 'status': 'failed', 'detail': 'No such repo'},
          ],
          'skipped': [
            {'name': 'pinned', 'reason': 'Pinned with --ref'},
          ],
          'current': 2,
        });
      await pump(tester);

      await confirmUpdateAll(tester);

      expect(find.text('Updated 1 plugin'), findsOneWidget);
      expect(
        find.text('1 needs review · 1 skipped · 1 failed'),
        findsOneWidget,
      );
      expect(find.text('Widens access'), findsOneWidget);
      expect(find.text('No such repo'), findsOneWidget);
      expect(find.text('Pinned with --ref'), findsOneWidget);
      expect(find.text('Needs review'), findsOneWidget);
      expect(find.text('Skipped'), findsOneWidget);
      expect(find.text('Failed'), findsOneWidget);
      expect(
        find.textContaining('Use the plugin\'s own Update action'),
        findsOneWidget,
      );
    });

    testWidgets('says a lost run may still be going and never resends', (
      tester,
    ) async {
      server
        ..on('GET', _hub, hubBody([hubRow('netbox', canUpdate: true)]))
        ..onRequest(
          'POST',
          _updateAll,
          (request) => throw DioException.receiveTimeout(
            timeout: const Duration(minutes: 10),
            requestOptions: request,
          ),
        );
      await pump(tester);

      await confirmUpdateAll(tester);

      expect(find.text("Couldn't confirm the update"), findsOneWidget);
      expect(
        find.textContaining('It may still be running on the server'),
        findsOneWidget,
      );
      expect(server.requestsTo('POST', _updateAll), hasLength(1));
      expect(server.requestsTo('GET', _hub), hasLength(2));
    });

    testWidgets('shows the server\'s reason when the run is refused', (
      tester,
    ) async {
      server
        ..on('GET', _hub, hubBody([hubRow('netbox', canUpdate: true)]))
        ..on('POST', _updateAll, {
          'detail': 'Plugins are locked.',
        }, status: 400);
      await pump(tester);

      await confirmUpdateAll(tester);

      expect(find.text('Plugins are locked.'), findsOneWidget);
      expect(server.requestsTo('GET', _hub), hasLength(1));
    });

    testWidgets('turns auto-update on and adopts the answer', (tester) async {
      server.on('PUT', _autoUpdate, {'auto_apply': true, 'check_hours': 24});
      await pump(tester);

      await tester.tap(_switch('plugins-auto-update'));
      await tester.pumpAndSettle();

      expect(jsonBody(server.requestsTo('PUT', _autoUpdate).single), {
        'enabled': true,
      });
      expect(
        tester.widget<Switch>(_switch('plugins-auto-update')).value,
        isTrue,
      );
    });

    testWidgets('puts the switch back when the server refuses', (tester) async {
      server.on('PUT', _autoUpdate, {
        'detail': 'Managed by a package manager.',
      }, status: 400);
      await pump(tester);

      await tester.tap(_switch('plugins-auto-update'));
      await tester.pumpAndSettle();

      expect(
        tester.widget<Switch>(_switch('plugins-auto-update')).value,
        isFalse,
      );
      expect(find.text('Managed by a package manager.'), findsOneWidget);
    });

    testWidgets('says the fallback when the refusal gives no reason', (
      tester,
    ) async {
      server.on('PUT', _autoUpdate, {}, status: 400);
      await pump(tester);

      await tester.tap(_switch('plugins-auto-update'));
      await tester.pumpAndSettle();

      expect(
        tester.widget<Switch>(_switch('plugins-auto-update')).value,
        isFalse,
      );
      expect(find.text('Could not change auto-update'), findsOneWidget);
    });

    testWidgets('confirms a lost switch write by reading it once', (
      tester,
    ) async {
      server
        ..onRequest(
          'PUT',
          _autoUpdate,
          (request) => throw DioException.receiveTimeout(
            timeout: const Duration(seconds: 30),
            requestOptions: request,
          ),
        )
        ..on('GET', _autoUpdate, {'auto_apply': true, 'check_hours': 24});
      await pump(tester);

      await tester.tap(_switch('plugins-auto-update'));
      await tester.pumpAndSettle();

      expect(server.requestsTo('PUT', _autoUpdate), hasLength(1));
      expect(
        tester.widget<Switch>(_switch('plugins-auto-update')).value,
        isTrue,
      );
      expect(
        find.text("Couldn't confirm the setting. Pull to refresh."),
        findsOneWidget,
      );
    });

    testWidgets('disables Update all with no plugins and says why', (
      tester,
    ) async {
      server.on('GET', _hub, hubBody([]));
      await pump(tester);

      expect(
        find.text('Hermes checks every installed plugin for updates.'),
        findsOneWidget,
      );
      expect(tester.widget<GroupedActionRow>(updateAllRow()).onPressed, isNull);
    });
  });

  group('details', () {
    testWidgets('dismissing details stays on the pushed plugin list', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(400, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: const Scaffold(body: Text('Chats')),
        ),
      );
      navigator.currentState!.push<void>(
        MaterialPageRoute(
          builder: (_) => PluginsScreen(
            repository: HermesPluginManagerRepository(server.client().raw),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(_row('netbox'));
      await tester.pumpAndSettle();

      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsNothing);
      expect(_row('netbox'), findsOneWidget);
      expect(find.text('Chats'), findsNothing);
    });

    testWidgets('open as a bottom sheet on a phone-width screen', (
      tester,
    ) async {
      await pump(tester, width: 400);

      await tester.tap(_row('netbox'));
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsOneWidget);
      expect(inDetail(find.text('Query NetBox')), findsOneWidget);
    });

    testWidgets('sit beside the list on a wide screen', (tester) async {
      await pump(tester, width: 1000);
      expect(find.byKey(const Key('plugin-detail')), findsNothing);

      await tester.tap(_row('netbox'));
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsNothing);
      expect(inDetail(find.text('Query NetBox')), findsOneWidget);
      final row = tester.widget<GroupedRow>(_row('netbox'));
      expect(row.selected, isTrue);
    });

    testWidgets('close when the plugin disappears from a reload', (
      tester,
    ) async {
      await pump(tester, width: 400);
      await tester.tap(_row('netbox'));
      await tester.pumpAndSettle();
      server.on('GET', _hub, hubBody([hubRow('kanban')]));
      server.on('POST', '$_agent/netbox/disable', {'ok': true});

      await tester.tap(_switch('plugin-enabled'));
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsNothing);
    });

    group('enabling', () {
      testWidgets('switches a plugin off and reflects the new state', (
        tester,
      ) async {
        await pump(tester, width: 1000);
        await tester.tap(_row('netbox'));
        await tester.pumpAndSettle();
        server
          ..on('POST', '$_agent/netbox/disable', {'ok': true})
          ..on('GET', _hub, hubBody([hubRow('netbox', status: 'disabled')]));

        await tester.tap(_switch('plugin-enabled'));
        await tester.pumpAndSettle();

        expect(
          server.requestsTo('POST', '$_agent/netbox/disable'),
          hasLength(1),
        );
        expect(tester.widget<Switch>(_switch('plugin-enabled')).value, isFalse);
        expect(inDetail(find.text('Applies to new chats')), findsOneWidget);
      });

      testWidgets('shows the server\'s reason and keeps the switch', (
        tester,
      ) async {
        await pump(tester, width: 1000);
        await tester.tap(_row('netbox'));
        await tester.pumpAndSettle();
        server.on('POST', '$_agent/netbox/disable', {
          'detail': 'Plugin is locked.',
        }, status: 400);

        await tester.tap(_switch('plugin-enabled'));
        await tester.pumpAndSettle();

        expect(find.text('Plugin is locked.'), findsOneWidget);
        expect(tester.widget<Switch>(_switch('plugin-enabled')).value, isTrue);
      });

      testWidgets('falls back to a plain message without a reason', (
        tester,
      ) async {
        await pump(tester, width: 1000);
        await tester.tap(_row('netbox'));
        await tester.pumpAndSettle();
        server.on('POST', '$_agent/netbox/disable', {}, status: 500);

        await tester.tap(_switch('plugin-enabled'));
        await tester.pumpAndSettle();

        expect(find.text('Could not update this plugin'), findsOneWidget);
      });
    });

    group('updating', () {
      Future<void> open(WidgetTester tester, {required bool canUpdate}) async {
        server.on(
          'GET',
          _hub,
          hubBody([hubRow('netbox', canUpdate: canUpdate)]),
        );
        await pump(tester, width: 1000);
        await tester.tap(_row('netbox'));
        await tester.pumpAndSettle();
      }

      testWidgets('is only offered when the server can update', (tester) async {
        await open(tester, canUpdate: false);
        expect(find.byKey(const Key('plugin-update')), findsNothing);
      });

      testWidgets('says the plugin was updated', (tester) async {
        await open(tester, canUpdate: true);
        server.on('POST', '$_agent/netbox/update', {'ok': true, 'sha': 'abc'});

        await tester.tap(find.byKey(const Key('plugin-update')));
        await tester.pumpAndSettle();

        expect(find.text('Updated netbox'), findsOneWidget);
        expect(server.requestsTo('GET', _hub), hasLength(2));
      });

      testWidgets('says when there was nothing to update', (tester) async {
        await open(tester, canUpdate: true);
        server.on('POST', '$_agent/netbox/update', {
          'ok': true,
          'unchanged': true,
        });

        await tester.tap(find.byKey(const Key('plugin-update')));
        await tester.pumpAndSettle();

        expect(find.text('Already up to date'), findsOneWidget);
      });

      testWidgets('shows the server\'s reason when it refuses', (tester) async {
        await open(tester, canUpdate: true);
        server.on('POST', '$_agent/netbox/update', {
          'detail': 'Not a git checkout.',
        }, status: 400);

        await tester.tap(find.byKey(const Key('plugin-update')));
        await tester.pumpAndSettle();

        expect(find.text('Not a git checkout.'), findsOneWidget);
      });
    });

    group('removing', () {
      testWidgets('is not offered for a plugin that cannot be removed', (
        tester,
      ) async {
        await pump(tester, width: 1000);
        await tester.tap(_row('kanban'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('plugin-remove')), findsNothing);
      });

      testWidgets('asks first, and does nothing when cancelled', (
        tester,
      ) async {
        await pump(tester, width: 1000);
        await tester.tap(_row('netbox'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('plugin-remove')));
        await tester.pumpAndSettle();
        expect(find.text('Remove netbox?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        expect(server.requestsTo('DELETE', '$_agent/netbox'), isEmpty);
        expect(_row('netbox'), findsWidgets);
      });

      testWidgets('deletes after confirmation and closes the details', (
        tester,
      ) async {
        await pump(tester, width: 400);
        await tester.tap(_row('netbox'));
        await tester.pumpAndSettle();
        server
          ..on('DELETE', '$_agent/netbox', {'ok': true})
          ..on('GET', _hub, hubBody([hubRow('kanban')]));

        await tester.tap(find.byKey(const Key('plugin-remove')));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(TextButton, 'Remove'));
        await tester.pumpAndSettle();

        expect(server.requestsTo('DELETE', '$_agent/netbox'), hasLength(1));
        expect(find.byType(BottomSheet), findsNothing);
        expect(_row('netbox'), findsNothing);
      });

      testWidgets('keeps the plugin and says why when refused', (tester) async {
        await pump(tester, width: 1000);
        await tester.tap(_row('netbox'));
        await tester.pumpAndSettle();
        server.on('DELETE', '$_agent/netbox', {
          'detail': 'In use.',
        }, status: 400);

        await tester.tap(find.byKey(const Key('plugin-remove')));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(TextButton, 'Remove'));
        await tester.pumpAndSettle();

        expect(find.text('In use.'), findsOneWidget);
        expect(_row('netbox'), findsWidgets);
      });
    });

    group('hiding', () {
      testWidgets('sends the flag and reflects the new state', (tester) async {
        await pump(tester, width: 1000);
        await tester.tap(_row('netbox'));
        await tester.pumpAndSettle();
        server
          ..on('POST', '/api/dashboard/plugins/netbox/visibility', {'ok': true})
          ..on('GET', _hub, hubBody([hubRow('netbox', hidden: true)]));

        await tester.tap(_switch('plugin-hidden'));
        await tester.pumpAndSettle();

        final request = server
            .requestsTo('POST', '/api/dashboard/plugins/netbox/visibility')
            .single;
        expect(jsonBody(request), {'hidden': true});
        expect(tester.widget<Switch>(_switch('plugin-hidden')).value, isTrue);
        expect(
          inDetail(find.text('Only affects the web dashboard')),
          findsOneWidget,
        );
      });

      testWidgets('leaves the switch alone when the call fails', (
        tester,
      ) async {
        await pump(tester, width: 1000);
        await tester.tap(_row('netbox'));
        await tester.pumpAndSettle();
        server.on(
          'POST',
          '/api/dashboard/plugins/netbox/visibility',
          {},
          status: 500,
        );

        await tester.tap(_switch('plugin-hidden'));
        await tester.pumpAndSettle();

        expect(find.text('Could not update this plugin'), findsOneWidget);
        expect(tester.widget<Switch>(_switch('plugin-hidden')).value, isFalse);
      });
    });

    group('login', () {
      final copied = <String>[];

      setUp(() {
        copied.clear();
        TestWidgetsFlutterBinding.ensureInitialized();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.setData') {
                copied.add((call.arguments as Map)['text'] as String);
              }
              return null;
            });
      });

      tearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );

      testWidgets('shows the command and copies only that', (tester) async {
        server.on(
          'GET',
          _hub,
          hubBody([
            hubRow(
              'netbox',
              authRequired: true,
              authCommand: 'hermes auth netbox',
            ),
          ]),
        );
        await pump(tester, width: 1000);
        await tester.tap(_row('netbox'));
        await tester.pumpAndSettle();

        expect(inDetail(find.text('hermes auth netbox')), findsOneWidget);
        expect(inDetail(find.text('Run this on the server.')), findsOneWidget);
        await tester.tap(find.byKey(const Key('plugin-copy-login')));
        await tester.pumpAndSettle();

        expect(copied, ['hermes auth netbox']);
        expect(find.text('Copied'), findsOneWidget);
      });

      testWidgets('has no copy button without a command', (tester) async {
        server.on('GET', _hub, hubBody([hubRow('netbox', authRequired: true)]));
        await pump(tester, width: 1000);
        await tester.tap(_row('netbox'));
        await tester.pumpAndSettle();

        expect(inDetail(find.text('Needs login')), findsOneWidget);
        expect(find.byKey(const Key('plugin-copy-login')), findsNothing);
      });

      testWidgets('is absent when no login is needed', (tester) async {
        await pump(tester, width: 1000);
        await tester.tap(_row('netbox'));
        await tester.pumpAndSettle();

        expect(inDetail(find.text('Needs login')), findsNothing);
      });
    });
  });

  group('telemetry', () {
    testWidgets('logs a change through the connection\'s event logger', (
      tester,
    ) async {
      final events = <(String, Map<String, Object>)>[];
      tester.view
        ..physicalSize = const Size(1000, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      server.on('POST', '$_agent/netbox/disable', {'ok': true});

      await tester.pumpWidget(
        Provider<HermesRepositories?>.value(
          value: HermesRepositories(
            server.client(),
            telemetry: ConnectionTelemetry(
              events: (name, [attributes = const {}]) =>
                  events.add((name, attributes)),
              serverAttributes: const {'hermes.version': '0.14.2'},
            ),
          ),
          child: const MaterialApp(home: PluginsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(_row('netbox'));
      await tester.pumpAndSettle();
      await tester.tap(_switch('plugin-enabled'));
      await tester.pumpAndSettle();

      expect(events.map((e) => e.$1), ['plugins.disable.ok']);
    });
  });

  testWidgets('screen readers get the copy command button by name', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    server.on(
      'GET',
      _hub,
      hubBody([
        hubRow('netbox', authRequired: true, authCommand: 'hermes auth netbox'),
      ]),
    );
    await pump(tester, width: 1000);
    await tester.tap(_row('netbox'));
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(
        find.descendant(
          of: find.byKey(const Key('plugin-copy-login')),
          matching: find.byIcon(Icons.copy),
        ),
      ),
      namedButton('Copy command'),
    );
    handle.dispose();
  });
}
