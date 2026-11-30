import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/widgets/adaptive_dialog.dart';
import 'package:hermes_app/src/widgets/grouped_list.dart';
import 'package:hermes_app/src/skills/hermes_skills_hub_repository.dart';
import 'package:hermes_app/src/skills/hermes_skills_repository.dart';
import 'package:hermes_app/src/skills/hub_skill_screen.dart';
import 'package:hermes_app/src/skills/skill_detail_screen.dart';
import 'package:hermes_app/src/skills/skills_screen.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';

import 'support/tooltip_finder.dart';
import 'support/fake_hermes_server.dart';
import 'support/test_localizations.dart';

/// The Discover tab, the hub skill page and the job sheet against a fake
/// dashboard, through the real generated client.
/// Advances time in small steps, for screens that never settle because a
/// progress indicator is animating.
Future<void> pumpFor(WidgetTester tester, int milliseconds) async {
  for (var spent = 0; spent < milliseconds; spent += 100) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late FakeHermesServer server;
  var platform = TargetPlatform.android;
  Locale? locale;

  setUp(() {
    platform = TargetPlatform.android;
    locale = null;
    server = FakeHermesServer()
      ..on('GET', '/api/skills', [
        skillRow(name: 'compose', category: 'devops', provenance: 'hub'),
        skillRow(name: 'apple-notes', category: 'apple'),
      ])
      ..on('GET', '/api/skills/content', {
        'name': 'compose',
        'content': '# Compose',
        'path': '/x',
      })
      ..on('GET', '/api/skills/hub/official', {
        'skills': [
          hubSkillRow(
            name: 'web-research',
            identifier: 'official/web/web-research',
            source: 'official',
            trustLevel: 'builtin',
            description: 'Search the web',
            tags: ['search'],
          ),
        ],
      })
      ..on('GET', '/api/skills/hub/sources', {
        'sources': [
          {'id': 'official', 'label': 'Official (Nous)'},
          {'id': 'github', 'label': 'GitHub'},
        ],
        'featured': [
          hubSkillRow(
            name: 'compose',
            identifier: 'github/compose',
            description: 'Compose stacks',
          ),
        ],
        'installed': {
          'github/compose': {'name': 'compose'},
        },
      })
      ..on('GET', '/api/skills/hub/search', {
        'results': [
          hubSkillRow(name: 'web-scraper', description: 'Scrape pages'),
        ],
        'timed_out': ['clawhub'],
        'installed': {},
      })
      ..on('GET', '/api/skills/hub/preview', {
        'name': 'web-scraper',
        'skill_md': '# Web scraper\n\nFetch pages.',
        'files': ['SKILL.md', 'scripts/fetch.sh'],
      })
      ..on('GET', '/api/skills/hub/scan', hubScanBody())
      ..on('POST', '/api/skills/hub/install', {
        'ok': true,
        'pid': 4242,
        'name': 'skills-install-web-scraper',
      })
      ..on(
        'GET',
        '/api/actions/skills-install-web-scraper/status',
        jobStatusBody(lines: ['Installing…', 'Done']),
      );
  });

  Future<void> pumpSkills(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: kTestLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (_, child) => AppThemeScopes(child: child!),
        theme: ThemeData(platform: platform),
        home: SkillsScreen(
          repository: HermesSkillsRepository(server.client().raw),
          hubRepository: HermesSkillsHubRepository(server.client().raw),
          chatProfile: 'work',
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openDiscover(WidgetTester tester) async {
    await pumpSkills(tester);
    await tester.tap(find.text(locale == null ? 'Discover' : 'Entdecken'));
    await tester.pumpAndSettle();
  }

  Future<void> openWebScraper(WidgetTester tester) async {
    await openDiscover(tester);
    await tester.enterText(find.byType(TextField), 'scrape');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    await tester.tap(find.text('web-scraper'));
    await tester.pumpAndSettle();
  }

  group('Discover tab', () {
    testWidgets('has the two tabs, and the hub is not asked until opened', (
      tester,
    ) async {
      await pumpSkills(tester);

      expect(find.text('Installed'), findsOneWidget);
      expect(find.text('Discover'), findsOneWidget);
      expect(server.requestsTo('GET', '/api/skills/hub/official'), isEmpty);

      await tester.tap(find.text('Discover'));
      await tester.pumpAndSettle();

      expect(
        server.requestsTo('GET', '/api/skills/hub/official'),
        hasLength(1),
      );
    });

    testWidgets('lists featured and official skills with trust badges', (
      tester,
    ) async {
      await openDiscover(tester);

      expect(find.text('Featured'), findsOneWidget);
      expect(find.text('Official'), findsOneWidget);
      expect(find.text('web-research'), findsOneWidget);
      expect(find.text('Official · Search the web'), findsOneWidget);
      expect(find.textContaining('Community · '), findsWidgets);
    });

    testWidgets('an installed skill is marked', (tester) async {
      await openDiscover(tester);

      final card = find.byKey(const ValueKey('hub-github/compose'));
      expect(
        find.descendant(of: card, matching: find.text('Installed')),
        findsOneWidget,
      );
    });

    testWidgets('an installed skill is marked in German', (tester) async {
      locale = const Locale('de');
      await openDiscover(tester);

      final card = find.byKey(const ValueKey('hub-github/compose'));
      expect(
        find.descendant(of: card, matching: find.text('Installiert')),
        findsOneWidget,
      );
      expect(find.text('Installed'), findsNothing);
    });

    testWidgets('searching shows results and a timed-out note', (tester) async {
      await openDiscover(tester);

      await tester.enterText(find.byType(TextField), 'scrape');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.text('web-scraper'), findsOneWidget);
      expect(find.text('Featured'), findsNothing);
      expect(find.text('1 source timed out'), findsOneWidget);
      expect(
        server
            .requestsTo('GET', '/api/skills/hub/search')
            .single
            .queryParameters['profile'],
        'work',
      );
    });

    testWidgets('a source chip narrows the featured list', (tester) async {
      await openDiscover(tester);

      await tester.tap(find.byKey(const Key('settings-search-filter')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(
          CheckedPopupMenuItem<VoidCallback>,
          'Official (Nous)',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('web-research'), findsOneWidget);
      expect(find.text('compose'), findsNothing);
    });

    testWidgets('a failing hub offers Retry', (tester) async {
      server.on('GET', '/api/skills/hub/official', {
        'detail': 'x',
      }, status: 502);
      await openDiscover(tester);
      expect(find.text('Could not load the hub'), findsOneWidget);

      server.on('GET', '/api/skills/hub/official', {'skills': []});
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Could not load the hub'), findsNothing);
    });

    testWidgets('an older server is told so', (tester) async {
      server.on('GET', '/api/skills/hub/official', {
        'detail': 'Not Found',
      }, status: 404);
      await openDiscover(tester);

      expect(
        find.text('The connected Hermes does not support the skills hub.'),
        findsOneWidget,
      );
    });

    testWidgets('an installed result opens the installed skill', (
      tester,
    ) async {
      await openDiscover(tester);

      await tester.tap(find.text('compose').first);
      await tester.pumpAndSettle();

      expect(find.byType(SkillDetailScreen), findsOneWidget);
    });
  });

  group('hub skill page', () {
    testWidgets('shows the scan, the files and the SKILL.md', (tester) async {
      server.on(
        'GET',
        '/api/skills/hub/scan',
        hubScanBody(
          policy: 'ask',
          summary: 'A script runs remote code',
          reason: 'Needs confirmation',
          findings: [hubFindingRow()],
          counts: {'critical': 0, 'high': 1, 'medium': 0, 'low': 0},
        ),
      );
      await openWebScraper(tester);

      expect(find.text('Caution: confirmation required'), findsOneWidget);
      expect(find.text('A script runs remote code'), findsOneWidget);
      expect(find.text('1 high'), findsOneWidget);
      expect(
        find.textContaining('Downloads and runs a remote script'),
        findsOneWidget,
      );
      expect(find.text('scripts/fetch.sh:12'), findsOneWidget);
      expect(find.text('scripts/fetch.sh'), findsOneWidget);
      expect(find.textContaining('Fetch pages.'), findsOneWidget);
      expect(
        server.requestsTo('GET', '/api/skills/hub/scan').single.queryParameters,
        {'identifier': 'github/web-scraper', 'profile': 'work'},
      );
    });

    testWidgets('allow: Install starts a job that ends in Done', (
      tester,
    ) async {
      await openWebScraper(tester);
      expect(find.text('Passed'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Install'));
      await tester.pumpAndSettle();

      expect(find.text('Installing web-scraper'), findsOneWidget);
      expect(find.text('Done.'), findsOneWidget);
      expect(find.byKey(const ValueKey('job-log')), findsOneWidget);
      expect(
        jsonBody(server.requestsTo('POST', '/api/skills/hub/install').single),
        {'identifier': 'github/web-scraper', 'profile': 'work'},
      );
    });

    testWidgets('ask: nothing is installed until the user confirms', (
      tester,
    ) async {
      server.on(
        'GET',
        '/api/skills/hub/scan',
        hubScanBody(policy: 'ask', findings: [hubFindingRow()]),
      );
      await openWebScraper(tester);

      await tester.tap(find.text('Install anyway…'));
      await tester.pumpAndSettle();
      expect(find.text('Install web-scraper?'), findsOneWidget);
      expect(
        find.textContaining('Downloads and runs a remote script'),
        findsWidgets,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(server.requestsTo('POST', '/api/skills/hub/install'), isEmpty);

      await tester.tap(find.text('Install anyway…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Install anyway'));
      await tester.pumpAndSettle();

      expect(
        server.requestsTo('POST', '/api/skills/hub/install'),
        hasLength(1),
      );
    });

    testWidgets('the hub skill page is German in every state', (tester) async {
      locale = const Locale('de');
      server.on(
        'GET',
        '/api/skills/hub/scan',
        hubScanBody(policy: 'ask', findings: [hubFindingRow()]),
      );
      await openWebScraper(tester);

      // Mutation: put any of these English texts back on the page.
      for (final text in [
        '2 Dateien',
        'Dateien',
        'Sicherheitsprüfung',
        'Achtung: Bestätigung erforderlich',
        'Trotzdem installieren…',
        'Richtlinie des Servers: nachfragen. Du wirst um Bestätigung gebeten.',
      ]) {
        expect(find.text(text), findsWidgets, reason: text);
      }
      for (final text in [
        '2 files',
        'Files',
        'Security scan',
        'Install anyway…',
        'Server policy: ask. You will be asked to confirm.',
        'Caution: confirmation required',
      ]) {
        expect(find.text(text), findsNothing, reason: text);
      }
    });

    testWidgets('an allowed hub skill is German', (tester) async {
      locale = const Locale('de');
      await openWebScraper(tester);
      expect(find.text('Bestanden'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Installieren'), findsOneWidget);
      expect(find.text('Passed'), findsNothing);
      expect(find.text('Install'), findsNothing);
    });

    testWidgets('a blocked hub skill is German', (tester) async {
      locale = const Locale('de');
      server.on(
        'GET',
        '/api/skills/hub/scan',
        hubScanBody(policy: 'block', reason: 'Credential stealer'),
      );
      await openWebScraper(tester);
      expect(find.text('Blockiert'), findsOneWidget);
      expect(
        find.text('Von der Richtlinie des Servers blockiert.'),
        findsOneWidget,
      );
    });

    testWidgets('a failed hub skill load is German', (tester) async {
      locale = const Locale('de');
      server.on('GET', '/api/skills/hub/scan', {'detail': 'x'}, status: 502);
      server.on('GET', '/api/skills/hub/preview', {'detail': 'x'}, status: 502);
      await openWebScraper(tester);
      expect(
        find.text('Die Sicherheitsprüfung konnte nicht ausgeführt werden.'),
        findsOneWidget,
      );
      expect(find.text('Erneut versuchen'), findsOneWidget);
      expect(
        find.text('Der Inhalt des Skills konnte nicht geladen werden.'),
        findsOneWidget,
      );
    });

    testWidgets('an installed hub skill says Installiert in German', (
      tester,
    ) async {
      locale = const Locale('de');
      server.on('GET', '/api/skills/hub/search', {
        'results': [hubSkillRow(name: 'compose', identifier: 'github/compose')],
        'installed': {'github/compose': {}},
      });
      server.on('GET', '/api/skills', [
        skillRow(name: 'other', provenance: 'hub'),
      ]);
      await openDiscover(tester);
      await tester.enterText(find.byType(TextField), 'compose');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('hub-github/compose')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Installiert'), findsOneWidget);
    });

    testWidgets('the install confirmation is in German', (tester) async {
      locale = const Locale('de');
      server.on(
        'GET',
        '/api/skills/hub/scan',
        hubScanBody(policy: 'ask', findings: [hubFindingRow()]),
      );
      await openWebScraper(tester);

      await tester.tap(find.text('Trotzdem installieren…'));
      await tester.pumpAndSettle();

      expect(find.text('web-scraper installieren?'), findsOneWidget);
      expect(
        find.text('Die Sicherheitsprüfung verlangt deine Bestätigung.'),
        findsOneWidget,
      );
      expect(find.text('Abbrechen'), findsOneWidget);
      expect(find.text('Trotzdem installieren'), findsOneWidget);
    });

    testWidgets(
      'the install confirmation keeps findings start-aligned on iOS',
      (tester) async {
        platform = TargetPlatform.iOS;
        server.on(
          'GET',
          '/api/skills/hub/scan',
          hubScanBody(policy: 'ask', findings: [hubFindingRow()]),
        );
        await openWebScraper(tester);
        await tester.tap(find.text('Install anyway…'));
        await tester.pumpAndSettle();

        final dialog = find.byType(CupertinoAlertDialog);
        expect(dialog, findsOneWidget);
        for (final text in [
          'HIGH  Downloads and runs a remote script',
          'scripts/fetch.sh:12',
        ]) {
          final inDialog = find.descendant(
            of: dialog,
            matching: find.text(text),
          );
          expect(inDialog, findsOneWidget, reason: text);
          final align = DefaultTextStyle.of(tester.element(inDialog)).textAlign;
          expect(align, TextAlign.start, reason: text);
        }
      },
    );

    testWidgets('block: Install is off and the reason is shown', (
      tester,
    ) async {
      server.on(
        'GET',
        '/api/skills/hub/scan',
        hubScanBody(policy: 'block', reason: 'Credential stealer'),
      );
      await openWebScraper(tester);

      expect(find.text('Credential stealer'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Install'))
            .onPressed,
        isNull,
      );
      expect(server.requestsTo('POST', '/api/skills/hub/install'), isEmpty);
    });

    testWidgets('an unknown policy is treated as block', (tester) async {
      server.on('GET', '/api/skills/hub/scan', {
        ...hubScanBody(),
        'policy': 'maybe',
      });
      await openWebScraper(tester);

      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Install'))
            .onPressed,
        isNull,
      );
    });

    testWidgets('a failing scan hides Install and offers Retry', (
      tester,
    ) async {
      server.on('GET', '/api/skills/hub/scan', {'detail': 'x'}, status: 502);
      await openWebScraper(tester);

      expect(find.text('Could not run the security scan.'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Install'))
            .onPressed,
        isNull,
      );

      server.on('GET', '/api/skills/hub/scan', hubScanBody());
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Passed'), findsOneWidget);
    });

    testWidgets('a skill that is already installed says so', (tester) async {
      server.on('GET', '/api/skills/hub/search', {
        'results': [hubSkillRow(name: 'compose', identifier: 'github/compose')],
        'installed': {'github/compose': {}},
      });
      server.on('GET', '/api/skills', [
        skillRow(name: 'other', provenance: 'hub'),
      ]);
      await openDiscover(tester);
      await tester.enterText(find.byType(TextField), 'compose');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('hub-github/compose')));
      await tester.pumpAndSettle();

      expect(find.byType(HubSkillScreen), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Installed'), findsOneWidget);
    });
  });

  group('jobs', () {
    testWidgets('closing the sheet keeps the job going and reports the end', (
      tester,
    ) async {
      server.on(
        'GET',
        '/api/actions/skills-install-web-scraper/status',
        jobStatusBody(running: true, exitCode: null, lines: ['Fetching…']),
      );
      await openWebScraper(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Install'));
      await pumpFor(tester, 800);

      expect(find.text('Run in background'), findsOneWidget);
      await tester.tap(find.text('Run in background'));
      await pumpFor(tester, 800);
      await tester.pageBack();
      await pumpFor(tester, 800);
      expect(find.byKey(const ValueKey('job-bar')), findsOneWidget);

      server.on(
        'GET',
        '/api/actions/skills-install-web-scraper/status',
        jobStatusBody(lines: ['Done']),
      );
      await pumpFor(tester, 2500);
      await pumpFor(tester, 800);

      expect(find.byKey(const ValueKey('job-bar')), findsNothing);
      expect(find.text('Done: Installing web-scraper'), findsOneWidget);
    });

    testWidgets('a failed job says so', (tester) async {
      server.on(
        'GET',
        '/api/actions/skills-install-web-scraper/status',
        jobStatusBody(exitCode: 1, lines: ['boom']),
      );
      await openWebScraper(tester);

      await tester.tap(find.widgetWithText(FilledButton, 'Install'));
      await tester.pumpAndSettle();

      expect(find.text('It failed.'), findsOneWidget);
      expect(find.text('boom'), findsOneWidget);
    });

    testWidgets('an unknown job never claims success', (tester) async {
      server.on('GET', '/api/actions/skills-install-web-scraper/status', {
        'detail': 'Unknown action',
      }, status: 404);
      await openWebScraper(tester);

      await tester.tap(find.widgetWithText(FilledButton, 'Install'));
      await tester.pumpAndSettle();

      expect(find.text('Done.'), findsNothing);
      expect(find.textContaining('could not be confirmed'), findsOneWidget);
    });
  });

  group('German chrome', () {
    setUp(() => locale = const Locale('de'));

    const status = '/api/actions/skills-install-web-scraper/status';

    Future<void> installInBackground(
      WidgetTester tester,
      Map<String, Object?> after, {
      int httpStatus = 200,
    }) async {
      server.on(
        'GET',
        status,
        jobStatusBody(running: true, exitCode: null, lines: ['Fetching…']),
      );
      await openWebScraper(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Installieren'));
      await pumpFor(tester, 800);
      await tester.tap(find.text('Run in background'));
      await pumpFor(tester, 800);
      await tester.tap(find.tooltip('Zurück'));
      await pumpFor(tester, 800);
      server.on('GET', status, after, status: httpStatus);
      await pumpFor(tester, 2500);
      await pumpFor(tester, 800);
    }

    testWidgets('the tabs and the Discover search are in German', (
      tester,
    ) async {
      await openDiscover(tester);

      // The tab, and the installed compose skill's row.
      expect(find.text('Installiert'), findsNWidgets(2));
      expect(find.text('Skills-Hub durchsuchen'), findsOneWidget);

      await tester.tap(find.byKey(const Key('settings-search-filter')));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(CheckedPopupMenuItem<VoidCallback>, 'Alle Quellen'),
        findsOneWidget,
      );
    });

    testWidgets('a job that ended well says Fertig', (tester) async {
      await installInBackground(tester, jobStatusBody(lines: ['Done']));

      expect(find.text('Fertig: Installing web-scraper'), findsOneWidget);
    });

    testWidgets('a job that failed says Fehlgeschlagen', (tester) async {
      await installInBackground(
        tester,
        jobStatusBody(exitCode: 1, lines: ['boom']),
      );

      expect(
        find.text('Fehlgeschlagen: Installing web-scraper'),
        findsOneWidget,
      );
    });

    testWidgets('a job whose end never arrived says Nicht bestätigt', (
      tester,
    ) async {
      await installInBackground(tester, {
        'detail': 'Unknown action',
      }, httpStatus: 404);

      expect(
        find.text('Nicht bestätigt: Installing web-scraper'),
        findsOneWidget,
      );
    });

    testWidgets('the Mac subtitle counts skills in German', (tester) async {
      platform = TargetPlatform.macOS;
      await pumpSkills(tester);
      expect(find.text('work · 2 Skills'), findsOneWidget);

      server.on('GET', '/api/skills', [skillRow(name: 'compose')]);
      await tester.pumpWidget(const SizedBox());
      await pumpSkills(tester);
      expect(find.text('work · 1 Skill'), findsOneWidget);
    });
  });

  group('uninstall and update', () {
    testWidgets('a hub skill can be uninstalled after a confirmation', (
      tester,
    ) async {
      server
        ..on('POST', '/api/skills/hub/uninstall', {'pid': 1, 'name': 'u'})
        ..on('GET', '/api/actions/u/status', jobStatusBody(name: 'u', pid: 1));
      await pumpSkills(tester);
      await tester.tap(find.text('compose'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(GroupedRow, 'Uninstall'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AppDialogAction, 'Uninstall'));
      await tester.pumpAndSettle();

      expect(
        jsonBody(server.requestsTo('POST', '/api/skills/hub/uninstall').single),
        {'name': 'compose', 'profile': 'work'},
      );
    });

    testWidgets('a bundled skill has no Uninstall', (tester) async {
      await pumpSkills(tester);
      await tester.tap(find.text('apple-notes'));
      await tester.pumpAndSettle();

      expect(find.text('Uninstall'), findsNothing);
    });

    testWidgets('Check for updates reads the list; Update all runs the job', (
      tester,
    ) async {
      server
        ..on('GET', '/api/skills/hub/updates', {
          'updates': [
            {
              'name': 'compose',
              'identifier': 'github/compose',
              'source': 'github',
            },
          ],
        })
        ..on('POST', '/api/skills/hub/update', {
          'pid': 2,
          'name': 'skills-update',
        })
        ..on(
          'GET',
          '/api/actions/skills-update/status',
          jobStatusBody(name: 'skills-update', pid: 2),
        );
      await pumpSkills(tester);

      await tester.tap(find.text('Check for updates'));
      await tester.pumpAndSettle();

      expect(
        server
            .requestsTo('GET', '/api/skills/hub/updates')
            .single
            .queryParameters,
        {'profile': 'work'},
      );
      expect(find.text('1 update available'), findsOneWidget);
      expect(server.requestsTo('POST', '/api/skills/hub/update'), isEmpty);

      await tester.tap(find.text('Update all'));
      await tester.pumpAndSettle();

      expect(server.requestsTo('POST', '/api/skills/hub/update'), hasLength(1));
      expect(find.text('Updating hub skills'), findsOneWidget);
    });

    testWidgets('the update action is not shown without hub skills', (
      tester,
    ) async {
      server.on('GET', '/api/skills', [skillRow(name: 'apple-notes')]);
      await pumpSkills(tester);

      expect(find.text('Check for updates'), findsNothing);
    });
  });
}
