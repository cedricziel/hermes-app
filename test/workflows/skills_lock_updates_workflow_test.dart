import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/skills/hermes_skills_hub_repository.dart';
import 'package:hermes_app/src/skills/hermes_skills_repository.dart';
import 'package:hermes_app/src/skills/skills_screen.dart';

import '../support/fake_hermes_server.dart';
import '../support/screenshot_recorder.dart';
import '../support/workflow_app.dart';

/// Locking a skill and the hub updates section of the Skills screen, on a
/// phone and a desktop window, light and dark.
void main() {
  late FakeHermesServer server;

  setUp(() {
    server = FakeHermesServer()
      ..on('GET', '/api/skills', [
        skillRow(
          name: 'pr-review',
          description: 'Review a pull request',
          category: 'github',
          provenance: 'agent',
        ),
        skillRow(
          name: 'compose',
          description: 'Manage Compose stacks',
          category: 'devops',
          provenance: 'hub',
          usage: 3,
        ),
      ])
      ..on('GET', '/api/skills/content', {
        'name': 'pr-review',
        'content': '---\nname: pr-review\n---\n\n# Review PRs\n\nBe kind.\n',
        'path': '/skills/pr-review',
      })
      ..on('PUT', '/api/skills/lock', {'ok': true})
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
        jobStatusBody(
          name: 'up',
          pid: 2,
          running: true,
          exitCode: null,
          lines: ['Checking 2 skills…', 'compose: 1.2 -> 1.3'],
        ),
      );
  });

  Future<void> pumpSkills(
    WidgetTester tester,
    ScreenshotRecorder shots, {
    required Size size,
    Brightness brightness = Brightness.light,
  }) => pumpScreen(
    tester,
    shots,
    SkillsScreen(
      repository: HermesSkillsRepository(server.client().raw),
      hubRepository: HermesSkillsHubRepository(server.client().raw),
      chatProfile: 'work',
    ),
    size: size,
    brightness: brightness,
  );

  Future<void> frames(WidgetTester tester, int milliseconds) async {
    for (var spent = 0; spent < milliseconds; spent += 100) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  final variants = [
    ('phone', phoneSize, Brightness.light),
    ('desktop', desktopSize, Brightness.light),
    ('phone-dark', phoneSize, Brightness.dark),
  ];

  for (final (name, size, brightness) in variants) {
    testWidgets('$name: locking a skill', (tester) async {
      final shots = ScreenshotRecorder('skills-lock-$name');
      await pumpSkills(tester, shots, size: size, brightness: brightness);
      await shots.capture(tester, 'installed');

      await tester.tap(find.text('pr-review'));
      await tester.pumpAndSettle();
      await shots.capture(tester, 'unlocked');

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('skill-lock')),
          matching: find.byType(Switch),
        ),
      );
      await tester.pumpAndSettle();
      await shots.capture(tester, 'locked');

      server.on('PUT', '/api/skills/lock', {
        'detail': 'skills/.usage.json is damaged',
      }, status: 500);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('skill-lock')),
          matching: find.byType(Switch),
        ),
      );
      await tester.pumpAndSettle();
      await shots.capture(tester, 'lock-failed');

      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      await shots.capture(tester, 'list-after-lock');
    });
  }

  for (final (name, size, brightness) in variants) {
    testWidgets('$name: hub updates', (tester) async {
      final shots = ScreenshotRecorder('skills-updates-$name');
      await pumpSkills(tester, shots, size: size, brightness: brightness);

      final check = find.text('Check for updates');
      await tester.ensureVisible(check);
      await tester.pumpAndSettle();
      await shots.capture(tester, 'not-checked');

      await tester.tap(check);
      await tester.pumpAndSettle();
      await shots.capture(tester, 'updates-available');

      final update = find.text('Update all');
      await tester.ensureVisible(update);
      await tester.pumpAndSettle();
      await tester.tap(update);
      await frames(tester, 1000);
      await shots.capture(tester, 'updating');

      server.on(
        'GET',
        '/api/actions/up/status',
        jobStatusBody(
          name: 'up',
          pid: 2,
          lines: ['Checking 2 skills…', 'compose: updated 1.2 -> 1.3', 'Done'],
        ),
      );
      await frames(tester, 3000);
      await shots.capture(tester, 'updated');
      await tester.tap(find.text('Close'));
      await frames(tester, 800);
      await shots.capture(tester, 'after-update');
    });
  }
}
