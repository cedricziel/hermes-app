import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/auth/auth_controller.dart';
import 'package:hermes_app/src/chat/invalidation/change_signal.dart';
import 'package:hermes_app/src/profiles/hermes_profiles_repository.dart';
import 'package:hermes_app/src/skills/hermes_skills_repository.dart';
import 'package:hermes_app/src/skills/skills_screen.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/fake_change_feed.dart';
import 'support/fake_hermes_server.dart';
import 'support/fake_session_auth.dart';
import 'support/test_localizations.dart';

/// `skills.changed` refetches the installed catalog on the page, for the
/// current connection and profile, without clearing what the user chose.
void main() {
  late FakeHermesServer server;
  late FakeChangeFeed feed;
  late FakeSessionAuth auth;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    server = FakeHermesServer()
      ..on('GET', '/api/skills', [
        skillRow(name: 'apple-notes', category: 'apple'),
      ])
      ..on('PUT', '/api/skills/lock', {'ok': true})
      ..on('PUT', '/api/skills/toggle', {'ok': true})
      ..on(
        'GET',
        '/api/profiles',
        profileListBody([profileRow(name: 'work'), profileRow(name: 'home')]),
      );
    feed = FakeChangeFeed();
    auth = FakeSessionAuth();
  });

  tearDown(() async {
    auth.dispose();
    await feed.close();
  });

  Future<void> pumpSkills(WidgetTester tester, {bool settle = true}) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthController>.value(
        value: auth,
        child: MaterialApp(
          localizationsDelegates: kTestLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (_, child) => AppThemeScopes(child: child!),
          home: SkillsScreen(
            repository: HermesSkillsRepository(server.client().raw),
            profiles: HermesProfilesRepository(server.client().raw),
            chatProfile: 'work',
            changeSource: feed,
          ),
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  int reads() => server.requestsTo('GET', '/api/skills').length;

  test('the frame decodes to the skills resource', () {
    expect(
      ChangeSignal.decode('skills.changed', const {})?.resource,
      InvalidationResource.skills,
    );
    expect(ChangeSignal.decode('skills.changed', null), isNull);
  });

  testWidgets('the frame refetches the catalog for the current profile', (
    tester,
  ) async {
    await pumpSkills(tester);
    expect(find.text('apple-notes'), findsOneWidget);

    server.on('GET', '/api/skills', [
      skillRow(name: 'apple-notes', category: 'apple'),
      skillRow(name: 'from-elsewhere', category: 'apple'),
    ]);
    feed.hint('skills.changed');
    await tester.pumpAndSettle();

    expect(reads(), 2);
    expect(server.requestsTo('GET', '/api/skills').last.queryParameters, {
      'profile': 'work',
    });
    expect(find.text('from-elsewhere'), findsOneWidget);
  });

  testWidgets('a burst becomes one read', (tester) async {
    await pumpSkills(tester);
    feed
      ..hint('skills.changed')
      ..hint('skills.changed')
      ..hint('skills.changed');
    await tester.pumpAndSettle();

    expect(reads(), 2);
  });

  testWidgets('a frame for a replaced connection is ignored', (tester) async {
    await pumpSkills(tester);
    final previous = feed.current;
    feed.current = Object();

    feed.hint('skills.changed', connection: previous);
    await tester.pumpAndSettle();

    expect(reads(), 1);
  });

  testWidgets('a failed refetch keeps the last list', (tester) async {
    await pumpSkills(tester);
    server.on('GET', '/api/skills', {'detail': 'x'}, status: 500);

    feed.hint('skills.changed');
    await tester.pumpAndSettle();

    expect(reads(), 2);
    expect(find.text('apple-notes'), findsOneWidget);
  });

  testWidgets('a filter and a search survive the refetch', (tester) async {
    await pumpSkills(tester);
    await tester.enterText(find.byType(TextField), 'apple');
    await tester.pump();

    feed.hint('skills.changed');
    await tester.pumpAndSettle();

    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      'apple',
    );
    expect(find.text('apple-notes'), findsOneWidget);
  });

  testWidgets('a lock the catalog no longer holds is cleared', (tester) async {
    await pumpSkills(tester);
    await tester.tap(find.text('apple-notes'));
    await tester.pumpAndSettle();

    final lock = find.descendant(
      of: find.byKey(const ValueKey('skill-lock')),
      matching: find.byType(Switch),
    );
    await tester.tap(lock);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(lock).value, isTrue);

    // Another client unlocked it; the catalog still says unlocked.
    feed.hint('skills.changed');
    await tester.pumpAndSettle();

    expect(tester.widget<Switch>(lock).value, isFalse);
  });

  testWidgets('an enabled change the catalog no longer holds is cleared', (
    tester,
  ) async {
    await pumpSkills(tester);
    final tile = find.byKey(const ValueKey('skill-apple-notes'));
    final toggle = find.descendant(of: tile, matching: find.byType(Switch));
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(toggle).value, isFalse);

    feed.hint('skills.changed');
    await tester.pumpAndSettle();

    expect(tester.widget<Switch>(toggle).value, isTrue);
  });

  testWidgets('a hint during the first load still shows the list', (
    tester,
  ) async {
    final gate = Completer<FakeResponse>();
    server.onRequest(
      'GET',
      '/api/skills',
      (_) => gate.future,
      query: {'profile': 'work'},
    );
    await pumpSkills(tester, settle: false);

    feed.hint('skills.changed');
    await tester.pump();
    gate.complete((
      status: 200,
      body: [skillRow(name: 'arrived', category: 'work')],
    ));
    await tester.pumpAndSettle();

    expect(reads(), 2);
    expect(find.text('arrived'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('a failed hint during the first load offers Retry', (
    tester,
  ) async {
    final gate = Completer<FakeResponse>();
    var gets = 0;
    server.onRequest('GET', '/api/skills', (_) async {
      if (++gets == 1) {
        await gate.future;
        return (
          status: 200,
          body: [skillRow(name: 'arrived', category: 'work')],
        );
      }
      return (status: 500, body: {'detail': 'x'});
    }, query: {'profile': 'work'});
    await pumpSkills(tester, settle: false);

    feed.hint('skills.changed');
    await tester.pumpAndSettle();
    expect(find.text('Could not load skills'), findsOneWidget);

    gate.complete((
      status: 200,
      body: [skillRow(name: 'arrived', category: 'work')],
    ));
    await tester.pumpAndSettle();

    expect(reads(), 2);
    expect(find.text('Could not load skills'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('a profile switch spans an invalidation read', (tester) async {
    await pumpSkills(tester);
    final gate = Completer<FakeResponse>();
    server.onRequest(
      'GET',
      '/api/skills',
      (_) => gate.future,
      query: {'profile': 'work'},
    );
    server.on(
      'GET',
      '/api/skills',
      [skillRow(name: 'home-skill', category: 'home')],
      query: {'profile': 'home'},
    );

    feed.hint('skills.changed');
    await tester.pump();
    expect(server.requestsTo('GET', '/api/skills').last.queryParameters, {
      'profile': 'work',
    });

    await tester.tap(find.text('work'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, 'home'));
    await tester.pumpAndSettle();
    expect(find.text('home-skill'), findsOneWidget);

    gate.complete((
      status: 200,
      body: [skillRow(name: 'work-skill', category: 'work')],
    ));
    await tester.pumpAndSettle();

    expect(find.text('work-skill'), findsNothing);
    expect(find.text('home-skill'), findsOneWidget);
  });
}
