import 'package:material_ui/material_ui.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/profiles/hermes_profiles_repository.dart';
import 'package:hermes_app/src/skills/hermes_skills_hub_repository.dart';
import 'package:hermes_app/src/skills/hermes_skills_repository.dart';
import 'package:hermes_app/src/skills/skill_detail_screen.dart';
import 'package:hermes_app/src/command_palette/palette_sources.dart';
import 'package:hermes_app/src/skills/skills_controller.dart';
import 'package:hermes_app/src/skills/skills_screen.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';
import 'package:hermes_app/src/widgets/adaptive_popup_menu_button.dart';

import 'support/fake_hermes_server.dart';
import 'support/test_localizations.dart';
import 'support/tooltip_finder.dart';

/// The Skills pages against a fake dashboard, through the real generated
/// client.
void main() {
  late FakeHermesServer server;

  setUp(() {
    server = FakeHermesServer()
      ..on('GET', '/api/skills', [
        skillRow(
          name: 'apple-notes',
          description: 'Read Apple Notes',
          category: 'apple',
          usage: 14,
        ),
        skillRow(
          name: 'pr-review',
          description: 'Review a PR',
          category: 'github',
          provenance: 'agent',
        ),
        skillRow(
          name: 'compose',
          description: 'Compose stacks',
          category: 'devops',
          provenance: 'hub',
          enabled: false,
        ),
      ])
      ..on('GET', '/api/skills/content', {
        'name': 'pr-review',
        'content': '---\nname: pr-review\n---\n\n# Review PRs\n\nBe kind.',
        'path': '/x',
      })
      ..on('PUT', '/api/skills/toggle', {'ok': true})
      ..on('PUT', '/api/skills/lock', {'ok': true})
      ..on('PUT', '/api/skills/content', {'success': true})
      ..on('POST', '/api/skills', {'success': true})
      ..on('GET', '/api/skills/hub/updates', {
        'updates': [
          {
            'name': 'compose',
            'identifier': 'github/compose',
            'source': 'github',
          },
        ],
      })
      ..on('POST', '/api/skills/hub/update', {'pid': 2, 'name': 'up'})
      ..on(
        'GET',
        '/api/actions/up/status',
        jobStatusBody(name: 'up', pid: 2, exitCode: 1),
      )
      ..on(
        'GET',
        '/api/profiles',
        profileListBody([
          profileRow(name: 'default', isDefault: true),
          profileRow(name: 'work'),
        ]),
      )
      ..on('GET', '/api/profiles/active', activeProfileBody(active: 'default'));
  });

  Future<void> pumpSkills(
    WidgetTester tester, {
    String? chatProfile = 'default',
    bool withProfiles = true,
    bool withHub = false,
    ValueChanged<String?>? onPopped,
    Locale? locale,
    PaletteSources? paletteSources,
  }) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      PaletteSourceScope(
        sources: paletteSources ?? PaletteSources(),
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: kTestLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (_, child) => AppThemeScopes(child: child!),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  final draft = await Navigator.of(context).push<String>(
                    MaterialPageRoute(
                      builder: (_) => SkillsScreen(
                        repository: HermesSkillsRepository(server.client().raw),
                        hubRepository: withHub
                            ? HermesSkillsHubRepository(server.client().raw)
                            : null,
                        profiles: withProfiles
                            ? HermesProfilesRepository(server.client().raw)
                            : null,
                        chatProfile: chatProfile,
                      ),
                    ),
                  );
                  onPopped?.call(draft);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  group('installed list', () {
    testWidgets('the palette source lists every skill the screen holds', (
      tester,
    ) async {
      final sources = PaletteSources();
      addTearDown(sources.dispose);
      await pumpSkills(tester, paletteSources: sources);

      await tester.enterText(find.byType(TextField), 'review');
      await tester.pump();
      expect(find.text('apple-notes'), findsNothing);

      final source = sources.sources.single;
      expect(source.search('review'), hasLength(greaterThanOrEqualTo(3)));
    });

    testWidgets('lists skills grouped, with source badge and usage', (
      tester,
    ) async {
      await pumpSkills(tester);

      expect(find.text('Apple'), findsOneWidget);
      expect(find.text('DevOps'), findsOneWidget);
      expect(find.text('GitHub'), findsOneWidget);
      expect(find.text('apple-notes'), findsOneWidget);
      expect(find.textContaining(' · Bundled'), findsWidgets);
      expect(find.textContaining(' · Hub'), findsWidgets);
      expect(find.textContaining(' · Agent'), findsWidgets);
      expect(find.textContaining('used 14 times'), findsOneWidget);
    });

    testWidgets('a disabled skill is still readable', (tester) async {
      await pumpSkills(tester);

      final color = tester
          .widget<Text>(find.textContaining('Compose stacks'))
          .style!
          .color!;
      final surface = Theme.of(
        tester.element(find.textContaining('Compose stacks')),
      ).colorScheme.surface;
      final blended = Color.alphaBlend(color, surface);
      final lighter = blended.computeLuminance() > surface.computeLuminance()
          ? blended
          : surface;
      final darker = lighter == blended ? surface : blended;
      final contrast =
          (lighter.computeLuminance() + 0.05) /
          (darker.computeLuminance() + 0.05);

      expect(contrast, greaterThanOrEqualTo(4.5));

      // Drawn like an enabled skill, not dimmed.
      Color? colorOf(String text) =>
          tester.widget<Text>(find.textContaining(text)).style?.color;
      expect(colorOf('Compose stacks'), colorOf('Review a PR'));
      expect(colorOf('compose'), colorOf('pr-review'));
      expect(
        tester
            .widgetList<Opacity>(
              find.ancestor(
                of: find.textContaining('Compose stacks'),
                matching: find.byType(Opacity),
              ),
            )
            .where((o) => o.opacity < 1),
        isEmpty,
      );
    });

    testWidgets('a disabled skill has its switch off', (tester) async {
      await pumpSkills(tester);

      final tile = find.byKey(const ValueKey('skill-compose'));
      expect(
        tester
            .widget<Switch>(
              find.descendant(of: tile, matching: find.byType(Switch)),
            )
            .value,
        isFalse,
      );
    });

    testWidgets('a failing load offers Retry', (tester) async {
      server.on('GET', '/api/skills', {'detail': 'x'}, status: 500);
      await pumpSkills(tester);
      expect(find.text('Could not load skills'), findsOneWidget);

      server.on('GET', '/api/skills', [skillRow(name: 'back')]);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('back'), findsOneWidget);
    });

    testWidgets('an older server is told so, without Retry', (tester) async {
      server.on('GET', '/api/skills', {'detail': 'Not Found'}, status: 404);
      await pumpSkills(tester);

      expect(
        find.text('The connected Hermes does not support skills.'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('a profile without skills says so', (tester) async {
      server.on('GET', '/api/skills', <Object?>[]);
      await pumpSkills(tester);

      expect(find.text('This profile has no skills yet.'), findsOneWidget);
    });

    testWidgets('search narrows the list and can be cleared', (tester) async {
      await pumpSkills(tester);

      await tester.enterText(find.byType(TextField), 'review');
      await tester.pump();
      expect(find.text('pr-review'), findsOneWidget);
      expect(find.text('apple-notes'), findsNothing);
      expect(find.text('Apple'), findsNothing);

      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pump();
      expect(find.text('No skills match.'), findsOneWidget);

      await tester.tap(find.text('Clear filters'));
      await tester.pump();
      expect(find.text('apple-notes'), findsOneWidget);
    });

    testWidgets('a source filter narrows the list', (tester) async {
      await pumpSkills(tester);

      await tester.tap(find.byKey(const Key('settings-search-filter')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<VoidCallback>, 'Hub'),
      );
      await tester.pumpAndSettle();

      expect(find.text('compose'), findsOneWidget);
      expect(find.text('apple-notes'), findsNothing);
    });
  });

  group('toggling', () {
    testWidgets('sends the change for the chat\'s profile', (tester) async {
      await pumpSkills(tester, chatProfile: 'work');

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('skill-apple-notes')),
          matching: find.byType(Switch),
        ),
      );
      await tester.pumpAndSettle();

      expect(jsonBody(server.requestsTo('PUT', '/api/skills/toggle').single), {
        'name': 'apple-notes',
        'enabled': false,
        'profile': 'work',
      });
    });

    testWidgets('a refusal puts the switch back and says so', (tester) async {
      server.on('PUT', '/api/skills/toggle', {'detail': 'x'}, status: 500);
      await pumpSkills(tester);

      final switchFinder = find.descendant(
        of: find.byKey(const ValueKey('skill-apple-notes')),
        matching: find.byType(Switch),
      );
      await tester.tap(switchFinder);
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(switchFinder).value, isTrue);
      expect(find.text('Could not change apple-notes'), findsOneWidget);
    });
  });

  group('hub updates', () {
    Future<void> openUpdates(WidgetTester tester) async {
      await pumpSkills(tester, withHub: true);
      final row = find.text('Check for updates');
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
    }

    testWidgets('checks the hub and lists what is behind', (tester) async {
      await openUpdates(tester);

      await tester.tap(find.text('Check for updates'));
      await tester.pumpAndSettle();

      expect(
        server
            .requestsTo('GET', '/api/skills/hub/updates')
            .single
            .queryParameters,
        {'profile': 'default'},
      );
      expect(find.text('1 update available'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('skill-update-compose')),
        findsOneWidget,
      );
      expect(find.text('From github'), findsOneWidget);
      expect(find.text('Update all'), findsOneWidget);
    });

    testWidgets('a check in flight says so', (tester) async {
      final gate = Completer<FakeResponse>();
      server.onRequest('GET', '/api/skills/hub/updates', (_) => gate.future);
      await openUpdates(tester);

      await tester.tap(find.text('Check for updates'));
      await tester.pump();

      expect(find.text('Checking for updates…'), findsOneWidget);
      gate.complete((status: 200, body: {'updates': []}));
      await tester.pumpAndSettle();
      expect(find.text('Up to date'), findsOneWidget);
      expect(find.text('Check again'), findsOneWidget);
    });

    testWidgets('Update all starts the job for the profile', (tester) async {
      await openUpdates(tester);
      await tester.tap(find.text('Check for updates'));
      await tester.pumpAndSettle();

      final update = find.text('Update all');
      await tester.ensureVisible(update);
      await tester.tap(update);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        jsonBody(server.requestsTo('POST', '/api/skills/hub/update').single),
        {'profile': 'default'},
      );
    });

    testWidgets('a failed check offers Retry', (tester) async {
      server.on('GET', '/api/skills/hub/updates', {'detail': 'x'}, status: 502);
      await openUpdates(tester);

      await tester.tap(find.text('Check for updates'));
      await tester.pumpAndSettle();

      expect(find.text('Could not check for updates'), findsOneWidget);
    });

    Future<void> switchTo(WidgetTester tester, String from, String to) async {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text(from));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, to));
      await tester.pumpAndSettle();
    }

    testWidgets('a profile switch drops the previous update rows', (
      tester,
    ) async {
      await pumpSkills(tester, withHub: true);
      tester.view.physicalSize = const Size(800, 3000);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check for updates'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('skill-update-compose')),
        findsOneWidget,
      );

      await switchTo(tester, 'default', 'work');

      expect(find.byKey(const ValueKey('skill-update-compose')), findsNothing);
      expect(find.text('1 update available'), findsNothing);
      expect(find.text('Check for updates'), findsOneWidget);
    });

    testWidgets('re-picking the same profile keeps the check', (tester) async {
      await pumpSkills(tester, withHub: true);
      tester.view.physicalSize = const Size(800, 3000);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check for updates'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('skill-update-compose')),
        findsOneWidget,
      );

      await switchTo(tester, 'default', 'default');
      // A later rebuild must not reveal state the no-op cleared.
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('skill-apple-notes')),
          matching: find.byType(Switch),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('skill-update-compose')),
        findsOneWidget,
      );
      expect(find.text('1 update available'), findsOneWidget);
    });

    testWidgets('a check in flight is dropped by a profile switch', (
      tester,
    ) async {
      final gate = Completer<FakeResponse>();
      server.onRequest('GET', '/api/skills/hub/updates', (_) => gate.future);
      await pumpSkills(tester, withHub: true);
      tester.view.physicalSize = const Size(800, 3000);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Check for updates'));
      await tester.pump();
      expect(find.text('Checking for updates…'), findsOneWidget);

      tester
          .widget<AdaptivePopupMenuButton<String>>(
            find.byType(AdaptivePopupMenuButton<String>),
          )
          .onSelected!
          .call('work');
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Checking for updates…'), findsNothing);

      gate.complete((
        status: 200,
        body: {
          'updates': [
            {'name': 'only-on-default', 'source': 'github'},
          ],
        },
      ));
      await tester.pumpAndSettle();

      expect(find.text('only-on-default'), findsNothing);
      expect(find.text('1 update available'), findsNothing);
      expect(find.text('Check for updates'), findsOneWidget);
    });
  });

  group('German', () {
    const de = Locale('de');

    testWidgets('how often a skill was used is German, once and many', (
      tester,
    ) async {
      server.on('GET', '/api/skills', [
        skillRow(name: 'apple-notes', category: 'apple', usage: 14),
        skillRow(name: 'solo', category: 'apple', usage: 1),
      ]);
      await pumpSkills(tester, locale: de);

      expect(find.textContaining('14-mal verwendet'), findsOneWidget);
      expect(find.textContaining('einmal verwendet'), findsOneWidget);
      expect(find.textContaining('used'), findsNothing);
    });

    testWidgets('the page chrome and filters are in German', (tester) async {
      await pumpSkills(tester, locale: de);

      expect(find.tooltip('Neuer Skill'), findsOneWidget);
      expect(find.text('Skills durchsuchen'), findsOneWidget);

      await tester.tap(find.byKey(const Key('settings-search-filter')));
      await tester.pumpAndSettle();
      for (final label in ['Alle', 'Aktiviert', 'Mitgeliefert']) {
        expect(
          find.widgetWithText(CheckedPopupMenuItem<VoidCallback>, label),
          findsOneWidget,
        );
      }
    });

    testWidgets('a failing load says so and offers Retry in German', (
      tester,
    ) async {
      server.on('GET', '/api/skills', {'detail': 'x'}, status: 500);
      await pumpSkills(tester, locale: de);

      expect(find.text('Skills konnten nicht geladen werden'), findsOneWidget);
      expect(find.text('Erneut versuchen'), findsOneWidget);
    });

    testWidgets('the profile picker is named in German', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpSkills(tester, locale: de);

      expect(
        tester.getSemantics(find.text('default')),
        isSemantics(
          label: 'Profil\ndefault',
          tooltip: '',
          isButton: true,
          hasTapAction: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('an older server and an empty profile are told in German', (
      tester,
    ) async {
      server.on('GET', '/api/skills', {'detail': 'Not Found'}, status: 404);
      await pumpSkills(tester, locale: de);
      expect(
        find.text('Das verbundene Hermes unterstützt keine Skills.'),
        findsOneWidget,
      );
    });

    testWidgets('an empty profile says so in German', (tester) async {
      server.on('GET', '/api/skills', <Object?>[]);
      await pumpSkills(tester, locale: de);

      expect(find.text('Dieses Profil hat noch keine Skills.'), findsOneWidget);
    });

    testWidgets('a refused switch says so in German', (tester) async {
      server.on('PUT', '/api/skills/toggle', {'detail': 'x'}, status: 500);
      await pumpSkills(tester, locale: de);

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('skill-apple-notes')),
          matching: find.byType(Switch),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('apple-notes konnte nicht geändert werden'),
        findsOneWidget,
      );
    });

    testWidgets('the lock switch and its failure are German', (tester) async {
      server.on('PUT', '/api/skills/lock', {'error': 'x'}, status: 500);
      await pumpSkills(tester, locale: de);
      await tester.tap(find.text('pr-review'));
      await tester.pumpAndSettle();

      expect(find.text('Gesperrt'), findsOneWidget);
      expect(
        find.text(
          'Der Agent kann diesen Skill nicht mehr bearbeiten. Deine eigenen '
          'Änderungen bleiben möglich.',
        ),
        findsOneWidget,
      );
      expect(find.text('Bearbeiten'), findsOneWidget);
      expect(find.text('Agenten bitten zu löschen'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('skill-lock')),
          matching: find.byType(Switch),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Die Sperre von pr-review konnte nicht geändert werden'),
        findsOneWidget,
      );
    });

    testWidgets('the hub updates section is German', (tester) async {
      await pumpSkills(tester, withHub: true, locale: de);

      final check = find.text('Nach Updates suchen');
      await tester.ensureVisible(check);
      await tester.pumpAndSettle();
      await tester.tap(check);
      await tester.pumpAndSettle();

      expect(find.text('1 Update verfügbar'), findsOneWidget);
      expect(find.text('Von github'), findsOneWidget);
      expect(find.text('Alle aktualisieren'), findsOneWidget);
    });
  });

  group('profile picker', () {
    testWidgets('shows the profile and reloads for another one', (
      tester,
    ) async {
      await pumpSkills(tester);
      expect(find.text('default'), findsOneWidget);

      await tester.tap(find.text('default'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'work'),
      );
      await tester.pumpAndSettle();

      expect(server.requestsTo('GET', '/api/skills').last.queryParameters, {
        'profile': 'work',
      });
      expect(server.requestsTo('POST', '/api/profiles/active'), isEmpty);
    });

    testWidgets('without profiles the chip is only a label', (tester) async {
      server.on('GET', '/api/profiles', {'detail': 'x'}, status: 500);
      await pumpSkills(tester);

      expect(find.text('default'), findsOneWidget);
      await tester.tap(find.text('default'));
      await tester.pumpAndSettle();
      expect(find.text('work'), findsNothing);
      expect(find.text('apple-notes'), findsOneWidget);
    });
  });

  group('detail', () {
    Future<void> openSkill(WidgetTester tester, String name) async {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }

    testWidgets('renders the SKILL.md without its front matter', (
      tester,
    ) async {
      await pumpSkills(tester);
      await openSkill(tester, 'pr-review');

      expect(find.textContaining('Review PRs'), findsOneWidget);
      expect(find.textContaining('name: pr-review'), findsNothing);
      expect(
        server.requestsTo('GET', '/api/skills/content').single.queryParameters,
        {'name': 'pr-review', 'profile': 'default'},
      );
    });

    testWidgets('an agent skill offers Edit and Ask agent to delete', (
      tester,
    ) async {
      await pumpSkills(tester);
      await openSkill(tester, 'pr-review');

      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Ask agent to delete'), findsOneWidget);
    });

    testWidgets('a bundled skill offers neither and says why', (tester) async {
      await pumpSkills(tester);
      await openSkill(tester, 'apple-notes');

      expect(find.text('Edit'), findsNothing);
      expect(find.text('Ask agent to delete'), findsNothing);
      expect(
        find.text(
          'Bundled and hub skills can be switched on or off, or locked '
          'against agent edits, here.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a content failure offers Retry and keeps the switch', (
      tester,
    ) async {
      server.on('GET', '/api/skills/content', {'detail': 'x'}, status: 500);
      await pumpSkills(tester);
      await openSkill(tester, 'pr-review');

      expect(find.text('Could not load this skill'), findsOneWidget);
      expect(find.byType(Switch), findsNWidgets(2));
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('a lock switch says the agent may not edit it', (tester) async {
      await pumpSkills(tester);
      await openSkill(tester, 'pr-review');

      expect(find.text('Locked'), findsOneWidget);
      expect(
        find.text(
          'The agent can no longer edit this skill. Your own edits still work.',
        ),
        findsOneWidget,
      );
      final lock = find.descendant(
        of: find.byKey(const ValueKey('skill-lock')),
        matching: find.byType(Switch),
      );
      expect(tester.widget<Switch>(lock).value, isFalse);

      await tester.tap(lock);
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(lock).value, isTrue);
      expect(jsonBody(server.requestsTo('PUT', '/api/skills/lock').single), {
        'name': 'pr-review',
        'locked': true,
        'profile': 'default',
      });
    });

    testWidgets('a refused lock goes back and says why', (tester) async {
      server.on('PUT', '/api/skills/lock', {
        'detail': 'skills/.usage.json is damaged',
      }, status: 500);
      await pumpSkills(tester);
      await openSkill(tester, 'pr-review');

      final lock = find.descendant(
        of: find.byKey(const ValueKey('skill-lock')),
        matching: find.byType(Switch),
      );
      await tester.tap(lock);
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(lock).value, isFalse);
      expect(find.text('skills/.usage.json is damaged'), findsOneWidget);
    });

    testWidgets('a server without the lock route hides the switch', (
      tester,
    ) async {
      server.on('PUT', '/api/skills/lock', {
        'detail': 'Not Found',
      }, status: 404);
      await pumpSkills(tester);
      await openSkill(tester, 'pr-review');
      expect(find.byKey(const ValueKey('skill-lock')), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('skill-lock')),
          matching: find.byType(Switch),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('skill-lock')), findsNothing);
      expect(find.text('Locked'), findsNothing);
    });

    testWidgets('a locked skill is marked in the list', (tester) async {
      server.on('GET', '/api/skills', [
        skillRow(name: 'pr-review', provenance: 'agent', locked: true),
      ]);
      await pumpSkills(tester);

      expect(find.textContaining('Locked'), findsOneWidget);
    });

    testWidgets('asking to delete pops with a drafted message', (tester) async {
      String? draft;
      await pumpSkills(tester, onPopped: (d) => draft = d);
      await openSkill(tester, 'pr-review');

      await tester.tap(find.text('Ask agent to delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Draft message'));
      await tester.pumpAndSettle();

      expect(draft, deleteRequestFor('pr-review'));
      expect(find.byType(SkillsScreen), findsNothing);
    });

    testWidgets('cancelling the confirmation drafts nothing', (tester) async {
      String? draft;
      await pumpSkills(tester, onPopped: (d) => draft = d);
      await openSkill(tester, 'pr-review');

      await tester.tap(find.text('Ask agent to delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(draft, isNull);
      expect(find.byType(SkillDetailScreen), findsOneWidget);
    });
  });

  group('editor', () {
    Future<void> openEditor(WidgetTester tester) async {
      await pumpSkills(tester);
      await tester.tap(find.text('pr-review'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
    }

    testWidgets('Save is off until the text changes', (tester) async {
      await openEditor(tester);

      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Save'))
            .onPressed,
        isNull,
      );
      await tester.enterText(find.byType(TextField), 'changed');
      await tester.pump();
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Save'))
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('saving sends the whole text and returns to the detail', (
      tester,
    ) async {
      await openEditor(tester);

      await tester.enterText(find.byType(TextField), '# New text');
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, 'Save'));
      await tester.pumpAndSettle();

      expect(jsonBody(server.requestsTo('PUT', '/api/skills/content').single), {
        'name': 'pr-review',
        'content': '# New text',
        'profile': 'default',
      });
      expect(find.text('Edit pr-review'), findsNothing);
    });

    testWidgets('a refusal keeps the editor and the text', (tester) async {
      server.on('PUT', '/api/skills/content', {
        'detail': 'Unsafe script',
      }, status: 400);
      await openEditor(tester);

      await tester.enterText(find.byType(TextField), 'bad');
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.text('Unsafe script'), findsOneWidget);
      expect(find.text('bad'), findsOneWidget);
    });

    testWidgets('closing with changes asks before discarding', (tester) async {
      await openEditor(tester);
      await tester.enterText(find.byType(TextField), 'changed');
      await tester.pump();

      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);

      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('Edit pr-review'), findsOneWidget);

      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.text('Edit pr-review'), findsNothing);
    });

    testWidgets('closing without changes does not ask', (tester) async {
      await openEditor(tester);

      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();

      expect(find.text('Discard changes?'), findsNothing);
      expect(find.text('Edit pr-review'), findsNothing);
    });

    testWidgets('Preview shows the text rendered', (tester) async {
      await openEditor(tester);

      await tester.tap(find.text('Preview'));
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsNothing);
      expect(find.textContaining('Review PRs'), findsOneWidget);
    });
  });

  group('new skill', () {
    Future<void> openCreate(WidgetTester tester) async {
      await pumpSkills(tester);
      await tester.tap(find.tooltip('New skill'));
      await tester.pumpAndSettle();
    }

    testWidgets('starts from a template with Save off until it has a name', (
      tester,
    ) async {
      await openCreate(tester);

      expect(find.textContaining('description:'), findsOneWidget);
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Save'))
            .onPressed,
        isNull,
      );
    });

    testWidgets('creating sends name, category and text, then opens it', (
      tester,
    ) async {
      server.on('GET', '/api/skills/content', {
        'name': 'fresh',
        'content': '# Fresh skill',
        'path': '/x',
      });
      await openCreate(tester);

      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'fresh');
      await tester.enterText(
        find.widgetWithText(TextField, 'Category (optional)'),
        'ops',
      );
      await tester.enterText(find.byType(TextField).last, '# Fresh skill');
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, 'Save'));
      await tester.pumpAndSettle();

      expect(jsonBody(server.requestsTo('POST', '/api/skills').single), {
        'name': 'fresh',
        'content': '# Fresh skill',
        'category': 'ops',
        'profile': 'default',
      });
      expect(find.byType(SkillDetailScreen), findsOneWidget);
    });

    testWidgets('a refused name keeps the editor open', (tester) async {
      server.on('POST', '/api/skills', {
        'detail': 'Already exists',
      }, status: 400);
      await openCreate(tester);

      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'dup');
      await tester.enterText(find.byType(TextField).last, 'x');
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.text('Already exists'), findsOneWidget);
    });
  });

  test('skillMarkdownBody drops only a leading front matter block', () {
    expect(skillMarkdownBody('---\na: b\n---\n\n# T'), '# T');
    expect(skillMarkdownBody('# T\n---\nx\n---'), '# T\n---\nx\n---');
  });

  testWidgets('screen readers get the profile picker as a named button', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpSkills(tester);

    expect(
      tester.getSemantics(find.text('default')),
      isSemantics(
        label: 'Profile\ndefault',
        tooltip: '',
        isButton: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('screen readers get undo and redo by name', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpSkills(tester);
    await tester.tap(find.text('pr-review'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(find.byIcon(Icons.undo)),
      isSemantics(label: 'Undo', tooltip: '', isButton: true),
    );
    expect(
      tester.getSemantics(find.byIcon(Icons.redo)),
      isSemantics(label: 'Redo', tooltip: '', isButton: true),
    );
    handle.dispose();
  });

  testWidgets('a search narrows the groups but not what the palette lists', (
    tester,
  ) async {
    final controller = SkillsController(
      repository: HermesSkillsRepository(server.client().raw),
      chatProfile: null,
    );
    addTearDown(controller.dispose);
    await tester.runAsync(controller.load);
    final all = controller.allSkills.length;
    expect(all, greaterThan(1));

    controller.setQuery('compose');

    expect(controller.allSkills, hasLength(all));
    expect(
      controller.groups.fold<int>(
        0,
        (count, group) => count + group.skills.length,
      ),
      lessThan(all),
    );
  });
}
