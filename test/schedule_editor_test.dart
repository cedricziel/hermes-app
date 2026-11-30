import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hermes_app/src/profiles/hermes_profiles_repository.dart';
import 'package:hermes_app/src/schedules/hermes_cron_repository.dart';
import 'package:hermes_app/src/schedules/schedule_detail.dart';
import 'package:hermes_app/src/schedules/schedule_picker.dart';
import 'package:hermes_app/src/schedules/schedules_controller.dart';
import 'package:hermes_app/src/schedules/schedules_screen.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/widgets/grouped_form.dart';

import 'support/accessibility.dart';
import 'support/cron_fixtures.dart';
import 'support/fake_hermes_server.dart';

void main() {
  late FakeHermesServer server;
  late SchedulesController controller;

  final blueprints = {
    'blueprints': [
      {
        'key': 'morning-brief',
        'title': 'Morning briefing',
        'description': 'A short daily briefing',
        'category': 'daily',
        'tags': ['daily', 'briefing'],
        'scheduleHuman': 'daily at 08:00',
        'fields': [
          {
            'name': 'time',
            'type': 'time',
            'label': 'What time?',
            'default': '08:00',
          },
          {
            'name': 'deliver',
            'type': 'enum',
            'label': 'Where to deliver?',
            'default': 'origin',
            'options': ['origin', 'local', 'telegram'],
            'strict': false,
          },
        ],
      },
      {
        'key': 'mail',
        'title': 'Important mail',
        'description': 'Check for urgent mail',
        'category': 'email',
        'tags': [],
        'scheduleHuman': 'every hour',
        'fields': [],
      },
    ],
  };

  setUp(() {
    server = FakeHermesServer()
      ..on('GET', '/api/profiles/active', {'active': 'work', 'current': 'work'})
      ..on(
        'GET',
        '/api/profiles',
        profileListBody([profileRow(name: 'work'), profileRow(name: 'home')]),
      )
      ..on('GET', '/api/cron/jobs', [])
      ..on('GET', '/api/cron/blueprints', blueprints)
      ..on('GET', '/api/cron/delivery-targets', {
        'targets': [
          {'id': 'local', 'name': 'Local (save only)', 'home_target_set': true},
          {'id': 'discord', 'name': 'Discord', 'home_target_set': false},
        ],
      });
    controller = SchedulesController(
      repository: HermesCronRepository(server.client().raw),
      profiles: HermesProfilesRepository(server.client().raw),
      now: () => DateTime(2026, 9, 20, 12),
    );
  });

  tearDown(() => controller.dispose());

  Future<void> pumpScreen(
    WidgetTester tester, {
    double height = 900,
    TargetPlatform? platform,
  }) async {
    tester.view.physicalSize = Size(400, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHermesLightTheme(platform: platform),
        home: SchedulesScreen(controller: controller, onOpenRun: (_, _) {}),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openGallery(
    WidgetTester tester, {
    double height = 900,
    TargetPlatform? platform,
  }) async {
    await pumpScreen(tester, height: height, platform: platform);
    await tester.tap(find.byKey(const Key('schedules-new')));
    await tester.pumpAndSettle();
  }

  Future<void> openCustom(
    WidgetTester tester, {
    double height = 900,
    TargetPlatform? platform,
  }) async {
    await openGallery(tester, height: height, platform: platform);
    await tester.tap(find.byKey(const Key('custom-task')));
    await tester.pumpAndSettle();
  }

  Future<void> pickMode(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('when-mode')),
        matching: find.text(label),
      ),
    );
    await tester.pump();
  }

  WhenMode shownMode(WidgetTester tester) => tester
      .widget<GroupedSegmentedRow<WhenMode>>(find.byKey(const Key('when-mode')))
      .value;

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(TextButton, 'Save'));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String key, String text) async {
    final finder = find.byKey(Key(key));
    await tester.ensureVisible(finder);
    await tester.enterText(finder, text);
    await tester.pump();
  }

  bool catchUpOn(WidgetTester tester) => tester
      .widget<Switch>(
        find.descendant(
          of: find.byKey(const Key('job-catch-up')),
          matching: find.byType(Switch),
        ),
      )
      .value;

  group('gallery', () {
    testWidgets('offers a custom task and the server blueprints', (
      tester,
    ) async {
      await openGallery(tester);

      expect(find.text('Custom task'), findsOneWidget);
      expect(find.text('Morning briefing'), findsOneWidget);
      expect(find.text('daily at 08:00'), findsOneWidget);
      expect(find.text('Important mail'), findsOneWidget);
      expect(
        server
            .requestsTo('GET', '/api/cron/blueprints')
            .single
            .queryParameters['profile'],
        'work',
      );
    });

    testWidgets('search narrows the templates', (tester) async {
      await openGallery(tester);

      await tester.enterText(
        find.byKey(const Key('settings-search-field')),
        'urgent',
      );
      await tester.pump();

      expect(find.text('Important mail'), findsOneWidget);
      expect(find.text('Morning briefing'), findsNothing);
    });

    testWidgets('a category filter narrows the templates', (tester) async {
      await openGallery(tester);

      await tester.tap(find.byKey(const Key('settings-search-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Daily').last);
      await tester.pumpAndSettle();

      expect(find.text('Morning briefing'), findsOneWidget);
      expect(find.text('Important mail'), findsNothing);
    });

    testWidgets('still offers a custom task when the templates fail', (
      tester,
    ) async {
      server.on('GET', '/api/cron/blueprints', {}, status: 500);

      await openGallery(tester);

      expect(find.text('Custom task'), findsOneWidget);
      expect(find.text('The templates could not be loaded.'), findsOneWidget);
    });
  });

  group('blueprint form', () {
    Future<void> openBlueprint(
      WidgetTester tester, {
      double height = 900,
    }) async {
      await openGallery(tester, height: height);
      await tester.tap(find.text('Morning briefing'));
      await tester.pumpAndSettle();
    }

    testWidgets('starts at the defaults and creates the job', (tester) async {
      server
        ..on(
          'POST',
          '/api/cron/blueprints/instantiate',
          cronJobRow(id: 'b', name: 'Morning briefing'),
          query: {'profile': 'work'},
        )
        ..on('GET', '/api/cron/jobs', [
          cronJobRow(id: 'b', name: 'Morning briefing'),
        ])
        ..on(
          'GET',
          '/api/cron/jobs/b',
          cronJobRow(id: 'b', name: 'Morning briefing'),
        )
        ..on('GET', '/api/cron/jobs/b/runs', {'runs': []});
      await openBlueprint(tester);
      expect(find.text('08:00'), findsOneWidget);
      expect(
        tester
            .widget<RadioGroup<String>>(find.byKey(const Key('slot-deliver')))
            .groupValue,
        'origin',
      );

      await tester.ensureVisible(find.text('telegram'));
      await tester.tap(find.text('telegram'));
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, 'Create'));
      await tester.pumpAndSettle();

      expect(
        server.requests.any(
          (r) => r.path == '/api/cron/blueprints/instantiate',
        ),
        isTrue,
      );
      final body = jsonDecode(
        server.requests
                .firstWhere((r) => r.path == '/api/cron/blueprints/instantiate')
                .data
            as String,
      );
      expect(body, {
        'blueprint': 'morning-brief',
        'values': {'time': '08:00', 'deliver': 'telegram'},
      });
      // The created job is on screen.
      expect(find.byType(ScheduleDetail), findsOneWidget);
    });

    testWidgets('shows a refused slot under it and keeps the values', (
      tester,
    ) async {
      server.on('POST', '/api/cron/blueprints/instantiate', {
        'detail': "invalid time '25:00' — use HH:MM (24h)",
      }, status: 422);
      await openBlueprint(tester);

      await tester.tap(find.widgetWithText(TextButton, 'Create'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('slot-error-time')), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Create'), findsOneWidget);
      expect(find.text('08:00'), findsOneWidget);
    });

    testWidgets('shows a refusal in view on a short phone', (tester) async {
      server.on('POST', '/api/cron/blueprints/instantiate', {
        'detail': 'The scheduler is not running',
      }, status: 500);
      await openBlueprint(tester, height: 320);

      await tester.tap(find.widgetWithText(TextButton, 'Create'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('blueprint-error')).hitTestable(),
        findsOneWidget,
      );
    });
  });

  group('job form', () {
    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      testWidgets('$platform announces why Save was refused', (tester) async {
        final handle = tester.ensureSemantics();
        await openCustom(tester, height: 560, platform: platform);

        await save(tester);

        expect(
          tester.getSemantics(find.byKey(const Key('job-error'))),
          isSemantics(
            label: 'A task needs a prompt, a skill or a script',
            isLiveRegion: true,
          ),
        );
        handle.dispose();
      });
    }

    testWidgets('shows why Save was refused on a short phone', (tester) async {
      await openCustom(tester, height: 560);

      await save(tester);

      expect(find.byKey(const Key('job-error')).hitTestable(), findsOneWidget);
      expect(
        find.text('A task needs a prompt, a skill or a script'),
        findsOneWidget,
      );
    });

    testWidgets('Back cannot discard a schedule while its save is running', (
      tester,
    ) async {
      final saved = Completer<FakeResponse>();
      server.onRequest('POST', '/api/cron/jobs', (_) => saved.future);
      await openCustom(tester);
      await type(tester, 'job-prompt', 'Keep this draft');
      await tester.tap(find.widgetWithText(TextButton, 'Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Discard changes?'), findsNothing);
      saved.complete((status: 503, body: {'detail': 'Save refused'}));
      await tester.pumpAndSettle();
      expect(find.text('Keep this draft'), findsOneWidget);
      expect(find.text('Save refused'), findsOneWidget);
    });

    testWidgets('creates a job from Every 6 hours', (tester) async {
      server
        ..on(
          'POST',
          '/api/cron/jobs',
          cronJobRow(id: 'new', name: 'GPU'),
          query: {'profile': 'work'},
        )
        ..on('GET', '/api/cron/jobs/new', cronJobRow(id: 'new', name: 'GPU'))
        ..on('GET', '/api/cron/jobs/new/runs', {'runs': []});
      await openCustom(tester);

      await type(tester, 'job-name', 'GPU');
      await type(tester, 'job-prompt', 'Check the price');
      await pickMode(tester, 'Every');
      await type(tester, 'when-amount', '6');
      await tester.tap(find.byKey(const Key('when-unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('hours').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('when-preview')), findsOneWidget);
      await save(tester);

      final post = server.requests.lastWhere(
        (r) => r.method == 'POST' && r.path == '/api/cron/jobs',
      );
      expect(jsonDecode(post.data as String), {
        'paused': false,
        'prompt': 'Check the price',
        'schedule': 'every 6h',
        'name': 'GPU',
        'deliver': 'local',
        'no_agent': false,
      });
    });

    testWidgets('weekly writes the chosen days', (tester) async {
      server.on('POST', '/api/cron/jobs', cronJobRow(id: 'w'));
      server.on('GET', '/api/cron/jobs/w', cronJobRow(id: 'w'));
      server.on('GET', '/api/cron/jobs/w/runs', {'runs': []});
      await openCustom(tester);
      await type(tester, 'job-prompt', 'Weekly thing');

      await pickMode(tester, 'Weekly');
      // Weekdays are chosen to begin with: drop Tue, Wed and Fri.
      for (final day in ['Tue', 'Wed', 'Fri']) {
        await tester.tap(find.text(day));
        await tester.pump();
      }
      await save(tester);

      final post = server.requests.lastWhere(
        (r) => r.method == 'POST' && r.path == '/api/cron/jobs',
      );
      expect(
        jsonDecode(post.data as String),
        containsPair('schedule', '0 8 * * 1,4'),
      );
    });

    testWidgets('a raw expression has no preview', (tester) async {
      await openCustom(tester);

      await pickMode(tester, 'Cron');
      await type(tester, 'when-cron', '*/7 9-17 * * 1-5');

      expect(find.byKey(const Key('when-preview')), findsNothing);
      expect(
        find.text('The server works out the next run when you save.'),
        findsOneWidget,
      );
    });

    testWidgets('refuses a task with nothing to run', (tester) async {
      await openCustom(tester);

      await tester.tap(find.widgetWithText(TextButton, 'Save'));
      await tester.pump();

      expect(
        find.text('A task needs a prompt, a skill or a script'),
        findsOneWidget,
      );
      expect(server.requests.where((r) => r.method == 'POST'), isEmpty);
    });

    testWidgets('keeps the form and shows the reason on a refusal', (
      tester,
    ) async {
      server.on('POST', '/api/cron/jobs', {
        'detail': 'script must be inside /x/scripts',
      }, status: 400);
      await openCustom(tester);
      await type(tester, 'job-prompt', 'x');
      await tester.ensureVisible(find.byKey(const Key('job-advanced')));
      await tester.tap(find.byKey(const Key('job-advanced')));
      await tester.pumpAndSettle();
      await type(tester, 'job-script', '../evil.sh');

      await save(tester);

      expect(find.text('script must be inside /x/scripts'), findsOneWidget);
      // The refusal scrolls the form to its top; the advanced field is below.
      await tester.scrollUntilVisible(
        find.byKey(const Key('job-script')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('../evil.sh'), findsOneWidget);
      expect(find.text('New task'), findsOneWidget);
    });

    testWidgets('warns when the target has no home channel', (tester) async {
      await openCustom(tester);

      await tester.tap(find.byKey(const Key('job-deliver')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discord').last);
      await tester.pumpAndSettle();

      expect(
        find.text('No home channel is set on the server for this platform.'),
        findsOneWidget,
      );
    });

    testWidgets('offers the profile choice when there are several', (
      tester,
    ) async {
      await openCustom(tester);

      expect(find.byKey(const Key('job-profile')), findsOneWidget);
    });

    testWidgets('catch up opens on for a recurring task and sends an off', (
      tester,
    ) async {
      server.on('POST', '/api/cron/jobs', cronJobRow(id: 'new'));
      server.on('GET', '/api/cron/jobs/new', cronJobRow(id: 'new'));
      server.on('GET', '/api/cron/jobs/new/runs', {'runs': []});
      await openCustom(tester);

      expect(catchUpOn(tester), isTrue);
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('job-catch-up')),
          matching: find.byType(Switch),
        ),
      );
      await tester.pump();
      expect(catchUpOn(tester), isFalse);
      await type(tester, 'job-prompt', 'Check the price');
      await save(tester);

      final post = server.requests.lastWhere(
        (r) => r.method == 'POST' && r.path == '/api/cron/jobs',
      );
      expect(jsonDecode(post.data as String), containsPair('catch_up', false));
    });

    testWidgets('catch up opens off for a one-shot', (tester) async {
      await openCustom(tester);
      await pickMode(tester, 'Once');
      await tester.pump();

      expect(catchUpOn(tester), isFalse);
    });

    testWidgets('asks before discarding entered text', (tester) async {
      await openCustom(tester);
      await type(tester, 'job-prompt', 'half a thought');

      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('New task'), findsOneWidget);

      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.text('New task'), findsNothing);
    });

    testWidgets('closes without asking when nothing was entered', (
      tester,
    ) async {
      await openCustom(tester);

      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();

      expect(find.text('Discard changes?'), findsNothing);
      expect(find.text('New task'), findsNothing);
    });
  });

  group('edit', () {
    Future<void> openEdit(WidgetTester tester, Map<String, Object?> row) async {
      server
        ..on('GET', '/api/cron/jobs', [row])
        ..on('GET', '/api/cron/jobs/job1', row)
        ..on('GET', '/api/cron/jobs/job1/runs', {'runs': []});
      await pumpScreen(tester);
      await tester.tap(find.text('Morning brief'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
    }

    testWidgets('opens with the job\'s own values and sends only a change', (
      tester,
    ) async {
      server.on('PUT', '/api/cron/jobs/job1', cronJobRow(prompt: 'New prompt'));
      await openEdit(
        tester,
        cronJobRow(
          prompt: 'Old prompt',
          schedule: {'kind': 'interval', 'minutes': 360},
        ),
      );
      expect(find.text('Old prompt'), findsOneWidget);
      expect(shownMode(tester), WhenMode.every);
      expect(find.text('6'), findsOneWidget);

      await type(tester, 'job-prompt', 'New prompt');
      await save(tester);

      final put = server.requests.lastWhere((r) => r.method == 'PUT');
      expect(jsonDecode(put.data as String), {
        'updates': {'prompt': 'New prompt'},
      });
      expect(put.queryParameters['profile'], 'work');
    });

    testWidgets('shows an unusual expression as Cron with its text', (
      tester,
    ) async {
      await openEdit(
        tester,
        cronJobRow(schedule: {'kind': 'cron', 'expr': '*/7 9-17 * * 1-5'}),
      );

      expect(shownMode(tester), WhenMode.cron);
      expect(find.text('*/7 9-17 * * 1-5'), findsOneWidget);
    });

    testWidgets('catch up shows a stored override and sends only a change', (
      tester,
    ) async {
      server.on('PUT', '/api/cron/jobs/job1', cronJobRow(catchUp: false));
      await openEdit(tester, cronJobRow(catchUp: true));

      expect(catchUpOn(tester), isTrue);
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('job-catch-up')),
          matching: find.byType(Switch),
        ),
      );
      await tester.pump();
      expect(catchUpOn(tester), isFalse);
      await save(tester);

      final put = server.requests.lastWhere((r) => r.method == 'PUT');
      expect(jsonDecode(put.data as String), {
        'updates': {'catch_up': false},
      });
    });

    testWidgets('catch up opens on without an override and stays untouched', (
      tester,
    ) async {
      server.on('PUT', '/api/cron/jobs/job1', cronJobRow());
      await openEdit(tester, cronJobRow());

      expect(catchUpOn(tester), isTrue);
      await save(tester);

      final put = server.requests.lastWhere((r) => r.method == 'PUT');
      expect(jsonDecode(put.data as String), {'updates': <String, Object?>{}});
    });

    testWidgets('has no profile choice and no paused switch', (tester) async {
      await openEdit(tester, cronJobRow());

      expect(find.byKey(const Key('job-profile')), findsNothing);
      expect(find.byKey(const Key('job-paused')), findsNothing);
    });
  });

  testWidgets('screen readers get Refresh and Advanced by name', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpScreen(tester);
    expect(
      tester.getSemantics(find.byIcon(Icons.refresh)),
      namedButton('Refresh'),
    );

    await tester.tap(find.byKey(const Key('schedules-new')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('custom-task')));
    await tester.pumpAndSettle();
    final advanced = find.text('Advanced');
    await tester.ensureVisible(advanced);
    // The disclosure sits at the bottom edge after its own scroll; lift it
    // clear so the tap lands on the row rather than the edge.
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -160));
    await tester.pumpAndSettle();
    expect(tester.getSemantics(advanced), disclosure('Advanced', open: false));
    await tester.tap(advanced);
    await tester.pumpAndSettle();
    expect(tester.getSemantics(advanced), disclosure('Advanced', open: true));
    handle.dispose();
  });
}
