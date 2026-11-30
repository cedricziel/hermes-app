import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/api/hermes_repositories.dart';
import 'package:hermes_app/src/auth/auth_controller.dart';
import 'package:hermes_app/src/command_palette/palette_sources.dart';

import 'package:hermes_app/src/profiles/chat_profiles.dart';
import 'package:hermes_app/src/profiles/hermes_profiles_repository.dart';
import 'package:hermes_app/src/profiles/mac_profiles_page.dart';
import 'package:hermes_app/src/profiles/widgets/profile_create_failure_banner.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/fake_hermes_server.dart';
import '../support/protected_catalog_auth.dart';

void main() {
  late FakeHermesServer server;
  late ChatProfiles profiles;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    server = FakeHermesServer()
      ..on(
        'GET',
        '/api/profiles',
        profileListBody([
          profileRow(name: 'default', isDefault: true),
          profileRow(name: 'work'),
        ]),
      )
      ..on('GET', '/api/profiles/active', activeProfileBody(active: 'default'));
    profiles = ChatProfiles(HermesProfilesRepository(server.client().raw));
  });

  Future<void> pumpPage(
    WidgetTester tester, {
    PaletteSources? paletteSources,
  }) async {
    addTearDown(profiles.dispose);
    tester.view
      ..physicalSize = const Size(1200, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthController>(
            create: (_) => ProtectedCatalogAuth(server),
          ),
          Provider<HermesRepositories?>.value(
            value: HermesRepositories(server.client()),
          ),
        ],
        child: MaterialApp(
          theme: buildHermesLightTheme(platform: TargetPlatform.macOS),
          home: PaletteSourceScope(
            sources: paletteSources ?? PaletteSources(),
            child: MacProfilesPage(profiles: profiles),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Reads the list the way the page's owner does, outside the fake clock.
  Future<void> readProfiles(WidgetTester tester) async {
    await tester.runAsync(profiles.load);
    await tester.pumpAndSettle();
  }

  testWidgets('a settled failed listing is a loaded palette source', (
    tester,
  ) async {
    final sources = PaletteSources();
    addTearDown(sources.dispose);
    server.on('GET', '/api/profiles', {'detail': 'x'}, status: 500);
    await pumpPage(tester, paletteSources: sources);
    await readProfiles(tester);

    final source = sources.sources.single;
    expect(source.loaded, isTrue);
    expect(source.notLoadedHint(), isEmpty);
    expect(source.search('x'), isEmpty);
  });

  testWidgets('a failed refresh keeps the rows and offers Retry', (
    tester,
  ) async {
    await pumpPage(tester);
    await readProfiles(tester);
    expect(find.text('Could not refresh the profiles.'), findsNothing);
    expect(find.text('work'), findsOneWidget);

    server.on('GET', '/api/profiles', {'detail': 'no'}, status: 500);
    await readProfiles(tester);

    expect(find.text('Could not refresh the profiles.'), findsOneWidget);
    expect(find.text('work'), findsOneWidget);
    final reads = server.requestsTo('GET', '/api/profiles').length;

    server.on(
      'GET',
      '/api/profiles',
      profileListBody([
        profileRow(name: 'default', isDefault: true),
        profileRow(name: 'work'),
      ]),
    );
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {});
    await tester.pumpAndSettle();

    expect(server.requestsTo('GET', '/api/profiles').length, reads + 1);
    expect(find.text('Could not refresh the profiles.'), findsNothing);
  });

  testWidgets('the selected row takes the skills count a later list reports', (
    tester,
  ) async {
    // A row published before its list answered (a create does that) starts
    // with no skills; the list that follows is what knows the count.
    server.on(
      'GET',
      '/api/profiles',
      profileListBody([profileRow(name: 'writer', skillCount: 0)]),
    );
    await pumpPage(tester);
    await readProfiles(tester);
    expect(_skillsValue(tester, '0'), findsOneWidget);

    server.on(
      'GET',
      '/api/profiles',
      profileListBody([profileRow(name: 'writer', skillCount: 58)]),
    );
    await readProfiles(tester);

    expect(_skillsValue(tester, '58'), findsOneWidget);
  });

  testWidgets('a create failure shows beside an unreadable list', (
    tester,
  ) async {
    server.on('GET', '/api/profiles', {'detail': 'no'}, status: 500);
    server.on('POST', '/api/profiles', {'detail': 'nope'}, status: 500);
    await pumpPage(tester);
    await readProfiles(tester);
    expect(find.text('Could not load profiles'), findsOneWidget);

    await tester.tap(find.byKey(const Key('profiles-new')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('new-profile-name')), 'writer');
    await tester.pump();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(find.byType(ProfileCreateFailureBanner), findsOneWidget);
    expect(find.text('Could not load profiles'), findsOneWidget);
  });

  testWidgets('a chat profile that left the list selects one that is there', (
    tester,
  ) async {
    await pumpPage(tester);
    await readProfiles(tester);
    // The chat still names a profile the server no longer lists.
    profiles.showing('travel');
    await tester.pumpAndSettle();

    server.on(
      'GET',
      '/api/profiles',
      profileListBody([profileRow(name: 'work')]),
    );
    await readProfiles(tester);

    // The detail pane shows the profile that is still there, not nothing.
    expect(find.text('/home/hermes/work'), findsOneWidget);
  });
}

/// The Skills row's value text.
Finder _skillsValue(WidgetTester tester, String value) => find.descendant(
  of: find.byKey(const ValueKey('profile-section-skills')),
  matching: find.text(value),
);
