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

  Future<void> pumpSkills(WidgetTester tester) async {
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
    await tester.pumpAndSettle();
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
}
