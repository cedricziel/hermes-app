import 'dart:async';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/command_palette/palette_sources.dart';
import 'package:hermes_app/src/notifications/notification_settings.dart';
import 'package:hermes_app/src/profiles/hermes_profiles_repository.dart';
import 'package:hermes_app/src/schedules/hermes_cron_repository.dart';
import 'package:hermes_app/src/schedules/schedule_detail.dart';
import 'package:hermes_app/src/schedules/schedule_models.dart';
import 'package:hermes_app/src/schedules/schedules_controller.dart';
import 'package:hermes_app/src/schedules/schedules_list.dart';
import 'package:hermes_app/src/schedules/schedules_screen.dart';
import 'package:hermes_app/src/schedules/widgets/schedule_stop.dart';
import 'package:hermes_app/src/widgets/grouped_list.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/cron_fixtures.dart';
import 'support/fake_hermes_server.dart';

void main() {
  late FakeHermesServer server;
  late SchedulesController controller;
  late List<(CronRun, CronJob)> opened;

  final now = DateTime.utc(2026, 9, 20, 12);

  setUp(() {
    server = FakeHermesServer()
      ..on('GET', '/api/profiles/active', {
        'active': 'work',
        'current': 'work',
      });
    opened = [];
    controller = SchedulesController(
      repository: HermesCronRepository(server.client().raw),
      profiles: HermesProfilesRepository(server.client().raw),
      now: () => now,
    );
  });

  tearDown(() => controller.dispose());

  Future<void> pumpScreen(
    WidgetTester tester, {
    required Size size,
    NotificationSettings? settings,
    bool settle = true,
    PaletteSources? paletteSources,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    Widget app = MaterialApp(
      theme: buildHermesLightTheme(),
      home: PaletteSourceScope(
        sources: paletteSources ?? PaletteSources(),
        child: SchedulesScreen(
          controller: controller,
          onOpenRun: (run, job) => opened.add((run, job)),
        ),
      ),
    );
    if (settings != null) {
      app = ChangeNotifierProvider<NotificationSettings>.value(
        value: settings,
        child: app,
      );
    }
    await tester.pumpWidget(app);
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      // A live run leaves a spinner in the history, so settle in frames.
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
  }

  void jobs(List<Map<String, Object?>> rows) =>
      server.on('GET', '/api/cron/jobs', rows);

  Map<String, Object?> healthy() => cronJobRow(
    lastRunAt: '2026-09-20T10:00:00+00:00',
    lastStatus: 'ok',
    nextRunAt: '2026-09-20T15:00:00+00:00',
  );

  testWidgets('a failed first read is a settled palette source', (
    tester,
  ) async {
    final sources = PaletteSources();
    addTearDown(sources.dispose);
    server.on('GET', '/api/cron/jobs', {'detail': 'x'}, status: 500);
    await pumpScreen(
      tester,
      size: const Size(1200, 900),
      paletteSources: sources,
    );

    final source = sources.sources.single;
    expect(source.loaded, isTrue);
    expect(source.notLoadedHint(), isEmpty);
  });

  group('list', () {
    testWidgets('a job vanishing during back navigation keeps the list', (
      tester,
    ) async {
      jobs([healthy()]);
      server
        ..on('GET', '/api/cron/jobs/job1', healthy())
        ..on('GET', '/api/cron/jobs/job1/runs', {'runs': []});
      tester.view
        ..physicalSize = const Size(400, 800)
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
          builder: (_) => SchedulesScreen(
            controller: controller,
            onOpenRun: (run, job) => opened.add((run, job)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Morning brief'));
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(ScheduleDetail));

      Navigator.of(context).pop();
      jobs([]);
      unawaited(controller.refresh());
      await tester.pumpAndSettle();

      expect(find.byType(SchedulesScreen), findsOneWidget);
      expect(find.text('No scheduled tasks'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows how a healthy job is doing', (tester) async {
      jobs([healthy()]);

      await pumpScreen(tester, size: const Size(400, 800));

      expect(find.text('Morning brief'), findsOneWidget);
      expect(find.text('Weekdays at 08:00 · Local'), findsOneWidget);
      expect(
        find.text('Last run succeeded 2 h ago · Next run in 3 h'),
        findsOneWidget,
      );
    });

    testWidgets('shows a failure with its reason', (tester) async {
      jobs([
        cronJobRow(
          name: 'Price watch',
          lastRunAt: '2026-09-20T11:20:00+00:00',
          lastStatus: 'error',
          lastError: 'Provider timeout\nTraceback ...',
        ),
      ]);

      await pumpScreen(tester, size: const Size(400, 800));

      expect(find.text('Failed 40 min ago · Provider timeout'), findsOneWidget);
    });

    testWidgets('shows a paused job as paused with its switch off', (
      tester,
    ) async {
      jobs([
        cronJobRow(state: 'paused', nextRunAt: '2026-09-21T08:00:00+00:00'),
      ]);

      await pumpScreen(tester, size: const Size(400, 800));

      expect(find.text('Paused'), findsWidgets);
      expect(find.textContaining('Next run'), findsNothing);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    });

    testWidgets('a failed run without a readable time still says it failed', (
      tester,
    ) async {
      jobs([cronJobRow(lastStatus: 'error', lastError: 'Boom')]);

      await pumpScreen(tester, size: const Size(400, 800));

      expect(find.text('Failed · Boom'), findsOneWidget);
      expect(find.textContaining('null'), findsNothing);
    });

    testWidgets('says a job has not run yet', (tester) async {
      jobs([cronJobRow()]);

      await pumpScreen(tester, size: const Size(400, 800));

      expect(find.text('Not run yet'), findsOneWidget);
    });

    testWidgets('shows an empty state', (tester) async {
      jobs([]);

      await pumpScreen(tester, size: const Size(400, 800));

      expect(find.text('No scheduled tasks'), findsOneWidget);
    });

    testWidgets('shows an error with a retry that loads the jobs', (
      tester,
    ) async {
      server.on('GET', '/api/cron/jobs', {}, status: 500);
      await pumpScreen(tester, size: const Size(400, 800));
      expect(find.text('The server answered 500'), findsOneWidget);

      jobs([healthy()]);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();

      expect(find.text('Morning brief'), findsOneWidget);
    });

    testWidgets('the Failing filter keeps only failing jobs', (tester) async {
      jobs([
        healthy(),
        cronJobRow(id: 'bad', name: 'Broken', lastStatus: 'error'),
      ]);
      await pumpScreen(tester, size: const Size(400, 800));

      await tester.tap(find.byKey(const Key('schedule-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Failing (1)'));
      await tester.pumpAndSettle();

      expect(find.text('Broken'), findsOneWidget);
      expect(find.text('Morning brief'), findsNothing);
    });

    testWidgets('the switch pauses a job and sends the request', (
      tester,
    ) async {
      jobs([healthy()]);
      server.on('POST', '/api/cron/jobs/job1/pause', {'id': 'job1'});
      await pumpScreen(tester, size: const Size(400, 800));

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      expect(
        server.requests.any(
          (r) => r.method == 'POST' && r.path == '/api/cron/jobs/job1/pause',
        ),
        isTrue,
      );
    });

    testWidgets('a refused pause puts the switch back with a message', (
      tester,
    ) async {
      jobs([healthy()]);
      server.on('POST', '/api/cron/jobs/job1/pause', {}, status: 500);
      await pumpScreen(tester, size: const Size(400, 800));

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      expect(find.textContaining('Could not pause'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    });
  });

  group('detail', () {
    void detailRoutes({bool active = false}) {
      server
        ..on(
          'GET',
          '/api/cron/jobs/job1',
          cronJobRow(
            lastRunAt: '2026-09-20T10:00:00+00:00',
            lastStatus: 'ok',
            skills: ['web-search'],
            model: 'hermes-4',
            nextRunAt: '2026-09-20T15:00:00+00:00',
          ),
        )
        ..on('GET', '/api/cron/jobs/job1/runs', {
          'runs': [
            cronRunRow(
              id: 'cron_job1_2',
              startedAt: 1789900000,
              endedAt: active ? null : 1789900010,
              active: active,
            ),
            cronRunRow(
              id: 'cron_job1_1',
              startedAt: 1789800000,
              endedAt: 1789800042,
            ),
          ],
        });
    }

    testWidgets('shows the schedule, prompt, settings and runs', (
      tester,
    ) async {
      jobs([healthy()]);
      detailRoutes(active: true);
      // Tall enough to show every section at once.
      await pumpScreen(tester, size: const Size(400, 1600));

      await tester.tap(find.text('Morning brief'));
      // A run in progress shows a spinner that never settles.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('0 8 * * 1-5'), findsOneWidget);
      expect(find.text('Say good morning'), findsOneWidget);
      expect(find.text('web-search'), findsOneWidget);
      expect(find.text('hermes-4'), findsOneWidget);
      expect(find.text('Running'), findsOneWidget);
      expect(find.text('42 s'), findsOneWidget);
      expect(find.text('Provider'), findsNothing);
    });

    testWidgets('opening a run hands its session and profile on', (
      tester,
    ) async {
      jobs([healthy()]);
      detailRoutes();
      await pumpScreen(tester, size: const Size(400, 800));
      await tester.tap(find.text('Morning brief'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('42 s'),
        300,
        scrollable: find
            .descendant(
              of: find.byType(ScheduleDetail),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.drag(find.byType(ScheduleDetail), const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(find.text('42 s'));
      await tester.pumpAndSettle();

      expect(opened.single.$1.sessionId, 'cron_job1_1');
      expect(opened.single.$2.id, 'job1');
    });

    testWidgets('says when a job has never run', (tester) async {
      jobs([healthy()]);
      detailRoutes();
      server.on('GET', '/api/cron/jobs/job1/runs', {'runs': []});
      await pumpScreen(tester, size: const Size(400, 1600));

      await tester.tap(find.text('Morning brief'));
      await tester.pumpAndSettle();

      expect(find.text('No runs yet'), findsOneWidget);
    });

    testWidgets('says a blocked job was stopped before it ran', (tester) async {
      final blocked = cronJobRow(
        lastRunAt: '2026-09-20T09:00:00+00:00',
        lastStatus: 'blocked_config',
        lastError:
            "[blocked_config:silent] attached skill 'google-workspace' is not "
            'ready: missing credential file',
        nextRunAt: '2026-09-21T08:00:00+00:00',
      );
      jobs([blocked]);
      server
        ..on('GET', '/api/cron/jobs/job1', blocked)
        ..on('GET', '/api/cron/jobs/job1/runs', {'runs': []});
      await pumpScreen(tester, size: const Size(400, 800));

      await tester.tap(find.text('Morning brief'));
      await tester.pumpAndSettle();

      // The failure wraps in the status group, so the history is further
      // down.
      await tester.scrollUntilVisible(
        find.textContaining('blocked this task'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('No runs yet'), findsNothing);
      expect(find.textContaining('blocked this task'), findsOneWidget);
      expect(find.textContaining('[blocked_config'), findsNothing);
    });

    testWidgets('run now asks for a run and says it was requested', (
      tester,
    ) async {
      jobs([healthy()]);
      detailRoutes();
      server.on('POST', '/api/cron/jobs/job1/trigger', {'ok': true});
      await pumpScreen(tester, size: const Size(400, 800));
      await tester.tap(find.text('Morning brief'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Run now'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Run requested'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 3));
    });

    testWidgets('delete asks first, and cancelling sends nothing', (
      tester,
    ) async {
      jobs([healthy()]);
      detailRoutes();
      await pumpScreen(tester, size: const Size(400, 800));
      await tester.tap(find.text('Morning brief'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Delete task'),
        300,
        scrollable: find
            .descendant(
              of: find.byType(ScheduleDetail),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(find.text('Delete task'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete task'));
      await tester.pumpAndSettle();
      expect(find.text('Delete this task?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(server.requests.any((r) => r.method == 'DELETE'), isFalse);
    });

    testWidgets('a confirmed delete removes the job and returns to the list', (
      tester,
    ) async {
      jobs([healthy()]);
      detailRoutes();
      server.on('DELETE', '/api/cron/jobs/job1', {'ok': true});
      await pumpScreen(tester, size: const Size(400, 800));
      await tester.tap(find.text('Morning brief'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Delete task'),
        300,
        scrollable: find
            .descendant(
              of: find.byType(ScheduleDetail),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(find.text('Delete task'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete task'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Morning brief'), findsNothing);
      expect(find.text('No scheduled tasks'), findsOneWidget);
    });

    testWidgets('a job that vanished returns to the list with a message', (
      tester,
    ) async {
      jobs([healthy()]);
      server
        ..on('GET', '/api/cron/jobs/job1', {}, status: 404)
        ..on('GET', '/api/cron/jobs/job1/runs', {'runs': []});
      await pumpScreen(tester, size: const Size(400, 800));

      await tester.tap(find.text('Morning brief'));
      await tester.pumpAndSettle();

      expect(find.text('No scheduled tasks'), findsOneWidget);
      expect(find.text('This task no longer exists'), findsOneWidget);
    });
  });

  group('wide layout', () {
    testWidgets('shows the list and the first job side by side', (
      tester,
    ) async {
      jobs([healthy()]);
      server
        ..on('GET', '/api/cron/jobs/job1', cronJobRow())
        ..on('GET', '/api/cron/jobs/job1/runs', {'runs': []});

      await pumpScreen(tester, size: const Size(1400, 900));

      expect(find.text('Say good morning'), findsOneWidget);
      expect(find.text('Morning brief'), findsWidgets);
      expect(find.text('No runs yet'), findsOneWidget);
    });

    testWidgets('the subtitle picks the profiles, the bar the filter', (
      tester,
    ) async {
      server.on('GET', '/api/profiles/active', {
        'active': 'research-assistant',
        'current': 'research-assistant',
      });
      final broken = cronJobRow(
        id: 'bad',
        name: 'Broken',
        lastStatus: 'error',
        profile: 'research-assistant',
      );
      jobs([broken]);
      server
        ..on('GET', '/api/cron/jobs/bad', broken)
        ..on('GET', '/api/cron/jobs/bad/runs', {'runs': []});
      await pumpScreen(tester, size: const Size(1400, 900));
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('research-assistant'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('schedule-filter')));
      await tester.pumpAndSettle();
      for (final label in ['All tasks', 'Failing (1)', 'Paused']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      await tester.tap(find.text('All tasks'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('settings-subtitle-menu')));
      await tester.pumpAndSettle();
      expect(find.text('research-assistant (active)'), findsOneWidget);
      await tester.tap(find.text('All profiles'));
      await tester.pumpAndSettle();

      expect(find.text('All profiles'), findsOneWidget);
      expect(controller.allProfiles, isTrue);
    });
  });

  group('stop a live run', () {
    /// A run in progress keeps a spinner on screen, so `pumpAndSettle` would
    /// never return; run the clock in frames instead.
    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    final t = now.millisecondsSinceEpoch ~/ 1000;

    Future<void> openJob(
      WidgetTester tester, {
      Size size = const Size(400, 800),
    }) async {
      await pumpScreen(tester, size: size);
      await tester.tap(find.text('Morning brief'));
      await settle(tester);
    }

    testWidgets('a live run stops after a confirmation and reads again', (
      tester,
    ) async {
      jobs([healthy()]);
      server
        ..on('GET', '/api/cron/jobs/job1', cronJobRow())
        ..on('GET', '/api/cron/jobs/job1/runs', {
          'runs': [cronRunRow(id: 'run-live', startedAt: t - 60, active: true)],
        })
        ..onCronCancel('job1');
      await openJob(tester);

      expect(find.text('Stops the run in progress'), findsOneWidget);
      await tester.tap(find.text('Stop run'));
      await settle(tester);
      expect(find.text('Stop this run?'), findsOneWidget);
      expect(
        find.text(
          '“Morning brief” stops at its next cancel check. '
          'The task keeps its schedule.',
        ),
        findsOneWidget,
      );

      await tester.tap(
        find.descendant(
          of: find.byType(StopRunDialog),
          matching: find.text('Stop run'),
        ),
      );
      await settle(tester);

      expect(find.text('Stopping the run'), findsOneWidget);
      expect(
        server
            .requestsTo('POST', '/api/cron/jobs/job1/cancel')
            .single
            .queryParameters['profile'],
        'work',
      );
      expect(
        server.requestsTo('GET', '/api/cron/jobs/job1/runs'),
        hasLength(2),
      );
    });

    testWidgets('dismissing the question sends nothing', (tester) async {
      jobs([healthy()]);
      server
        ..on('GET', '/api/cron/jobs/job1', cronJobRow())
        ..on('GET', '/api/cron/jobs/job1/runs', {
          'runs': [cronRunRow(id: 'run-live', startedAt: t - 60, active: true)],
        });
      await openJob(tester);

      await tester.tap(find.text('Stop run'));
      await settle(tester);
      await tester.tap(find.text('Keep running'));
      await settle(tester);

      expect(find.text('Stop this run?'), findsNothing);
      expect(server.requestsTo('POST', '/api/cron/jobs/job1/cancel'), isEmpty);
      expect(find.text('Stops the run in progress'), findsOneWidget);
    });

    testWidgets('without a live run there is nothing to stop', (tester) async {
      jobs([healthy()]);
      server
        ..on('GET', '/api/cron/jobs/job1', cronJobRow())
        ..on('GET', '/api/cron/jobs/job1/runs', {
          'runs': [cronRunRow(id: 'run-dead', startedAt: t - 600)],
        });
      await openJob(tester);

      expect(find.text('Stop run'), findsNothing);
      expect(find.byKey(const Key('job-stop-run')), findsNothing);
      expect(server.requestsTo('POST', '/api/cron/jobs/job1/cancel'), isEmpty);
    });

    testWidgets('a run the scheduler owns reads as running and can stop', (
      tester,
    ) async {
      jobs([healthy()]);
      server
        ..on('GET', '/api/cron/jobs/job1', cronJobRow())
        ..on('GET', '/api/cron/jobs/job1/runs', {
          'runs': [
            cronRunRow(
              id: 'run-owned',
              startedAt: t - 600,
              schedulerOwned: true,
            ),
          ],
        })
        ..onCronCancel('job1');
      await openJob(tester, size: const Size(400, 1600));

      expect(find.text('Running'), findsOneWidget);
      expect(find.text('Stops the run in progress'), findsOneWidget);
    });

    testWidgets('a refusal says so and keeps the action', (tester) async {
      jobs([healthy()]);
      server
        ..on('GET', '/api/cron/jobs/job1', cronJobRow())
        ..on('GET', '/api/cron/jobs/job1/runs', {
          'runs': [cronRunRow(id: 'run-live', startedAt: t - 60, active: true)],
        })
        ..on('POST', '/api/cron/jobs/job1/cancel', {}, status: 500);
      await openJob(tester);

      await tester.tap(find.text('Stop run'));
      await settle(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(StopRunDialog),
          matching: find.text('Stop run'),
        ),
      );
      await settle(tester);

      expect(find.text('Could not stop “Morning brief”'), findsOneWidget);
      expect(find.text('Stops the run in progress'), findsOneWidget);
    });

    testWidgets('a lost answer is said once and never resent', (tester) async {
      jobs([healthy()]);
      server
        ..on('GET', '/api/cron/jobs/job1', cronJobRow())
        ..on('GET', '/api/cron/jobs/job1/runs', {
          'runs': [cronRunRow(id: 'run-live', startedAt: t - 60, active: true)],
        })
        ..onRequest(
          'POST',
          '/api/cron/jobs/job1/cancel',
          (request) => throw DioException.connectionError(
            requestOptions: request,
            reason: 'down',
          ),
        );
      await openJob(tester);

      await tester.tap(find.text('Stop run'));
      await settle(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(StopRunDialog),
          matching: find.text('Stop run'),
        ),
      );
      await settle(tester);

      expect(
        find.text(
          "Couldn't confirm the stop. Check the run before trying again.",
        ),
        findsOneWidget,
      );
      expect(
        server.requestsTo('POST', '/api/cron/jobs/job1/cancel'),
        hasLength(1),
      );
    });

    testWidgets('a lost stop line clears when no run is live', (tester) async {
      jobs([healthy()]);
      server
        ..on('GET', '/api/cron/jobs/job1', cronJobRow())
        ..on('GET', '/api/cron/jobs/job1/runs', {
          'runs': [cronRunRow(id: 'run-live', startedAt: t - 60, active: true)],
        })
        ..onRequest(
          'POST',
          '/api/cron/jobs/job1/cancel',
          (request) => throw DioException.connectionError(
            requestOptions: request,
            reason: 'down',
          ),
        );
      await openJob(tester);

      await tester.tap(find.text('Stop run'));
      await settle(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(StopRunDialog),
          matching: find.text('Stop run'),
        ),
      );
      await settle(tester);
      expect(
        find.text(
          "Couldn't confirm the stop. Check the run before trying again.",
        ),
        findsOneWidget,
      );

      // The run ends before anything else runs, and a refresh sees that. The
      // old line belongs to that run and must not wait for the next one.
      server
        ..on('GET', '/api/cron/jobs/job1/runs', {
          'runs': [cronRunRow(id: 'run-live', startedAt: t - 60, endedAt: t)],
        })
        ..on('POST', '/api/cron/jobs/job1/trigger', {'ok': true});
      await tester.tap(find.text('Run now'));
      await settle(tester);
      await tester.pump(const Duration(seconds: 3));
      await settle(tester);
      expect(find.byKey(const Key('job-stop-run')), findsNothing);

      // A later run starts; its Stop row returns without the old line.
      server.on('GET', '/api/cron/jobs/job1/runs', {
        'runs': [cronRunRow(id: 'run-new', startedAt: t, active: true)],
      });
      await tester.tap(find.text('Run now'));
      await settle(tester);
      await tester.pump(const Duration(seconds: 3));
      await settle(tester);

      expect(find.byKey(const Key('job-stop-run')), findsOneWidget);
      expect(
        find.text(
          "Couldn't confirm the stop. Check the run before trying again.",
        ),
        findsNothing,
      );
    });

    testWidgets('nothing in flight says the run already finished', (
      tester,
    ) async {
      jobs([healthy()]);
      server
        ..on('GET', '/api/cron/jobs/job1', cronJobRow())
        ..on('GET', '/api/cron/jobs/job1/runs', {
          'runs': [cronRunRow(id: 'run-live', startedAt: t - 60, active: true)],
        })
        ..onCronCancel('job1', cancelled: false);
      await openJob(tester);

      await tester.tap(find.text('Stop run'));
      await settle(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(StopRunDialog),
          matching: find.text('Stop run'),
        ),
      );
      await settle(tester);

      expect(find.text('That run already finished'), findsOneWidget);
      expect(find.text('Stopping the run'), findsNothing);
    });

    testWidgets('a task the server no longer has is dropped', (tester) async {
      jobs([healthy()]);
      server
        ..on('GET', '/api/cron/jobs/job1', cronJobRow())
        ..on('GET', '/api/cron/jobs/job1/runs', {
          'runs': [cronRunRow(id: 'run-live', startedAt: t - 60, active: true)],
        })
        ..on('POST', '/api/cron/jobs/job1/cancel', {
          'detail': 'Job not found',
        }, status: 404);
      await openJob(tester);

      await tester.tap(find.text('Stop run'));
      await settle(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(StopRunDialog),
          matching: find.text('Stop run'),
        ),
      );
      await settle(tester);

      expect(find.text('This task no longer exists'), findsOneWidget);
      expect(find.byType(JobTile), findsNothing);
    });

    testWidgets('a server without the cancel route keeps the task', (
      tester,
    ) async {
      jobs([healthy()]);
      server
        ..on('GET', '/api/cron/jobs/job1', cronJobRow())
        ..on('GET', '/api/cron/jobs/job1/runs', {
          'runs': [cronRunRow(id: 'run-live', startedAt: t - 60, active: true)],
        })
        ..on('POST', '/api/cron/jobs/job1/cancel', {
          'detail': 'Not Found',
        }, status: 404);
      await openJob(tester);

      await tester.tap(find.text('Stop run'));
      await settle(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(StopRunDialog),
          matching: find.text('Stop run'),
        ),
      );
      await settle(tester);

      expect(find.text("This server can't stop runs"), findsOneWidget);
      expect(find.byKey(const Key('job-stop-run')), findsNothing);
      expect(controller.jobs, hasLength(1));
      expect(find.byType(ScheduleDetail), findsOneWidget);
      expect(
        server.requestsTo('POST', '/api/cron/jobs/job1/cancel'),
        hasLength(1),
      );
    });

    testWidgets('a stop answer never lands on another task', (tester) async {
      final held = Completer<FakeResponse>();
      jobs([healthy(), cronJobRow(id: 'job2', name: 'Price watch')]);
      server
        ..on('GET', '/api/cron/jobs/job1', cronJobRow())
        ..on('GET', '/api/cron/jobs/job1/runs', {
          'runs': [cronRunRow(id: 'run-live', startedAt: t - 60, active: true)],
        })
        ..on(
          'GET',
          '/api/cron/jobs/job2',
          cronJobRow(id: 'job2', name: 'Price watch'),
        )
        ..on('GET', '/api/cron/jobs/job2/runs', {'runs': []})
        ..onRequest('POST', '/api/cron/jobs/job1/cancel', (_) => held.future);
      await pumpScreen(tester, size: const Size(1400, 900), settle: false);
      expect(find.text('Stops the run in progress'), findsOneWidget);

      await tester.tap(find.text('Stop run'));
      await settle(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(StopRunDialog),
          matching: find.text('Stop run'),
        ),
      );
      await tester.pump();

      await tester.tap(find.widgetWithText(JobTile, 'Price watch'));
      await settle(tester);
      final runsReads = server
          .requestsTo('GET', '/api/cron/jobs/job2/runs')
          .length;
      expect(runsReads, 1);

      held.complete((status: 500, body: {'detail': 'no'}));
      await settle(tester);

      expect(find.textContaining('Could not stop'), findsNothing);
      expect(
        find.text(
          "Couldn't confirm the stop. Check the run before trying again.",
        ),
        findsNothing,
      );
      expect(
        server.requestsTo('GET', '/api/cron/jobs/job2/runs'),
        hasLength(runsReads),
      );
      expect(find.widgetWithText(JobTile, 'Morning brief'), findsOneWidget);
    });
  });

  group('mute', () {
    testWidgets('a job can be muted from its page and unmuted', (tester) async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final settings = NotificationSettings();
      await tester.runAsync(settings.load);
      jobs([healthy()]);
      server
        ..on('GET', '/api/cron/jobs/job1', cronJobRow())
        ..on('GET', '/api/cron/jobs/job1/runs', {'runs': []});
      await pumpScreen(tester, size: const Size(400, 800), settings: settings);
      await tester.tap(find.text('Morning brief'));
      await tester.pumpAndSettle();
      final muteSwitch = find.descendant(
        of: find.byKey(const Key('job-mute')),
        matching: find.byType(Switch),
      );

      await tester.tap(muteSwitch);
      await tester.pumpAndSettle();
      expect(settings.isMuted('work/job1'), isTrue);
      expect(
        tester
            .widget<GroupedSwitchRow>(find.byKey(const Key('job-mute')))
            .value,
        isTrue,
      );

      await tester.tap(muteSwitch);
      await tester.pumpAndSettle();
      expect(settings.isMuted('work/job1'), isFalse);
    });

    testWidgets('has no mute switch without notification settings', (
      tester,
    ) async {
      jobs([healthy()]);
      server
        ..on('GET', '/api/cron/jobs/job1', cronJobRow())
        ..on('GET', '/api/cron/jobs/job1/runs', {'runs': []});
      await pumpScreen(tester, size: const Size(400, 800));
      await tester.tap(find.text('Morning brief'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('job-mute')), findsNothing);
    });
  });
}
