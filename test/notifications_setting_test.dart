import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/auth/auth_controller.dart';
import 'package:hermes_app/src/chat/chat_screen.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/live_activities/live_activities.dart';
import 'package:hermes_app/src/notifications/notification_settings.dart';
import 'package:hermes_app/src/notifications/notifications_dialog.dart';
import 'package:hermes_app/src/share/share_controller.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/widgets/grouped_list.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/fake_live_activity_service.dart';
import 'support/fake_share_inbox.dart';
import 'support/tooltip_finder.dart';

void main() {
  late NotificationSettings settings;
  final notifyTile = find.byKey(const Key('notify-me'));
  Finder switchOf(Finder row) =>
      find.descendant(of: row, matching: find.byType(Switch));

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    settings = NotificationSettings();
  });

  Future<void> openDialog(
    WidgetTester tester, {
    LiveActivities? liveActivities,
  }) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.runAsync(settings.load);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AuthController()),
          ChangeNotifierProvider(
            create: (_) => ShareController(FakeShareInbox()),
          ),
          ChangeNotifierProvider.value(value: settings),
          Provider<LiveActivities?>.value(value: liveActivities),
        ],
        child: MaterialApp(
          builder: (_, child) => AppThemeScopes(child: child!),
          theme: buildHermesLightTheme(),
          home: const ChatScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.tooltip('Account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Notifications'));
    await tester.pumpAndSettle();
  }

  testWidgets('the account menu opens the dialog with the switch on', (
    tester,
  ) async {
    await openDialog(tester);

    expect(notifyTile, findsOneWidget);
    expect(tester.widget<GroupedSwitchRow>(notifyTile).value, isTrue);
  });

  testWidgets('the dialog says alerts need the app to be running', (
    tester,
  ) async {
    await openDialog(tester);

    expect(
      find.text(
        'Alerts arrive while Pocketwing is running, including for a short time '
        'after you leave it.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('flipping the switch turns notifications off', (tester) async {
    await openDialog(tester);

    await tester.tap(switchOf(notifyTile));
    await tester.pumpAndSettle();

    expect(settings.enabled, isFalse);
    expect(tester.widget<GroupedSwitchRow>(notifyTile).value, isFalse);
  });

  testWidgets('a denied permission points to system settings', (tester) async {
    await tester.runAsync(() => settings.recordPermission(granted: false));

    await openDialog(tester);

    expect(
      find.text('Turn on notifications for Pocketwing in system settings.'),
      findsOneWidget,
    );
  });

  testWidgets('no permission hint when nothing was denied', (tester) async {
    await openDialog(tester);

    expect(
      find.text('Turn on notifications for Pocketwing in system settings.'),
      findsNothing,
    );
  });

  testWidgets('no permission hint while the switch is off', (tester) async {
    await tester.runAsync(() async {
      await settings.recordPermission(granted: false);
      await settings.setEnabled(false);
    });

    await openDialog(tester);

    expect(
      find.text('Turn on notifications for Pocketwing in system settings.'),
      findsNothing,
    );
  });

  testWidgets('the dialog has a switch for scheduled tasks, on to begin with', (
    tester,
  ) async {
    await openDialog(tester);

    final tile = find.byKey(const Key('schedule-alerts'));
    expect(tester.widget<GroupedSwitchRow>(tile).value, isTrue);

    await tester.tap(switchOf(tile));
    await tester.pumpAndSettle();

    expect(tester.widget<GroupedSwitchRow>(tile).value, isFalse);
    expect(settings.scheduleAlerts, isFalse);
  });

  testWidgets('the scheduled tasks switch waits for notifications to be on', (
    tester,
  ) async {
    await openDialog(tester);

    await tester.tap(switchOf(notifyTile));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<GroupedSwitchRow>(find.byKey(const Key('schedule-alerts')))
          .onChanged,
      isNull,
    );
  });

  testWidgets('the dialog has a switch for messages from Hermes, on to '
      'begin with', (tester) async {
    await openDialog(tester);

    final tile = find.byKey(const Key('agent-messages'));
    expect(tester.widget<GroupedSwitchRow>(tile).value, isTrue);

    await tester.tap(switchOf(tile));
    await tester.pumpAndSettle();

    expect(tester.widget<GroupedSwitchRow>(tile).value, isFalse);
    expect(settings.agentMessages, isFalse);
  });

  testWidgets('the messages switch waits for notifications to be on', (
    tester,
  ) async {
    await openDialog(tester);

    await tester.tap(switchOf(notifyTile));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<GroupedSwitchRow>(find.byKey(const Key('agent-messages')))
          .onChanged,
      isNull,
    );
  });

  group('the messages row by platform', () {
    Future<void> openOn(WidgetTester tester, TargetPlatform platform) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.runAsync(settings.load);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: settings,
          child: MaterialApp(
            builder: (_, child) => AppThemeScopes(child: child!),
            theme: buildHermesLightTheme(platform: platform),
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => showNotificationsDialog(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    final row = find.byKey(const Key('agent-messages'));
    const background = 'or when the system lets it check in the background';

    for (final platform in [TargetPlatform.linux, TargetPlatform.windows]) {
      testWidgets('is shown on $platform without a background check', (
        tester,
      ) async {
        await openOn(tester, platform);

        expect(row, findsOneWidget);
        expect(find.textContaining('Hermes profile starts'), findsOneWidget);
        expect(find.textContaining(background), findsNothing);
        expect(find.textContaining('open the app to answer'), findsOneWidget);
        expect(find.textContaining('can be answered from'), findsNothing);
        expect(
          find.textContaining('you can reply to a finished'),
          findsNothing,
        );
      });
    }

    for (final platform in [TargetPlatform.iOS, TargetPlatform.macOS]) {
      testWidgets('says a finished reply can be answered on $platform', (
        tester,
      ) async {
        await openOn(tester, platform);

        expect(
          find.textContaining(
            'On iPhone, iPad and Mac you can reply to a finished reply from '
            'its notification. Not while App Lock is on.',
          ),
          findsOneWidget,
        );
      });
    }

    testWidgets('says nothing of replying on Android', (tester) async {
      await openOn(tester, TargetPlatform.android);

      expect(find.textContaining('you can reply to a finished'), findsNothing);
    });

    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      testWidgets('mentions the background check on $platform', (tester) async {
        await openOn(tester, platform);

        expect(row, findsOneWidget);
        expect(find.textContaining(background), findsOneWidget);
      });
    }

    testWidgets('does not promise a background check on macOS', (tester) async {
      await openOn(tester, TargetPlatform.macOS);

      expect(row, findsOneWidget);
      expect(find.textContaining('Hermes profile starts'), findsOneWidget);
      expect(find.textContaining(background), findsNothing);
    });
  });

  group('Live Activities', () {
    final tile = find.byKey(const Key('live-activities'));
    const hint = 'Turn on Live Activities for Pocketwing in system settings.';
    late FakeLiveActivityService service;

    Future<LiveActivities> activities(WidgetTester tester) async {
      service = FakeLiveActivityService();
      final activities = LiveActivities(service: service, settings: settings);
      addTearDown(activities.dispose);
      await tester.runAsync(activities.start);
      return activities;
    }

    testWidgets('no switch where there are none', (tester) async {
      await openDialog(tester);

      expect(tile, findsNothing);
    });

    testWidgets('on to begin with, and off ends what is shown', (tester) async {
      final live = await activities(tester);
      await openDialog(tester, liveActivities: live);
      expect(tester.widget<GroupedSwitchRow>(tile).value, isTrue);
      expect(find.text(hint), findsNothing);

      await tester.runAsync(() async {
        live.begin(ChatThread(id: 's1', title: 'T', updatedAt: DateTime(2026)));
        await pumpEventQueue();
      });
      expect(service.running, hasLength(1));

      await tester.tap(switchOf(tile));
      await tester.pumpAndSettle();
      await tester.runAsync(pumpEventQueue);

      expect(settings.liveActivities, isFalse);
      expect(service.running, isEmpty);
    });

    testWidgets('says where to turn them on when iOS has them off', (
      tester,
    ) async {
      service = FakeLiveActivityService()..allow = false;
      final live = LiveActivities(service: service, settings: settings);
      addTearDown(live.dispose);
      await tester.runAsync(live.start);

      await openDialog(tester, liveActivities: live);

      expect(find.text(hint), findsOneWidget);
    });
  });
}
