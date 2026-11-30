import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/auth/auth_controller.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'package:hermes_app/src/models/hermes_models_repository.dart';
import 'package:hermes_app/src/profiles/hermes_profiles_repository.dart';
import 'package:hermes_app/src/profiles/profiles_screen.dart';
import 'package:hermes_app/src/widgets/app_banner.dart';

import 'support/accessibility.dart';
import 'support/fake_hermes_server.dart';
import 'support/fake_session_auth.dart';

/// The profiles screen against a fake dashboard, through the real generated
/// client.
void main() {
  late FakeHermesServer server;

  setUp(() {
    server = FakeHermesServer()
      ..on(
        'GET',
        '/api/profiles',
        profileListBody([
          profileRow(name: 'default', isDefault: true, model: 'hermes-4'),
          profileRow(
            name: 'work',
            displayName: 'Work assistant',
            description: 'Day job',
            skillCount: 12,
          ),
        ]),
      )
      ..on('GET', '/api/profiles/active', activeProfileBody(active: 'default'));
  });

  Future<void> pumpProfiles(
    WidgetTester tester, {
    String? chatProfile,
    ValueChanged<String>? onSwitched,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ProfilesScreen(
          repository: HermesProfilesRepository(server.client().raw),
          models: HermesModelsRepository(server.client().raw),
          chatProfile: chatProfile,
          onSwitched: onSwitched,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('lists every profile with its label and description', (
    tester,
  ) async {
    await pumpProfiles(tester);

    expect(find.text('default'), findsOneWidget);
    expect(find.text('Work assistant'), findsOneWidget);
    expect(find.textContaining('Day job'), findsOneWidget);
  });

  testWidgets('shows a spinner while the profiles load', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ProfilesScreen(
          repository: HermesProfilesRepository(server.client().raw),
        ),
      ),
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('a new profile is created from the bar and listed', (
    tester,
  ) async {
    server.on('POST', '/api/profiles', {'ok': true, 'name': 'travel'});
    await pumpProfiles(tester);
    server.on(
      'GET',
      '/api/profiles',
      profileListBody([
        profileRow(name: 'default', isDefault: true),
        profileRow(name: 'travel'),
      ]),
    );

    await tester.tap(find.byKey(const Key('profiles-new')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('new-profile-name')), 'travel');
    await tester.pump();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(
      jsonBody(server.requestsTo('POST', '/api/profiles').single),
      containsPair('name', 'travel'),
    );
    expect(find.byKey(const ValueKey('profile-travel')), findsOneWidget);
  });

  testWidgets('a create stopped by an expiry says nothing', (tester) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final auth = FakeSessionAuth();
    addTearDown(auth.dispose);
    final post = Completer<FakeResponse>();
    server.onRequest('POST', '/api/profiles', (_) => post.future);
    await tester.pumpWidget(
      MultiProvider(
        providers: [ChangeNotifierProvider<AuthController>.value(value: auth)],
        child: MaterialApp(
          home: ProfilesScreen(
            repository: HermesProfilesRepository(server.client().raw),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('profiles-new')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('new-profile-name')), 'writer');
    await tester.pump();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    // The session expires while the create is out; the screen stays current.
    auth.depart();
    post.complete((status: 500, body: {'detail': 'Traceback'}));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsNothing);
    expect(find.textContaining('Could not create the profile'), findsNothing);
  });

  testWidgets(
    'a create the session expired under says nothing when it recovers',
    (tester) async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final auth = FakeSessionAuth();
      addTearDown(auth.dispose);
      final post = Completer<FakeResponse>();
      server.onRequest('POST', '/api/profiles', (_) => post.future);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthController>.value(value: auth),
          ],
          child: MaterialApp(
            home: ProfilesScreen(
              repository: HermesProfilesRepository(server.client().raw),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('profiles-new')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('new-profile-name')),
        'writer',
      );
      await tester.pump();
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();

      // The same owner recovers before the cancelled request answers: allowed
      // requests and the owner generation both look right again.
      auth.expire();
      auth.recover();
      post.complete((status: 500, body: {'detail': 'Traceback'}));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing);
      expect(find.textContaining('Could not create the profile'), findsNothing);
    },
  );

  testWidgets('a create submitted after a recovery still says why', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final auth = FakeSessionAuth();
    addTearDown(auth.dispose);
    final post = Completer<FakeResponse>();
    server.onRequest('POST', '/api/profiles', (_) => post.future);
    await tester.pumpWidget(
      MultiProvider(
        providers: [ChangeNotifierProvider<AuthController>.value(value: auth)],
        child: MaterialApp(
          home: ProfilesScreen(
            repository: HermesProfilesRepository(server.client().raw),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('profiles-new')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('new-profile-name')), 'writer');
    await tester.pump();

    // The session expires and recovers while the form is open; the create is
    // submitted afterwards, so its answer belongs to this session.
    auth.expire();
    auth.recover();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    post.complete((status: 500, body: {'detail': 'Traceback'}));
    await tester.pumpAndSettle();

    expect(
      find.text('Could not create the profile: the server answered 500.'),
      findsOneWidget,
    );
  });

  testWidgets('a failed create shows its banner, Dismiss clears it', (
    tester,
  ) async {
    server.on('POST', '/api/profiles', {'detail': 'nope'}, status: 500);
    await pumpProfiles(tester);

    await tester.tap(find.byKey(const Key('profiles-new')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('new-profile-name')), 'writer');
    await tester.pump();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    final message = find.text(
      'Could not create the profile: the server answered 500.',
    );
    // In the page's own banner, not a notice of the app's.
    expect(
      find.descendant(of: find.byType(AppBanner), matching: message),
      findsOneWidget,
    );
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byKey(const ValueKey('profile-work')), findsOneWidget);

    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();

    expect(message, findsNothing);
    expect(find.byKey(const ValueKey('profile-work')), findsOneWidget);
  });

  testWidgets('a successful retry clears the earlier failure', (tester) async {
    server.on('POST', '/api/profiles', {'detail': 'nope'}, status: 500);
    await pumpProfiles(tester);

    await tester.tap(find.byKey(const Key('profiles-new')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('new-profile-name')), 'travel');
    await tester.pump();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not create the profile'), findsOneWidget);

    server.on('POST', '/api/profiles', {'ok': true, 'name': 'travel'});
    server.on(
      'GET',
      '/api/profiles',
      profileListBody([
        profileRow(name: 'default', isDefault: true),
        profileRow(name: 'work'),
        profileRow(name: 'travel'),
      ]),
    );
    await tester.tap(find.byKey(const Key('profiles-new')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('new-profile-name')), 'travel');
    await tester.pump();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not create the profile'), findsNothing);
  });

  testWidgets('a create that succeeds after the screen is gone is quiet', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final auth = FakeSessionAuth();
    addTearDown(auth.dispose);
    final post = Completer<FakeResponse>();
    server.onRequest('POST', '/api/profiles', (_) => post.future);
    await tester.pumpWidget(
      MultiProvider(
        providers: [ChangeNotifierProvider<AuthController>.value(value: auth)],
        child: MaterialApp(
          home: ProfilesScreen(
            repository: HermesProfilesRepository(server.client().raw),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('profiles-new')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('new-profile-name')), 'writer');
    await tester.pump();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    // The screen goes before the create answers, with a success.
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    post.complete((status: 200, body: {'ok': true, 'name': 'writer'}));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('marks only the active profile as active', (tester) async {
    await pumpProfiles(tester);

    expect(find.text('Active'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('profile-default')),
        matching: find.text('Active'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('choosing a profile leaves the CLI default unchanged', (
    tester,
  ) async {
    final switched = <String>[];
    await pumpProfiles(
      tester,
      chatProfile: 'default',
      onSwitched: switched.add,
    );

    await tester.tap(find.text('Work assistant'));
    await tester.pumpAndSettle();

    expect(switched, ['work']);
    expect(server.requests.where((r) => r.method != 'GET'), isEmpty);
    expect(
      find.text('The chat shows work. The CLI default is default.'),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('profile-default')),
        matching: find.text('Active'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('choosing the current recipient leaves the chat untouched', (
    tester,
  ) async {
    final switched = <String>[];
    await pumpProfiles(tester, chatProfile: 'work', onSwitched: switched.add);
    final requests = server.requests.length;

    await tester.tap(find.text('Work assistant'));
    await tester.pumpAndSettle();

    expect(switched, isEmpty);
    expect(server.requests, hasLength(requests));
  });

  testWidgets('a failed availability read keeps the recipient and says so', (
    tester,
  ) async {
    await pumpProfiles(tester);
    server.on('GET', '/api/profiles', {'detail': 'x'}, status: 500);

    await tester.tap(find.text('Work assistant'));
    await tester.pumpAndSettle();

    expect(find.text('Could not switch profile'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('profile-default')),
        matching: find.text('Active'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a removed recipient preserves the chat and shows an error', (
    tester,
  ) async {
    final switched = <String>[];
    await pumpProfiles(
      tester,
      chatProfile: 'default',
      onSwitched: switched.add,
    );
    server.on(
      'GET',
      '/api/profiles',
      profileListBody([profileRow(name: 'default')]),
    );

    await tester.tap(find.text('Work assistant'));
    await tester.pumpAndSettle();

    expect(switched, isEmpty);
    expect(find.text('Could not switch profile'), findsOneWidget);
    expect(find.textContaining('The chat shows work'), findsNothing);
    expect(server.requests.where((r) => r.method != 'GET'), isEmpty);
  });

  group('the profile shown in the chat', () {
    final notice = find.textContaining('CLI default');

    testWidgets('is not remarked on while it is the CLI default', (
      tester,
    ) async {
      await pumpProfiles(tester, chatProfile: 'default');

      expect(notice, findsNothing);
    });

    testWidgets('is named next to the CLI default when they differ', (
      tester,
    ) async {
      server.on(
        'GET',
        '/api/profiles/active',
        activeProfileBody(active: 'work'),
      );

      await pumpProfiles(tester, chatProfile: 'default');

      expect(notice, findsOneWidget);
      expect(
        tester.widget<Text>(notice).data,
        'The chat shows default. The CLI default is work.',
      );
    });

    testWidgets('is the dashboard\'s own profile when the chat has none', (
      tester,
    ) async {
      server.on(
        'GET',
        '/api/profiles/active',
        activeProfileBody(active: 'work', current: 'default'),
      );

      await pumpProfiles(tester);

      expect(
        tester.widget<Text>(notice).data,
        'The chat shows default. The CLI default is work.',
      );
    });

    testWidgets('follows a profile chosen here', (tester) async {
      final switched = <String>[];
      await pumpProfiles(
        tester,
        chatProfile: 'default',
        onSwitched: switched.add,
      );

      await tester.tap(find.text('Work assistant'));
      await tester.pumpAndSettle();

      expect(switched, ['work']);
      expect(notice, findsOneWidget);
    });

    testWidgets('can be switched to the profile that is already active', (
      tester,
    ) async {
      final switched = <String>[];
      server.on(
        'GET',
        '/api/profiles/active',
        activeProfileBody(active: 'work'),
      );
      await pumpProfiles(
        tester,
        chatProfile: 'default',
        onSwitched: switched.add,
      );

      await tester.tap(find.text('Work assistant'));
      await tester.pumpAndSettle();

      expect(server.requestsTo('POST', '/api/profiles/active'), isEmpty);
      expect(switched, ['work']);
    });

    testWidgets('stays put when the switch is rejected', (tester) async {
      final switched = <String>[];
      await pumpProfiles(
        tester,
        chatProfile: 'default',
        onSwitched: switched.add,
      );
      server.on('GET', '/api/profiles', {'detail': 'x'}, status: 500);

      await tester.tap(find.text('Work assistant'));
      await tester.pumpAndSettle();

      expect(switched, isEmpty);
    });
  });

  group('the default model', () {
    const workOptions = {
      'model': 'claude-opus-4',
      'provider': 'anthropic',
      'providers': [
        {
          'slug': 'anthropic',
          'name': 'Anthropic',
          'models': ['claude-opus-4'],
        },
        {
          'slug': 'openrouter',
          'name': 'OpenRouter',
          'models': ['gpt-5'],
        },
      ],
    };
    final changeWork = find.byKey(const Key('profile-model-work'));
    const set = '/api/model/set';

    setUp(() {
      server
        ..on(
          'GET',
          '/api/model/options',
          workOptions,
          query: {'profile': 'work'},
        )
        ..on('POST', set, {
          'ok': true,
          'scope': 'main',
          'provider': 'openrouter',
          'model': 'gpt-5',
        });
    });

    testWidgets('opens the picker for that profile, saying who it affects', (
      tester,
    ) async {
      await pumpProfiles(tester);

      await tester.tap(changeWork);
      await tester.pumpAndSettle();

      expect(find.text('Default model'), findsOneWidget);
      expect(
        find.textContaining('New chats in Work assistant'),
        findsOneWidget,
      );
      expect(find.text('Reasoning effort'), findsNothing);
    });

    testWidgets('saves a picked model and reloads the list', (tester) async {
      await pumpProfiles(tester, chatProfile: 'default');
      final loads = server.requestsTo('GET', '/api/profiles').length;

      await tester.tap(changeWork);
      await tester.pumpAndSettle();
      await tester.tap(find.text('gpt-5'));
      await tester.pumpAndSettle();

      final request = server.requestsTo('POST', set).single;
      expect(request.queryParameters, {'profile': 'work'});
      expect(
        jsonBody(request),
        allOf(
          containsPair('scope', 'main'),
          containsPair('provider', 'openrouter'),
          containsPair('model', 'gpt-5'),
          containsPair('confirm_expensive_model', false),
        ),
      );
      expect(server.requestsTo('PUT', '/api/profiles/work/model'), isEmpty);
      expect(server.requestsTo('GET', '/api/profiles').length, loads + 1);
      expect(
        find.text('New chats in Work assistant use gpt-5'),
        findsOneWidget,
      );
      expect(server.requestsTo('POST', '/api/profiles/active'), isEmpty);
    });

    testWidgets('sends nothing for the current model', (tester) async {
      await pumpProfiles(tester);

      await tester.tap(changeWork);
      await tester.pumpAndSettle();
      await tester.tap(find.text('claude-opus-4'));
      await tester.pumpAndSettle();

      expect(server.requestsTo('POST', set), isEmpty);
    });

    testWidgets('says so when the server refuses the model', (tester) async {
      server.on('POST', set, {'detail': 'not configured'}, status: 400);
      await pumpProfiles(tester);

      await tester.tap(changeWork);
      await tester.pumpAndSettle();
      await tester.tap(find.text('gpt-5'));
      await tester.pumpAndSettle();

      expect(find.text('Could not change the default model'), findsOneWidget);
    });

    group('an expensive model', () {
      void askFirst() => server.onRequest('POST', set, (request) {
        final confirmed =
            (jsonBody(request)! as Map)['confirm_expensive_model'] == true;
        return confirmed
            ? (
                status: 200,
                body: {'ok': true, 'scope': 'main', 'model': 'gpt-5'},
              )
            : (
                status: 200,
                body: {
                  'ok': false,
                  'scope': 'main',
                  'confirm_required': true,
                  'confirm_message': 'gpt-5 costs \$120 per million tokens.',
                },
              );
      });

      testWidgets('is saved once the person confirms', (tester) async {
        askFirst();
        await pumpProfiles(tester);

        await tester.tap(changeWork);
        await tester.pumpAndSettle();
        await tester.tap(find.text('gpt-5'));
        await tester.pumpAndSettle();

        expect(find.text('Use this model?'), findsOneWidget);
        expect(
          find.text('gpt-5 costs \$120 per million tokens.'),
          findsOneWidget,
        );
        expect(
          find.text('New chats in Work assistant use gpt-5'),
          findsNothing,
        );

        await tester.tap(find.text('Use it'));
        await tester.pumpAndSettle();

        final bodies = [
          for (final r in server.requestsTo('POST', set))
            (jsonBody(r)! as Map)['confirm_expensive_model'],
        ];
        expect(bodies, [false, true]);
        expect(
          find.text('New chats in Work assistant use gpt-5'),
          findsOneWidget,
        );
      });

      testWidgets('says so when Hermes asks again after confirming', (
        tester,
      ) async {
        server.on('POST', set, {
          'ok': false,
          'scope': 'main',
          'confirm_required': true,
          'confirm_message': 'gpt-5 costs \$120 per million tokens.',
        });
        await pumpProfiles(tester);

        await tester.tap(changeWork);
        await tester.pumpAndSettle();
        await tester.tap(find.text('gpt-5'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Use it'));
        await tester.pumpAndSettle();

        expect(server.requestsTo('POST', set), hasLength(2));
        expect(find.text('Could not change the default model'), findsOneWidget);
      });

      testWidgets('saves nothing when the person declines', (tester) async {
        askFirst();
        await pumpProfiles(tester);

        await tester.tap(changeWork);
        await tester.pumpAndSettle();
        await tester.tap(find.text('gpt-5'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        expect(server.requestsTo('POST', set), hasLength(1));
        expect(find.textContaining('use gpt-5'), findsNothing);
        expect(find.text('Could not change the default model'), findsNothing);
      });
    });

    testWidgets('says so when the models cannot be loaded', (tester) async {
      server.on(
        'GET',
        '/api/model/options',
        {'detail': 'x'},
        status: 500,
        query: {'profile': 'work'},
      );
      await pumpProfiles(tester);

      await tester.tap(changeWork);
      await tester.pumpAndSettle();

      expect(find.text('Could not load models'), findsOneWidget);
      expect(find.text('Default model'), findsNothing);
    });
  });

  testWidgets('a failed load shows an error with a working retry', (
    tester,
  ) async {
    server.on('GET', '/api/profiles', {'detail': 'boom'}, status: 500);
    await pumpProfiles(tester);
    expect(find.text('Could not load profiles'), findsOneWidget);

    server.on(
      'GET',
      '/api/profiles',
      profileListBody([profileRow(name: 'default', isDefault: true)]),
    );
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Could not load profiles'), findsNothing);
    expect(find.text('default'), findsOneWidget);
  });

  testWidgets('screen readers get the default model button by name', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpProfiles(tester);

    expect(
      tester.getSemantics(
        find.descendant(
          of: find.byKey(const Key('profile-model-work')),
          matching: find.byIcon(Icons.tune),
        ),
      ),
      namedButton('Change default model'),
    );
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });
}
