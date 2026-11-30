import 'dart:async';

import 'package:flutter_otel/flutter_otel.dart' show AppEventLogger;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/skills/hermes_skills_hub_repository.dart';
import 'package:hermes_app/src/skills/hermes_skills_repository.dart';
import 'package:hermes_app/src/skills/skill_job.dart';
import 'package:hermes_app/src/skills/skills_controller.dart';
import 'package:hermes_app/src/skills/skills_hub_controller.dart';

import 'support/fake_hermes_server.dart';

/// Waits, without a fixed delay, until [done] holds.
Future<void> until(bool Function() done) async {
  for (var i = 0; i < 400 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  late FakeHermesServer server;
  late List<(String, Map<String, Object>)> events;
  late SkillsController skills;

  HubScan scanOf(InstallPolicy policy, {String id = 'github/web-scraper'}) =>
      HubScan(identifier: id, policy: policy);

  const scraper = HubSkill(
    name: 'web-scraper',
    identifier: 'github/web-scraper',
    source: 'github',
  );

  SkillsHubController hub({
    Duration debounce = const Duration(milliseconds: 20),
    AppEventLogger? logger,
  }) => SkillsHubController(
    repository: HermesSkillsHubRepository(server.client().raw),
    skills: skills,
    debounce: debounce,
    events:
        logger ??
        (name, [attributes = const {}]) => events.add((name, attributes)),
    newJob: (title, start, status) => SkillJob(
      title: title,
      start: start,
      status: status,
      wait: (_) async {},
    ),
  );

  setUp(() async {
    events = [];
    server = FakeHermesServer()
      ..on('GET', '/api/skills', [skillRow(name: 'local')])
      ..on('GET', '/api/skills/hub/official', {
        'skills': [
          hubSkillRow(
            name: 'web-research',
            identifier: 'official/web/web-research',
            source: 'official',
          ),
          hubSkillRow(name: 'k8s-debug', identifier: 'github/k8s-debug'),
        ],
      })
      ..on('GET', '/api/skills/hub/sources', {
        'sources': [
          {'id': 'official', 'label': 'Official (Nous)'},
          {'id': 'github', 'label': 'GitHub'},
        ],
        'featured': [
          hubSkillRow(name: 'k8s-debug', identifier: 'github/k8s-debug'),
        ],
        'installed': {},
      })
      ..on('GET', '/api/skills/hub/search', {
        'results': [hubSkillRow(name: 'web-scraper')],
        'timed_out': ['clawhub'],
        'installed': {},
      });
    skills = SkillsController(
      repository: HermesSkillsRepository(server.client().raw),
      chatProfile: 'work',
    );
    await skills.load();
  });

  group('discover', () {
    test(
      'shows featured skills, then the rest of the official catalog',
      () async {
        final c = hub();
        await c.load();

        expect(c.status, HubStatus.ready);
        expect(c.featured.map((s) => s.name), ['k8s-debug']);
        expect(c.official.map((s) => s.name), ['web-research']);
        expect(c.sources.map((s) => s.id), ['official', 'github']);
      },
    );

    test('a source chip narrows the list without another request', () async {
      final c = hub();
      await c.load();
      c.setSource('official');

      expect(c.featured, isEmpty);
      expect(c.official.map((s) => s.name), ['web-research']);
      expect(
        server.requestsTo('GET', '/api/skills/hub/official'),
        hasLength(1),
      );
    });

    test('a failing catalog is reported and Retry can recover', () async {
      server.on('GET', '/api/skills/hub/official', {
        'detail': 'x',
      }, status: 502);
      final c = hub();
      await c.load();
      expect(c.status, HubStatus.failed);

      server.on('GET', '/api/skills/hub/official', {'skills': []});
      await c.load();
      expect(c.status, HubStatus.ready);
    });

    test('typing and clearing a query while it loads still loads', () async {
      final gate = Completer<void>();
      server.onRequest('GET', '/api/skills/hub/official', (_) async {
        await gate.future;
        return (
          status: 200,
          body: {
            'skills': [hubSkillRow(name: 'web-research', source: 'official')],
          },
        );
      });
      final c = hub();
      final loading = c.load();
      c.setQuery('scr');
      c.setQuery('');
      gate.complete();
      await loading;

      expect(c.status, HubStatus.ready);
      expect(c.official.map((s) => s.name), ['web-research']);
    });

    test('a server without the hub is told so', () async {
      server = FakeHermesServer();
      final c = SkillsHubController(
        repository: HermesSkillsHubRepository(server.client().raw),
        skills: skills,
      );
      await c.load();

      expect(c.status, HubStatus.unsupported);
    });
  });

  group('search', () {
    test('waits for a pause and searches once, for the profile', () async {
      final c = hub();
      await c.load();

      c.setQuery('s');
      c.setQuery('sc');
      c.setQuery('scrape');
      await until(() => c.results.isNotEmpty);

      final requests = server.requestsTo('GET', '/api/skills/hub/search');
      expect(requests, hasLength(1));
      expect(requests.single.queryParameters['q'], 'scrape');
      expect(requests.single.queryParameters['profile'], 'work');
      expect(c.results.map((s) => s.name), ['web-scraper']);
      expect(c.timedOut, ['clawhub']);
      expect(c.featured, isEmpty);
    });

    test('a slow reply for old text does not replace a newer one', () async {
      final slow = Completer<FakeResponse>();
      server.onRequest(
        'GET',
        '/api/skills/hub/search',
        (_) => slow.future,
        query: {'q': 'old'},
      );
      server.on(
        'GET',
        '/api/skills/hub/search',
        {
          'results': [hubSkillRow(name: 'new-one')],
        },
        query: {'q': 'new'},
      );
      final c = hub(debounce: Duration.zero);
      await c.load();

      c.setQuery('old');
      await until(
        () => server.requestsTo('GET', '/api/skills/hub/search').isNotEmpty,
      );
      c.setQuery('new');
      await until(
        () => server.requestsTo('GET', '/api/skills/hub/search').length == 2,
      );
      slow.complete((
        status: 200,
        body: {
          'results': [hubSkillRow(name: 'stale')],
        },
      ));
      await until(() => c.results.isNotEmpty && !c.searching);

      expect(c.results.map((s) => s.name), ['new-one']);
    });

    test('a reset during a search does not leave it searching', () async {
      final gate = Completer<FakeResponse>();
      server.onRequest('GET', '/api/skills/hub/search', (_) => gate.future);
      final c = hub(debounce: Duration.zero);
      await c.load();
      c.setQuery('scrape');
      await until(
        () => server.requestsTo('GET', '/api/skills/hub/search').isNotEmpty,
      );
      expect(c.searching, isTrue);

      server.on('GET', '/api/skills/hub/official', {
        'detail': 'x',
      }, status: 502);
      await c.reset();
      gate.complete((status: 200, body: {'results': []}));
      await pumpEventQueue();

      expect(c.status, HubStatus.failed);
      expect(c.searching, isFalse);
    });

    test('clearing the text goes back to the featured list', () async {
      final c = hub();
      await c.load();
      c.setQuery('scrape');
      await until(() => c.results.isNotEmpty);

      c.setQuery('');

      expect(c.isSearch, isFalse);
      expect(c.results, isEmpty);
      expect(c.featured, isNotEmpty);
    });

    test('a failing search is reported and can be retried', () async {
      server.on('GET', '/api/skills/hub/search', {'detail': 'x'}, status: 502);
      final c = hub(debounce: Duration.zero);
      await c.load();
      c.setQuery('x');
      await until(() => c.searchFailed);
      expect(c.searchFailed, isTrue);

      server.on('GET', '/api/skills/hub/search', {'results': []});
      await c.retrySearch();
      expect(c.searchFailed, isFalse);
    });

    test('a source chip searches that source', () async {
      final c = hub(debounce: Duration.zero);
      await c.load();
      c.setQuery('x');
      await until(() => !c.searching);

      c.setSource('github');
      await until(
        () => server.requestsTo('GET', '/api/skills/hub/search').length == 2,
      );

      expect(
        server
            .requestsTo('GET', '/api/skills/hub/search')
            .last
            .queryParameters['source'],
        'github',
      );
    });
  });

  group('the install gate', () {
    test('permits only a scan of that skill that allows it', () {
      bool ok(
        HubScan? scan, {
        bool confirmed = false,
        String id = 'github/web-scraper',
      }) => SkillsHubController.permits(scan, id, confirmed: confirmed);

      expect(ok(null), isFalse);
      expect(ok(scanOf(InstallPolicy.allow)), isTrue);
      expect(ok(scanOf(InstallPolicy.allow, id: 'github/other')), isFalse);
      expect(ok(scanOf(InstallPolicy.ask)), isFalse);
      expect(ok(scanOf(InstallPolicy.ask), confirmed: true), isTrue);
      expect(ok(scanOf(InstallPolicy.block), confirmed: true), isFalse);
    });

    test('a refused install sends nothing', () async {
      final c = hub();
      await c.load();

      expect(c.install(scraper, null), isNull);
      expect(c.install(scraper, scanOf(InstallPolicy.ask)), isNull);
      expect(
        c.install(scraper, scanOf(InstallPolicy.block), confirmed: true),
        isNull,
      );
      expect(server.requestsTo('POST', '/api/skills/hub/install'), isEmpty);
    });
  });

  group('updates', () {
    test(
      'a check reads the list once for the profile and logs only buckets',
      () async {
        server.on('GET', '/api/skills/hub/updates', {
          'updates': [
            {
              'name': 'compose',
              'identifier': 'github/compose',
              'source': 'github',
            },
            {'name': 'web-scraper'},
          ],
        });
        final c = hub();
        await c.load();

        await c.checkForUpdates();

        expect(c.updates.map((u) => u.name), ['compose', 'web-scraper']);
        expect(c.updatesChecked, isTrue);
        expect(c.updatesFailed, isFalse);
        expect(
          server
              .requestsTo('GET', '/api/skills/hub/updates')
              .single
              .queryParameters,
          {'profile': 'work'},
        );
        expect(events.last.$1, 'skills.job');
        expect(events.last.$2, {'op': 'check_updates', 'result': 'found'});
        final text = events.last.$2.values.join(' ');
        for (final part in ['compose', 'github', 'web-scraper']) {
          expect(text, isNot(contains(part)));
        }
      },
    );

    test('an empty answer is up to date', () async {
      server.on('GET', '/api/skills/hub/updates', {'updates': []});
      final c = hub();
      await c.load();

      await c.checkForUpdates();

      expect(c.updates, isEmpty);
      expect(c.updatesChecked, isTrue);
      expect(events.last.$2, {'op': 'check_updates', 'result': 'none'});
    });

    test('a failure keeps the earlier list and can be retried', () async {
      server.on('GET', '/api/skills/hub/updates', {
        'updates': [
          {'name': 'compose', 'source': 'github'},
        ],
      });
      final c = hub();
      await c.load();
      await c.checkForUpdates();

      server.on('GET', '/api/skills/hub/updates', {'detail': 'x'}, status: 502);
      await c.checkForUpdates();

      expect(c.updatesFailed, isTrue);
      expect(c.updates.map((u) => u.name), ['compose']);
      expect(events.last.$2, {'op': 'check_updates', 'result': 'failed'});

      server.on('GET', '/api/skills/hub/updates', {'updates': []});
      await c.checkForUpdates();
      expect(c.updatesFailed, isFalse);
      expect(c.updates, isEmpty);
    });

    test('an older server has no check, and says so once', () async {
      server.on('GET', '/api/skills/hub/updates', {
        'detail': 'Not Found',
      }, status: 404);
      final c = hub();
      await c.load();

      await c.checkForUpdates();

      expect(c.updatesSupported, isFalse);
      expect(c.updates, isEmpty);
      expect(c.updatesFailed, isFalse);
      expect(events.last.$2, {'op': 'check_updates', 'result': 'unsupported'});

      await c.checkForUpdates();
      expect(server.requestsTo('GET', '/api/skills/hub/updates'), hasLength(1));
    });

    test('one check at a time', () async {
      final gate = Completer<FakeResponse>();
      server.onRequest('GET', '/api/skills/hub/updates', (_) => gate.future);
      final c = hub();
      await c.load();

      final first = c.checkForUpdates();
      await pumpEventQueue();
      expect(c.checkingUpdates, isTrue);
      await c.checkForUpdates();
      expect(server.requestsTo('GET', '/api/skills/hub/updates'), hasLength(1));

      gate.complete((status: 200, body: {'updates': []}));
      await first;
      expect(c.checkingUpdates, isFalse);
    });

    test('a check in flight when the profile changes is dropped', () async {
      final gate = Completer<FakeResponse>();
      server.onRequest(
        'GET',
        '/api/skills/hub/updates',
        (_) => gate.future,
        query: {'profile': 'work'},
      );
      final c = hub();
      await c.load();

      final check = c.checkForUpdates();
      await pumpEventQueue();
      await c.reset();
      gate.complete((
        status: 200,
        body: {
          'updates': [
            {'name': 'stale'},
          ],
        },
      ));
      await check;

      expect(c.updates, isEmpty);
      expect(c.checkingUpdates, isFalse);
    });

    test(
      'a stale 404 after the profile changes does not hide the check',
      () async {
        final gate = Completer<FakeResponse>();
        server.onRequest(
          'GET',
          '/api/skills/hub/updates',
          (_) => gate.future,
          query: {'profile': 'work'},
        );
        final c = hub();
        await c.load();

        final check = c.checkForUpdates();
        await pumpEventQueue();
        await c.reset();
        gate.complete((status: 404, body: {'detail': 'Not Found'}));
        await check;

        expect(c.updatesSupported, isTrue);
        expect(c.checkingUpdates, isFalse);
      },
    );

    test(
      'a stale 502 after the profile changes does not mark a failure',
      () async {
        final gate = Completer<FakeResponse>();
        server.onRequest(
          'GET',
          '/api/skills/hub/updates',
          (_) => gate.future,
          query: {'profile': 'work'},
        );
        final c = hub();
        await c.load();

        final check = c.checkForUpdates();
        await pumpEventQueue();
        await c.reset();
        gate.complete((status: 502, body: {'detail': 'x'}));
        await check;

        expect(c.updatesFailed, isFalse);
        expect(c.checkingUpdates, isFalse);
      },
    );

    test('a successful update job clears the list and reloads', () async {
      server
        ..on('GET', '/api/skills', [
          skillRow(name: 'compose', provenance: 'hub'),
        ])
        ..on('GET', '/api/skills/hub/updates', {
          'updates': [
            {'name': 'compose', 'source': 'github'},
          ],
        })
        ..on('POST', '/api/skills/hub/update', {'pid': 2, 'name': 'up'})
        ..on(
          'GET',
          '/api/actions/up/status',
          jobStatusBody(name: 'up', pid: 2),
        );
      final c = hub();
      await c.load();
      await c.checkForUpdates();
      expect(c.updates, hasLength(1));

      c.update();
      await until(() => c.job?.state == JobState.succeeded && !c.busy);
      await until(() => server.requestsTo('GET', '/api/skills').length >= 2);

      expect(c.updates, isEmpty);
      expect(c.updatesChecked, isTrue);
      expect(server.requestsTo('GET', '/api/skills'), hasLength(2));
    });

    test('a failed update keeps the list', () async {
      server
        ..on('GET', '/api/skills/hub/updates', {
          'updates': [
            {'name': 'compose', 'source': 'github'},
          ],
        })
        ..on('POST', '/api/skills/hub/update', {'pid': 2, 'name': 'up'})
        ..on(
          'GET',
          '/api/actions/up/status',
          jobStatusBody(name: 'up', pid: 2, exitCode: 1),
        );
      final c = hub();
      await c.load();
      await c.checkForUpdates();

      c.update();
      await until(() => c.job?.state == JobState.failed && !c.busy);

      expect(c.updates, hasLength(1));
    });
  });

  group('jobs', () {
    void jobRoutes({int exitCode = 0}) {
      server
        ..on('POST', '/api/skills/hub/install', {
          'ok': true,
          'pid': 4242,
          'name': 'skills-install-web-scraper',
        })
        ..on(
          'GET',
          '/api/actions/skills-install-web-scraper/status',
          jobStatusBody(exitCode: exitCode, lines: ['done']),
        );
    }

    test('the job outcome is logged without an identifier or name', () async {
      jobRoutes();
      final c = hub();
      await c.load();

      c.install(scraper, scanOf(InstallPolicy.allow));
      await until(
        () => server.requestsTo('GET', '/api/skills/hub/official').length == 2,
      );

      expect(events.single.$1, 'skills.job');
      expect(events.single.$2, {
        'op': 'install',
        'source': 'github',
        'trust_level': 'community',
        'policy': 'allow',
        'result': 'ok',
      });
      expect(server.requestsTo('GET', '/api/skills'), hasLength(2));
      expect(
        server.requestsTo('GET', '/api/skills/hub/official'),
        hasLength(2),
      );
    });

    test('an unknown source or trust level is logged as other', () async {
      jobRoutes();
      final c = hub();
      await c.load();

      c.install(
        const HubSkill(
          name: 'web-scraper',
          identifier: 'github/web-scraper',
          source: 'https://example.com/me/repo',
          trustLevel: 'owner/repo',
        ),
        scanOf(InstallPolicy.allow),
      );
      await until(() => events.isNotEmpty);

      expect(events.single.$2['source'], 'other');
      expect(events.single.$2['trust_level'], 'other');
      final text = events.single.$2.values.join(' ');
      for (final part in ['example', 'me/repo', 'owner', 'https']) {
        expect(text, isNot(contains(part)));
      }
    });

    test('a failed job is logged as failed and still refreshes', () async {
      jobRoutes(exitCode: 1);
      final c = hub();
      await c.load();

      c.install(scraper, scanOf(InstallPolicy.allow));
      await until(() => server.requestsTo('GET', '/api/skills').length == 2);

      expect(c.job!.state, JobState.failed);
      expect(events.single.$2['result'], 'failed');
      expect(server.requestsTo('GET', '/api/skills'), hasLength(2));
    });

    test('one job at a time', () async {
      final gate = Completer<FakeResponse>();
      server
        ..on('POST', '/api/skills/hub/install', {'pid': 1, 'name': 'j'})
        ..onRequest('GET', '/api/actions/j/status', (_) => gate.future);
      final c = hub();
      await c.load();

      c.install(scraper, scanOf(InstallPolicy.allow));
      await until(
        () => server.requestsTo('GET', '/api/actions/j/status').isNotEmpty,
      );

      expect(c.busy, isTrue);
      expect(c.install(scraper, scanOf(InstallPolicy.allow)), isNull);
      expect(c.uninstall('web-scraper'), isNull);
      expect(c.update(), isNull);
      gate.complete((status: 200, body: jobStatusBody(name: 'j', pid: 1)));
      await until(() => !c.busy);
      expect(c.busy, isFalse);
    });

    test('uninstall and update start jobs for the profile', () async {
      server
        ..on('POST', '/api/skills/hub/uninstall', {'pid': 1, 'name': 'u'})
        ..on('POST', '/api/skills/hub/update', {'pid': 2, 'name': 'up'})
        ..on('GET', '/api/actions/u/status', jobStatusBody(name: 'u', pid: 1))
        ..on(
          'GET',
          '/api/actions/up/status',
          jobStatusBody(name: 'up', pid: 2),
        );
      final c = hub();
      await c.load();

      c.uninstall('web-scraper');
      await until(() => events.length == 1);
      c.update();
      await until(() => events.length == 2);

      expect(
        jsonBody(server.requestsTo('POST', '/api/skills/hub/uninstall').single),
        {'name': 'web-scraper', 'profile': 'work'},
      );
      expect(server.requestsTo('POST', '/api/skills/hub/update'), hasLength(1));
      expect(events.map((e) => e.$2['op']), ['uninstall', 'update']);
    });

    test('a failing event logger does not break the job', () async {
      jobRoutes();
      final c = hub(
        logger: (_, [ignored = const {}]) => throw StateError('down'),
      );
      await c.load();

      c.install(scraper, scanOf(InstallPolicy.allow));
      await until(
        () => !c.busy && server.requestsTo('GET', '/api/skills').length == 2,
      );

      expect(c.job!.state, JobState.succeeded);
    });
  });

  test('a job still running when the screen closes stops quietly', () async {
    final gate = Completer<FakeResponse>();
    server
      ..on('POST', '/api/skills/hub/install', {'pid': 1, 'name': 'j'})
      ..onRequest('GET', '/api/actions/j/status', (_) => gate.future);
    final c = hub();
    await c.load();

    c.install(scraper, scanOf(InstallPolicy.allow));
    await until(
      () => server.requestsTo('GET', '/api/actions/j/status').isNotEmpty,
    );
    final skillsLoads = server.requestsTo('GET', '/api/skills').length;
    c.dispose();
    skills.dispose();
    gate.complete((status: 200, body: jobStatusBody(name: 'j', pid: 1)));
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(server.requestsTo('GET', '/api/actions/j/status'), hasLength(1));
    expect(server.requestsTo('GET', '/api/skills'), hasLength(skillsLoads));
  });
}
