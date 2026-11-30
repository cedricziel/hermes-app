import 'dart:async';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/foundation.dart' show FlutterError, FlutterErrorDetails;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/profiles/chat_profiles.dart';
import 'package:hermes_app/src/profiles/hermes_profiles_repository.dart';
import 'package:hermes_app/src/profiles/profile_create_unconfirmed.dart';

import 'support/fake_hermes_server.dart';

void main() {
  late FakeHermesServer server;
  late ChatProfiles profiles;

  setUp(() {
    server = FakeHermesServer()
      ..on(
        'GET',
        '/api/profiles',
        profileListBody([
          profileRow(name: 'default', isDefault: true),
          profileRow(name: 'work'),
        ]),
      );
    profiles = ChatProfiles(HermesProfilesRepository(server.client().raw));
  });

  test('lists the profiles', () async {
    await profiles.load();
    expect(profiles.profiles.map((p) => p.name), ['default', 'work']);
    expect(profiles.failed, isFalse);
  });

  test(
    'selecting a recipient moves the chat without mutating profiles',
    () async {
      final moved = <String>[];
      profiles
        ..attach(moved.add)
        ..showing('default');

      expect(await profiles.switchTo('work'), isTrue);

      expect(profiles.current, 'work');
      expect(moved, ['work']);
      expect(server.requests.where((r) => r.method != 'GET'), isEmpty);
    },
  );

  test('selecting the current recipient leaves the chat untouched', () async {
    final moved = <String>[];
    profiles
      ..attach(moved.add)
      ..showing('default');

    expect(await profiles.switchTo('default'), isTrue);

    expect(moved, isEmpty);
    expect(server.requests, isEmpty);
  });

  test('a failed availability read preserves the recipient', () async {
    server.on('GET', '/api/profiles', {'detail': 'no'}, status: 500);
    final moved = <String>[];
    profiles
      ..attach(moved.add)
      ..showing('default');

    expect(await profiles.switchTo('work'), isFalse);

    expect(profiles.current, 'default');
    expect(moved, isEmpty);
    expect(server.requests.where((r) => r.method != 'GET'), isEmpty);
  });

  test('a removed recipient cannot become the chat owner', () async {
    server.on(
      'GET',
      '/api/profiles',
      profileListBody([profileRow(name: 'default')]),
    );
    final moved = <String>[];
    profiles
      ..attach(moved.add)
      ..showing('default');

    expect(await profiles.switchTo('work'), isFalse);

    expect(profiles.current, 'default');
    expect(moved, isEmpty);
  });

  test('a delayed selection cannot replace a newer recipient', () async {
    final delayed = Completer<FakeResponse>();
    server.onRequest('GET', '/api/profiles', (_) => delayed.future);
    final moved = <String>[];
    profiles
      ..attach(moved.add)
      ..showing('default');
    final previous = profiles.switchTo('work');
    await Future<void>.delayed(Duration.zero);
    server.on(
      'GET',
      '/api/profiles',
      profileListBody([
        profileRow(name: 'default'),
        profileRow(name: 'work'),
        profileRow(name: 'travel'),
      ]),
    );

    expect(await profiles.switchTo('travel'), isTrue);
    delayed.complete((
      status: 200,
      body: profileListBody([
        profileRow(name: 'default'),
        profileRow(name: 'work'),
      ]),
    ));
    await previous;

    expect(profiles.current, 'travel');
    expect(moved, ['travel']);
  });

  test(
    'a completed previous load cannot reject the latest recipient',
    () async {
      final delayed = Completer<FakeResponse>();
      server.onRequest('GET', '/api/profiles', (_) => delayed.future);
      final moved = <String>[];
      profiles
        ..attach(moved.add)
        ..showing('default');
      final selected = profiles.switchTo('work');

      profiles.showing('travel');
      expect(profiles.current, 'default');
      delayed.complete((
        status: 200,
        body: profileListBody([
          profileRow(name: 'default'),
          profileRow(name: 'work'),
          profileRow(name: 'travel'),
        ]),
      ));

      expect(await selected, isTrue);
      expect(profiles.current, 'work');
      expect(moved, ['work']);
    },
  );

  test(
    'failed validation restores the profile the chat finished loading',
    () async {
      final delayed = Completer<FakeResponse>();
      server.onRequest('GET', '/api/profiles', (_) => delayed.future);
      final moved = <String>[];
      profiles
        ..attach(moved.add)
        ..showing('default');
      final selected = profiles.switchTo('work');

      profiles.showing('travel');
      expect(profiles.current, 'default');
      delayed.complete((status: 500, body: {'detail': 'unavailable'}));

      expect(await selected, isFalse);
      expect(profiles.current, 'travel');
      expect(moved, isEmpty);
    },
  );

  test('creating lists the profiles again', () async {
    server.on('POST', '/api/profiles', {'ok': true, 'name': 'travel'});
    await profiles.create('travel');
    expect(server.requestsTo('GET', '/api/profiles'), hasLength(1));
  });

  test('a created profile is listed before the read answers, and stays '
      'when the read fails', () async {
    server.on('POST', '/api/profiles', {'ok': true, 'name': 'Writer'});
    final listing = Completer<FakeResponse>();
    server.onRequest('GET', '/api/profiles', (_) => listing.future);

    final created = profiles.create('Writer');
    await pumpEventQueue();
    // Hermes writes a named profile lowercased.
    expect(profiles.profiles.map((p) => p.name), ['writer']);

    listing.complete((status: 500, body: {'detail': 'unavailable'}));
    await created;

    expect(profiles.profiles.map((p) => p.name), ['writer']);
    expect(profiles.failed, isTrue);
  });

  test(
    'an answer that does not acknowledge the create publishes nothing',
    () async {
      await profiles.load();
      // A refusal in band, a name without the acknowledgement, and a page that
      // is not a create at all: none of them made a profile.
      for (final answer in [
        {'ok': false, 'name': 'writer'},
        {'name': 'writer'},
        {'ok': true},
        {'ok': true, 'name': ' '},
        {'login': true},
      ]) {
        server.on('POST', '/api/profiles', answer);
        await expectLater(
          profiles.create('writer'),
          throwsA(isA<ProfileCreateUnconfirmed>()),
        );
        expect(profiles.profiles.map((p) => p.name), ['default', 'work']);
      }
      expect(server.requestsTo('POST', '/api/profiles'), hasLength(5));
    },
  );

  test('an older read that fails cannot mark a newer one as failed', () async {
    await profiles.load();
    final older = Completer<FakeResponse>();
    server.onRequest('GET', '/api/profiles', (_) => older.future);
    final stale = profiles.load();
    await pumpEventQueue();

    // A newer read answers first and succeeds.
    server.on(
      'GET',
      '/api/profiles',
      profileListBody([profileRow(name: 'default')]),
    );
    await profiles.load();
    expect(profiles.profiles.map((p) => p.name), ['default']);
    expect(profiles.failed, isFalse);

    // The read that started first now fails: it owns nothing any more.
    older.complete((status: 500, body: {'detail': 'no'}));
    await stale;

    expect(profiles.profiles.map((p) => p.name), ['default']);
    expect(profiles.failed, isFalse);
  });

  test(
    'a refresh without a profile list keeps the rows and offers Retry',
    () async {
      await profiles.load();
      expect(profiles.profiles.map((p) => p.name), ['default', 'work']);

      // A sign-in page on a 2xx is not an empty list.
      server.on('GET', '/api/profiles', {'login': true});
      await profiles.load();

      expect(profiles.profiles.map((p) => p.name), ['default', 'work']);
      expect(profiles.failed, isTrue);

      // A real empty list is one.
      server.on('GET', '/api/profiles', profileListBody([]));
      await profiles.load();

      expect(profiles.profiles, isEmpty);
      expect(profiles.failed, isFalse);
    },
  );

  test('a created profile that is already listed is not added twice', () async {
    await profiles.load();
    server.on('POST', '/api/profiles', {'ok': true, 'name': 'work'});
    final listing = Completer<FakeResponse>();
    server.onRequest('GET', '/api/profiles', (_) => listing.future);
    final seen = <List<String>>[];
    profiles.addListener(
      () => seen.add([for (final p in profiles.profiles) p.name]),
    );

    final created = profiles.create('work');
    await pumpEventQueue();

    // The duplicate would be visible until the read that follows answers.
    expect(profiles.profiles.where((p) => p.name == 'work'), hasLength(1));
    expect(
      seen.where((names) => names.where((n) => n == 'work').length > 1),
      isEmpty,
    );

    listing.complete((
      status: 200,
      body: profileListBody([
        profileRow(name: 'default', isDefault: true),
        profileRow(name: 'work'),
      ]),
    ));
    await created;
    expect(profiles.profiles.where((p) => p.name == 'work'), hasLength(1));
  });

  test('a listing that started before the create cannot erase it', () async {
    final stale = Completer<FakeResponse>();
    server.onRequest('GET', '/api/profiles', (_) => stale.future);
    final loading = profiles.load();
    await pumpEventQueue();

    server.on('POST', '/api/profiles', {'ok': true, 'name': 'writer'});
    server.on(
      'GET',
      '/api/profiles',
      profileListBody([
        profileRow(name: 'default', isDefault: true),
        profileRow(name: 'writer'),
      ]),
    );
    await profiles.create('writer');
    expect(profiles.profiles.map((p) => p.name), contains('writer'));

    // The read that started first answers last, with the list from before.
    stale.complete((
      status: 200,
      body: profileListBody([profileRow(name: 'default', isDefault: true)]),
    ));
    await loading;

    expect(profiles.profiles.map((p) => p.name), contains('writer'));
  });

  test(
    'a pick that answers after a newer read cannot select a removed one',
    () async {
      final pick = Completer<FakeResponse>();
      server.onRequest('GET', '/api/profiles', (_) => pick.future);
      final moved = <String>[];
      profiles
        ..attach(moved.add)
        ..showing('default');
      final selected = profiles.switchTo('work');
      await pumpEventQueue();

      // A newer read finishes first, without `work`.
      server.on(
        'GET',
        '/api/profiles',
        profileListBody([profileRow(name: 'default')]),
      );
      await profiles.load();

      // The pick's own answer still lists it; that list is older than the read.
      pick.complete((
        status: 200,
        body: profileListBody([
          profileRow(name: 'default'),
          profileRow(name: 'work'),
        ]),
      ));

      expect(await selected, isFalse);
      expect(profiles.current, 'default');
      expect(profiles.profiles.map((p) => p.name), ['default']);
      expect(profiles.failed, isFalse);
      expect(moved, isEmpty);
    },
  );

  test('a failed pick offers Retry when it is the newest read', () async {
    final late = Completer<FakeResponse>();
    server.onRequest('GET', '/api/profiles', (_) => late.future);
    final refresh = profiles.load();
    await pumpEventQueue();

    server.on('GET', '/api/profiles', {'detail': 'no'}, status: 500);
    expect(await profiles.switchTo('work'), isFalse);
    expect(profiles.failed, isTrue);

    // The read the pick retired cannot clear the failure when it answers.
    late.complete((
      status: 200,
      body: profileListBody([
        profileRow(name: 'default'),
        profileRow(name: 'work'),
      ]),
    ));
    await refresh;
    expect(profiles.failed, isTrue);

    server.on(
      'GET',
      '/api/profiles',
      profileListBody([profileRow(name: 'default'), profileRow(name: 'work')]),
    );
    await profiles.load();
    expect(profiles.failed, isFalse);
  });

  test('a pick overtaken by a pending read cannot select', () async {
    await profiles.load();
    profiles.showing('default');
    final pick = Completer<FakeResponse>();
    server.onRequest('GET', '/api/profiles', (_) => pick.future);
    final selected = profiles.switchTo('work');
    await pumpEventQueue();

    // A newer read starts and stays pending. The pick's own answer still lists
    // `work`, so only the fact that a newer read owns the list can refuse it.
    final refresh = Completer<FakeResponse>();
    server.onRequest('GET', '/api/profiles', (_) => refresh.future);
    final reload = profiles.load();
    await pumpEventQueue();
    pick.complete((
      status: 200,
      body: profileListBody([
        profileRow(name: 'default'),
        profileRow(name: 'work'),
      ]),
    ));

    expect(await selected, isFalse);
    expect(profiles.current, 'default');

    refresh.complete((
      status: 200,
      body: profileListBody([profileRow(name: 'default')]),
    ));
    await reload;
    expect(profiles.profiles.map((p) => p.name), ['default']);
  });

  test(
    'a failed pick notifies once, already on the reported profile',
    () async {
      await profiles.load();
      profiles.showing('default');
      final read = Completer<FakeResponse>();
      server.onRequest('GET', '/api/profiles', (_) => read.future);
      final picking = profiles.switchTo('work');
      await pumpEventQueue();
      // The chat finishes loading another profile while the pick is out.
      profiles.showing('travel');
      final seen = <(String?, bool)>[];
      profiles.addListener(() => seen.add((profiles.current, profiles.failed)));

      read.complete((status: 500, body: {'detail': 'no'}));

      expect(await picking, isFalse);
      // One notification, and it already carries the restored profile.
      expect(seen, [('travel', true)]);
    },
  );

  test(
    'a bug in a list read is reported, and the list says it failed',
    () async {
      final reported = _captureBugs();
      final broken = ChatProfiles(_BrokenProfiles(server.client().raw));
      addTearDown(broken.dispose);

      await broken.load();

      expect(reported, [isStateError]);
      expect(broken.failed, isTrue);
    },
  );

  test('a bug in a pick read is reported, and the pick fails', () async {
    final reported = _captureBugs();
    final broken = ChatProfiles(_BrokenProfiles(server.client().raw));
    addTearDown(broken.dispose);
    broken.showing('default');

    expect(await broken.switchTo('work'), isFalse);

    expect(reported, [isStateError]);
    expect(broken.current, 'default');
  });

  test('a pick a newer read overtook restores the reported profile', () async {
    await profiles.load();
    profiles.showing('default');
    final pick = Completer<FakeResponse>();
    server.onRequest('GET', '/api/profiles', (_) => pick.future);
    final selected = profiles.switchTo('work');
    await pumpEventQueue();

    // The chat reports another profile while the pick is still out.
    profiles.showing('travel');
    expect(profiles.current, 'default');

    server.on(
      'GET',
      '/api/profiles',
      profileListBody([profileRow(name: 'default')]),
    );
    await profiles.load();
    pick.complete((
      status: 200,
      body: profileListBody([profileRow(name: 'default')]),
    ));

    expect(await selected, isFalse);
    expect(profiles.current, 'travel');
  });

  test('a rejected pick tells listeners what its read published', () async {
    await profiles.load();
    profiles.showing('default');
    server.on(
      'GET',
      '/api/profiles',
      profileListBody([profileRow(name: 'default')]),
    );
    final seen = <List<String>>[];
    profiles.addListener(
      () => seen.add([for (final p in profiles.profiles) p.name]),
    );

    expect(await profiles.switchTo('work'), isFalse);

    expect(profiles.profiles.map((p) => p.name), ['default']);
    expect(seen, isNotEmpty);
  });
}

/// Captures what `reportBug` hands to the crash reporter, and keeps the
/// default handler in place for anything else.
List<Object> _captureBugs() {
  final reported = <Object>[];
  final previous = FlutterError.onError;
  FlutterError.onError = (FlutterErrorDetails details) {
    reported.add(details.exception);
  };
  addTearDown(() => FlutterError.onError = previous);
  return reported;
}

/// A list read that fails with a bug rather than a request failure.
class _BrokenProfiles extends HermesProfilesRepository {
  _BrokenProfiles(super.api);

  @override
  Future<List<HermesProfile>> list({CancelToken? cancelToken}) =>
      throw StateError('a broken profile list');
}
