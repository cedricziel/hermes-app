import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/profiles/hermes_profiles_repository.dart';
import 'package:hermes_app/src/skills/hermes_skills_repository.dart';
import 'package:hermes_app/src/skills/skills_controller.dart';

import 'support/fake_hermes_server.dart';

void main() {
  late FakeHermesServer server;
  late List<(String, Map<String, Object>)> events;

  SkillsController controller({String? profile = 'work'}) => SkillsController(
    repository: HermesSkillsRepository(server.client().raw),
    profiles: HermesProfilesRepository(server.client().raw),
    chatProfile: profile,
    events: (name, [attributes = const {}]) => events.add((name, attributes)),
  );

  setUp(() {
    server = FakeHermesServer();
    events = [];
    server.on('GET', '/api/skills', [
      skillRow(name: 'zeta', category: 'devops', description: 'Docker stacks'),
      skillRow(name: 'alpha', category: 'devops', enabled: false),
      skillRow(name: 'pr', category: 'github', provenance: 'agent'),
      skillRow(name: 'loose', category: null, provenance: 'hub'),
      skillRow(name: 'apple-notes', category: 'apple'),
    ]);
  });

  group('load', () {
    test('groups by category, sorted, with Other last', () async {
      final c = controller();
      await c.load();

      expect(c.status, SkillsStatus.ready);
      expect(c.groups.map((g) => g.category), [
        'apple',
        'devops',
        'github',
        'Other',
      ]);
      expect(c.groups[1].skills.map((s) => s.name), ['alpha', 'zeta']);
    });

    test('asks for the chat\'s profile', () async {
      await controller().load();

      expect(server.requestsTo('GET', '/api/skills').single.queryParameters, {
        'profile': 'work',
      });
    });

    test('a bug while listing shows failed and reaches the reporter', () async {
      final previous = FlutterError.onError;
      final reported = <FlutterErrorDetails>[];
      FlutterError.onError = reported.add;
      addTearDown(() => FlutterError.onError = previous);
      final c = SkillsController(
        repository: _BrokenList(server.client().raw),
        chatProfile: 'work',
      );

      await c.load();

      expect(c.status, SkillsStatus.failed);
      expect(reported.single.exception, isA<StateError>());
    });

    test('a failure is reported and Retry can recover', () async {
      server.on('GET', '/api/skills', {'detail': 'x'}, status: 500);
      final c = controller();
      await c.load();
      expect(c.status, SkillsStatus.failed);

      server.on('GET', '/api/skills', [skillRow(name: 'a')]);
      await c.load();
      expect(c.status, SkillsStatus.ready);
    });

    test('a 404 means unsupported', () async {
      server.on('GET', '/api/skills', {'detail': 'Not Found'}, status: 404);
      final c = controller();
      await c.load();

      expect(c.status, SkillsStatus.unsupported);
    });

    test('a profile without skills is empty, not failed', () async {
      server.on('GET', '/api/skills', <Object?>[]);
      final c = controller();
      await c.load();

      expect(c.status, SkillsStatus.ready);
      expect(c.hasSkills, isFalse);
    });
  });

  group('search and filter', () {
    late SkillsController c;
    setUp(() async {
      c = controller();
      await c.load();
    });

    test('search matches name, description and category, ignoring case', () {
      c.setQuery('DOCKER');
      expect(c.groups.expand((g) => g.skills).map((s) => s.name), ['zeta']);
      c.setQuery('apple');
      expect(c.groups.expand((g) => g.skills).map((s) => s.name), [
        'apple-notes',
      ]);
    });

    test('empty groups are hidden', () {
      c.setQuery('pr');
      expect(c.groups.map((g) => g.category), ['github']);
    });

    test('filters by source and by state', () {
      c.setFilter(SkillFilter.hub);
      expect(c.groups.expand((g) => g.skills).map((s) => s.name), ['loose']);
      c.setFilter(SkillFilter.agent);
      expect(c.groups.expand((g) => g.skills).map((s) => s.name), ['pr']);
      c.setFilter(SkillFilter.bundled);
      expect(c.groups.expand((g) => g.skills).map((s) => s.name), [
        'apple-notes',
        'alpha',
        'zeta',
      ]);
      c.setFilter(SkillFilter.enabled);
      expect(
        c.groups.expand((g) => g.skills).any((s) => s.name == 'alpha'),
        isFalse,
      );
    });

    test('nothing matching is distinguishable from no skills', () {
      c.setQuery('nope');
      expect(c.groups, isEmpty);
      expect(c.hasSkills, isTrue);
      c.clearFilters();
      expect(c.groups, isNotEmpty);
    });

    test('does not ask the server again', () {
      c.setQuery('x');
      c.setFilter(SkillFilter.hub);
      expect(server.requestsTo('GET', '/api/skills'), hasLength(1));
    });
  });

  group('toggle', () {
    test(
      'switches at once and tells the server, for the selected profile',
      () async {
        final gate = Completer<void>();
        server.onRequest('PUT', '/api/skills/toggle', (_) async {
          await gate.future;
          return (status: 200, body: {'ok': true});
        });
        final c = controller();
        await c.load();

        final done = c.toggle('zeta', false);
        expect(c.skill('zeta')!.enabled, isFalse);
        gate.complete();
        expect(await done, isTrue);

        expect(
          jsonBody(server.requestsTo('PUT', '/api/skills/toggle').single),
          {'name': 'zeta', 'enabled': false, 'profile': 'work'},
        );
      },
    );

    test('goes back when the server refuses', () async {
      server.on('PUT', '/api/skills/toggle', {'detail': 'x'}, status: 500);
      final c = controller();
      await c.load();

      expect(await c.toggle('zeta', false), isFalse);
      expect(c.skill('zeta')!.enabled, isTrue);
    });

    test(
      'a reload during a failing toggle keeps the tap, then rolls back',
      () async {
        final gate = Completer<void>();
        server.onRequest('PUT', '/api/skills/toggle', (_) async {
          await gate.future;
          return (status: 500, body: {'detail': 'x'});
        });
        final c = controller();
        await c.load();

        final done = c.toggle('zeta', false);
        await c.load(quiet: true); // reads the value from before the tap
        expect(c.skill('zeta')!.enabled, isFalse);
        gate.complete();

        expect(await done, isFalse);
        expect(c.skill('zeta')!.enabled, isTrue);
      },
    );

    test(
      'a stale reload does not replace the value a failed tap returns to',
      () async {
        var gets = 0;
        final reload = Completer<void>();
        server.onRequest('GET', '/api/skills', (_) async {
          if (gets++ > 0) await reload.future;
          return (
            status: 200,
            body: [skillRow(name: 'zeta', category: 'devops')],
          );
        });
        final gateB = Completer<void>();
        var puts = 0;
        server.onRequest('PUT', '/api/skills/toggle', (_) async {
          if (puts++ == 0) return (status: 200, body: {'ok': true});
          await gateB.future;
          return (status: 500, body: {'detail': 'x'});
        });
        final c = controller();
        await c.load();

        final stale = c.load(quiet: true);
        final a = c.toggle('zeta', false);
        final b = c.toggle('zeta', true);
        await a;
        reload.complete();
        await stale;
        gateB.complete();

        expect(await b, isFalse);
        expect(c.skill('zeta')!.enabled, isFalse);
      },
    );

    test(
      'switching profile during a tap leaves the new profile alone',
      () async {
        final gate = Completer<void>();
        server.onRequest('PUT', '/api/skills/toggle', (_) async {
          await gate.future;
          return (status: 500, body: {'detail': 'x'});
        });
        final c = controller();
        await c.load();

        final done = c.toggle('zeta', false);
        await c.selectProfile('other');
        gate.complete();

        expect(await done, isFalse);
        expect(c.skill('zeta')!.enabled, isTrue);
      },
    );

    test('a reload during a toggle keeps the tapped value on screen', () async {
      final gate = Completer<void>();
      server.onRequest('PUT', '/api/skills/toggle', (_) async {
        await gate.future;
        return (status: 200, body: {'ok': true});
      });
      final c = controller();
      await c.load();

      final done = c.toggle('zeta', false);
      await c.load(quiet: true);
      expect(c.skill('zeta')!.enabled, isFalse);
      gate.complete();

      expect(await done, isTrue);
      expect(c.skill('zeta')!.enabled, isFalse);
    });

    test('quick taps are sent in order', () async {
      final sent = <bool>[];
      server.onRequest('PUT', '/api/skills/toggle', (r) async {
        sent.add((jsonBody(r)! as Map)['enabled'] as bool);
        return (status: 200, body: {'ok': true});
      });
      final c = controller();
      await c.load();

      final a = c.toggle('zeta', false);
      final b = c.toggle('zeta', true);
      await Future.wait([a, b]);

      expect(sent, [false, true]);
      expect(c.skill('zeta')!.enabled, isTrue);
    });

    void answer(List<bool> accepted) {
      var i = 0;
      server.onRequest('PUT', '/api/skills/toggle', (_) async {
        return accepted[i++]
            ? (status: 200, body: {'ok': true})
            : (status: 500, body: {'detail': 'x'});
      });
    }

    test('quick taps that all fail end on what the server holds', () async {
      answer([false, false]);
      final c = controller();
      await c.load();

      final results = await Future.wait([
        c.toggle('zeta', false),
        c.toggle('zeta', true),
      ]);

      expect(results, [false, false]);
      expect(c.skill('zeta')!.enabled, isTrue);
    });

    test('a failure after an accepted tap goes back to that tap', () async {
      answer([true, false, false]);
      final c = controller();
      await c.load();

      await Future.wait([
        c.toggle('zeta', false),
        c.toggle('zeta', true),
        c.toggle('zeta', false),
      ]);

      expect(c.skill('zeta')!.enabled, isFalse);
    });

    test('an accepted tap after a failure is kept', () async {
      answer([false, true]);
      final c = controller();
      await c.load();

      await Future.wait([c.toggle('zeta', false), c.toggle('zeta', true)]);

      expect(c.skill('zeta')!.enabled, isTrue);
    });

    test('a switch is logged without the skill name', () async {
      server.on('PUT', '/api/skills/toggle', {'ok': true});
      final c = controller();
      await c.load();
      await c.toggle('zeta', false);

      expect(events.single.$1, 'skills.write');
      expect(events.single.$2, {'op': 'toggle', 'result': 'ok'});
    });

    test('a failing event logger does not break the switch', () async {
      server.on('PUT', '/api/skills/toggle', {'ok': true});
      final c = SkillsController(
        repository: HermesSkillsRepository(server.client().raw),
        chatProfile: null,
        events: (_, [ignored = const {}]) => throw StateError('telemetry down'),
      );
      await c.load();

      expect(await c.toggle('zeta', false), isTrue);
    });
  });

  group('lock', () {
    test('moves at once and sends one write for the profile', () async {
      final gate = Completer<void>();
      server.onRequest('PUT', '/api/skills/lock', (_) async {
        await gate.future;
        return (status: 200, body: {'ok': true});
      });
      final c = controller();
      await c.load();

      final done = c.setLocked('zeta', true);
      expect(c.skill('zeta')!.locked, isTrue);
      expect(c.locking, isTrue);
      gate.complete();

      expect((await done).ok, isTrue);
      expect(c.locking, isFalse);
      expect(c.skill('zeta')!.locked, isTrue);
      expect(jsonBody(server.requestsTo('PUT', '/api/skills/lock').single), {
        'name': 'zeta',
        'locked': true,
        'profile': 'work',
      });
    });

    test('a refusal returns the reason and goes back on screen', () async {
      server.on('PUT', '/api/skills/lock', {
        'detail': 'skills/.usage.json is damaged',
      }, status: 500);
      final c = controller();
      await c.load();

      final result = await c.setLocked('zeta', true);

      expect(result.ok, isFalse);
      expect(result.reason, 'skills/.usage.json is damaged');
      expect(c.skill('zeta')!.locked, isFalse);
      expect(events.last.$1, 'skills.write');
      expect(events.last.$2, {'op': 'lock', 'result': 'error'});
    });

    test(
      'a later failure rolls back to the value on screen, not a stale one',
      () async {
        server.on('PUT', '/api/skills/lock', {'ok': true});
        final c = controller();
        await c.load();
        expect((await c.setLocked('zeta', true)).ok, isTrue);

        // Another client unlocked it; the page reads that back.
        server.on('GET', '/api/skills', [
          skillRow(name: 'zeta', category: 'devops'),
        ]);
        await c.load(quiet: true);
        expect(c.skill('zeta')!.locked, isFalse);

        server.on('PUT', '/api/skills/lock', {'detail': 'x'}, status: 500);
        final result = await c.setLocked('zeta', true);

        expect(result.ok, isFalse);
        expect(c.skill('zeta')!.locked, isFalse);
      },
    );

    test('a failed write on one skill still rolls that skill back', () async {
      final gate = Completer<void>();
      final sent = <Object?>[];
      server.onRequest('PUT', '/api/skills/lock', (r) async {
        sent.add((jsonBody(r)! as Map)['name']);
        if (sent.length == 1) await gate.future;
        return (status: 500, body: {'detail': 'x'});
      });
      final c = controller();
      await c.load();

      final first = c.setLocked('zeta', true);
      final second = c.setLocked('alpha', true);
      await pumpEventQueue();
      expect(sent, ['zeta']);

      gate.complete();
      await Future.wait([first, second]);

      expect(sent, ['zeta', 'alpha']);
      expect(c.skill('zeta')!.locked, isFalse);
      expect(c.skill('alpha')!.locked, isFalse);
    });

    test('writes are sent one at a time', () async {
      final gate = Completer<void>();
      final sent = <Object?>[];
      server.onRequest('PUT', '/api/skills/lock', (r) async {
        sent.add((jsonBody(r)! as Map)['name']);
        if (sent.length == 1) await gate.future;
        return (status: 200, body: {'ok': true});
      });
      final c = controller();
      await c.load();

      final first = c.setLocked('zeta', true);
      final second = c.setLocked('alpha', true);
      await pumpEventQueue();
      expect(sent, ['zeta']);

      gate.complete();
      await Future.wait([first, second]);
      expect(sent, ['zeta', 'alpha']);
      expect(c.skill('alpha')!.locked, isTrue);
    });

    test('a reload during the write keeps the tap, then rolls back', () async {
      final gate = Completer<void>();
      server.onRequest('PUT', '/api/skills/lock', (_) async {
        await gate.future;
        return (status: 500, body: {'detail': 'x'});
      });
      final c = controller();
      await c.load();

      final done = c.setLocked('zeta', true);
      await c.load(quiet: true); // reads the value from before the tap
      expect(c.skill('zeta')!.locked, isTrue);
      gate.complete();

      expect((await done).ok, isFalse);
      expect(c.skill('zeta')!.locked, isFalse);
    });

    test(
      'switching profile during the write leaves the new one alone',
      () async {
        final gate = Completer<void>();
        server.onRequest('PUT', '/api/skills/lock', (_) async {
          await gate.future;
          return (status: 500, body: {'detail': 'x'});
        });
        final c = controller();
        await c.load();

        final done = c.setLocked('zeta', true);
        await c.selectProfile('home');
        expect(c.locking, isFalse);
        gate.complete();

        expect((await done).ok, isFalse);
        expect(c.skill('zeta')!.locked, isFalse);
      },
    );

    test(
      'an accepted lock is not undone by a read started before it',
      () async {
        final slow = Completer<FakeResponse>();
        server.onRequest('PUT', '/api/skills/lock', (_) async {
          return (status: 200, body: {'ok': true});
        });
        final c = controller();
        await c.load();

        server.onRequest('GET', '/api/skills', (_) => slow.future);
        final reload = c.load(quiet: true);
        await c.setLocked('zeta', true);
        slow.complete((
          status: 200,
          body: [skillRow(name: 'zeta', category: 'devops')],
        ));
        await reload;

        expect(c.skill('zeta')!.locked, isTrue);
      },
    );

    test(
      'an invalidation read started after the lock shows the server',
      () async {
        server.on('PUT', '/api/skills/lock', {'ok': true});
        final c = controller();
        await c.load();
        await c.setLocked('zeta', true);

        final generation = c.beginInvalidatedRead();
        expect(
          c.applyInvalidated(
            [const HermesSkill(name: 'zeta', category: 'devops')],
            generation: generation,
            profile: 'work',
          ),
          isTrue,
        );

        expect(c.skill('zeta')!.locked, isFalse);
      },
    );

    test(
      'an invalidation read for another profile or generation is dropped',
      () async {
        final c = controller();
        await c.load();

        expect(
          c.applyInvalidated(
            [const HermesSkill(name: 'zeta', category: 'devops')],
            generation: c.generation - 1,
            profile: 'work',
          ),
          isFalse,
        );
        expect(
          c.applyInvalidated(
            [const HermesSkill(name: 'zeta', category: 'devops')],
            generation: c.generation,
            profile: 'home',
          ),
          isFalse,
        );
      },
    );

    test(
      'an older tap that fails does not undo a newer accepted one',
      () async {
        final sent = <bool>[];
        server.onRequest('PUT', '/api/skills/lock', (r) async {
          final locked = (jsonBody(r)! as Map)['locked'] as bool;
          sent.add(locked);
          return locked
              ? (status: 200, body: {'ok': true})
              : (status: 500, body: {'detail': 'x'});
        });
        final c = controller();
        await c.load();

        final first = c.setLocked('zeta', true);
        final second = c.setLocked('zeta', false);
        await Future.wait([first, second]);

        expect(sent, [true, false]);
        expect(c.skill('zeta')!.locked, isTrue);
      },
    );

    test('two failures end on the value the server confirmed', () async {
      server.on('PUT', '/api/skills/lock', {'detail': 'x'}, status: 500);
      final c = controller();
      await c.load();

      final first = c.setLocked('zeta', true);
      final second = c.setLocked('zeta', false);
      await Future.wait([first, second]);

      expect(c.skill('zeta')!.locked, isFalse);
    });

    test('a bare 404 hides the lock switch and rolls the tap back', () async {
      server.on('PUT', '/api/skills/lock', {
        'detail': 'Not Found',
      }, status: 404);
      final c = controller();
      await c.load();
      expect(c.lockSupported, isTrue);

      final result = await c.setLocked('zeta', true);

      expect(result.unsupported, isTrue);
      expect(result.ok, isFalse);
      expect(c.lockSupported, isFalse);
      expect(c.skill('zeta')!.locked, isFalse);
    });
  });

  group('profile', () {
    setUp(() {
      server.on(
        'GET',
        '/api/profiles',
        profileListBody([
          profileRow(name: 'default', isDefault: true),
          profileRow(name: 'work'),
        ]),
      );
      server.on(
        'GET',
        '/api/profiles/active',
        activeProfileBody(active: 'default'),
      );
    });

    test(
      'picking another reloads for it and never switches the active one',
      () async {
        final c = controller();
        await c.load();
        await c.loadProfiles();
        expect(c.availableProfiles.map((p) => p.name), ['default', 'work']);

        await c.selectProfile('default');

        expect(c.profile, 'default');
        expect(server.requestsTo('GET', '/api/skills').last.queryParameters, {
          'profile': 'default',
        });
        expect(server.requestsTo('POST', '/api/profiles/active'), isEmpty);
      },
    );

    test('a failing profile list leaves no picker', () async {
      server.on('GET', '/api/profiles', {'detail': 'x'}, status: 500);
      final c = controller();
      await c.loadProfiles();

      expect(c.availableProfiles, isEmpty);
    });

    test('a stale reply from the previous profile is dropped', () async {
      final slow = Completer<FakeResponse>();
      server.onRequest(
        'GET',
        '/api/skills',
        (_) => slow.future,
        query: {'profile': 'work'},
      );
      server.on(
        'GET',
        '/api/skills',
        [skillRow(name: 'mine')],
        query: {'profile': 'default'},
      );
      final c = controller();
      final first = c.load();
      await c.selectProfile('default');
      slow.complete((status: 200, body: [skillRow(name: 'stale')]));
      await first;

      expect(c.groups.expand((g) => g.skills).map((s) => s.name), ['mine']);
    });
  });

  group('writes', () {
    test('save returns null on success and reloads the list', () async {
      server.on('PUT', '/api/skills/content', {'success': true});
      final c = controller();
      await c.load();

      expect(await c.save('pr', '# x'), isNull);
      expect(server.requestsTo('GET', '/api/skills'), hasLength(2));
    });

    test('save returns the reason on refusal', () async {
      server.on('PUT', '/api/skills/content', {
        'detail': 'Blocked',
      }, status: 400);
      final c = controller();
      await c.load();

      expect(await c.save('pr', '# x'), 'Blocked');
      expect(server.requestsTo('GET', '/api/skills'), hasLength(1));
    });

    test('an unreachable server gives a generic message', () async {
      server.on('POST', '/api/skills', {'detail': 'x'}, status: 500);
      final c = controller();
      await c.load();

      expect(await c.create('new', '# x'), isNotNull);
    });

    test('create sends the category and reloads', () async {
      server.on('POST', '/api/skills', {'success': true});
      final c = controller();
      await c.load();

      expect(await c.create('new', '# x', category: 'ops'), isNull);
      expect(
        (jsonBody(server.requestsTo('POST', '/api/skills').single)!
            as Map)['category'],
        'ops',
      );
    });
  });

  test('a queued toggle goes to the profile it was made for', () async {
    final gate = Completer<FakeResponse>();
    final sent = <Object?>[];
    server.onRequest('PUT', '/api/skills/toggle', (r) {
      sent.add((jsonBody(r)! as Map)['profile']);
      return sent.length == 1 ? gate.future : (status: 200, body: {'ok': true});
    });
    final c = controller();
    await c.load();

    final a = c.toggle('zeta', false);
    final b = c.toggle('zeta', true);
    await c.selectProfile('home');
    gate.complete((status: 200, body: {'ok': true}));
    await Future.wait([a, b]);

    expect(sent, ['work', 'work']);
  });

  test('a stale reload landing after the last tap finished keeps it', () async {
    server.on('PUT', '/api/skills/toggle', {'ok': true});
    final c = controller();
    await c.load();

    final slow = Completer<FakeResponse>();
    server.onRequest('GET', '/api/skills', (_) => slow.future);
    final reload = c.load(quiet: true);
    expect(await c.toggle('zeta', false), isTrue);
    slow.complete((
      status: 200,
      body: [skillRow(name: 'zeta', category: 'devops')],
    ));
    await reload;

    expect(c.skill('zeta')!.enabled, isFalse);
  });

  test(
    'a reload started after the last tap finished shows the server',
    () async {
      server.on('PUT', '/api/skills/toggle', {'ok': true});
      final c = controller();
      await c.load();
      await c.toggle('zeta', false);

      server.on('GET', '/api/skills', [
        skillRow(name: 'zeta', category: 'devops'),
      ]);
      await c.load(quiet: true);

      expect(c.skill('zeta')!.enabled, isTrue);
    },
  );

  test('a tap in a new profile does not wait for the old profile', () async {
    final gate = Completer<FakeResponse>();
    final sent = <Object?>[];
    server.onRequest('PUT', '/api/skills/toggle', (r) {
      sent.add((jsonBody(r)! as Map)['profile']);
      return sent.length == 1 ? gate.future : (status: 200, body: {'ok': true});
    });
    final c = controller();
    await c.load();

    final a = c.toggle('zeta', false);
    await Future<void>.delayed(Duration.zero);
    await c.selectProfile('home');
    final b = c.toggle('zeta', false);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(sent, ['work', 'home']);
    gate.complete((status: 200, body: {'ok': true}));
    await Future.wait([a, b]);
  });

  test('a run of failed taps does not shield a skill from a reload', () async {
    server.on('PUT', '/api/skills/toggle', {'detail': 'x'}, status: 500);
    final c = controller();
    await c.load();

    final slow = Completer<FakeResponse>();
    server.onRequest('GET', '/api/skills', (_) => slow.future);
    final reload = c.load(quiet: true);
    expect(await c.toggle('zeta', false), isFalse);
    expect(c.skill('zeta')!.enabled, isTrue);
    // The failed request may still have reached the server.
    slow.complete((
      status: 200,
      body: [skillRow(name: 'zeta', category: 'devops', enabled: false)],
    ));
    await reload;

    expect(c.skill('zeta')!.enabled, isFalse);
  });

  test('switching away and back keeps taps on a skill in order', () async {
    final gate = Completer<FakeResponse>();
    final sent = <Object?>[];
    server.onRequest('PUT', '/api/skills/toggle', (r) {
      sent.add((jsonBody(r)! as Map)['enabled']);
      return sent.length == 1 ? gate.future : (status: 200, body: {'ok': true});
    });
    final c = controller();
    await c.load();

    final a = c.toggle('zeta', false);
    await c.selectProfile('home');
    await c.selectProfile('work');
    final b = c.toggle('zeta', true);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(sent, [false]);
    gate.complete((status: 200, body: {'ok': true}));
    await Future.wait([a, b]);
    expect(sent, [false, true]);
  });

  test('profiles arriving after dispose do not notify', () async {
    final gate = Completer<FakeResponse>();
    server.onRequest('GET', '/api/profiles', (_) => gate.future);
    final c = controller();
    final done = c.loadProfiles();
    c.dispose();
    gate.complete((
      status: 200,
      body: profileListBody([profileRow(name: 'a')]),
    ));

    await expectLater(done, completes);
  });
}

class _BrokenList extends HermesSkillsRepository {
  _BrokenList(super.api);

  @override
  Future<List<HermesSkill>> list({String? profile}) =>
      Future.error(StateError('bug'));
}
