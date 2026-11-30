import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:hermes_app/src/models/hermes_models_repository.dart';
import 'package:hermes_app/src/profiles/hermes_profiles_repository.dart';
import 'package:hermes_app/src/profiles/profiles_screen.dart';
import 'package:hermes_app/src/profiles/widgets/profile_tile.dart';
import 'package:hermes_app/src/skills/hermes_skills_hub_repository.dart';
import 'package:hermes_app/src/skills/hermes_skills_repository.dart';
import 'package:hermes_app/src/skills/hub_skill_screen.dart';
import 'package:hermes_app/src/skills/skill_detail_screen.dart';
import 'package:hermes_app/src/skills/skill_editor_screen.dart';
import 'package:hermes_app/src/skills/skill_job.dart';
import 'package:hermes_app/src/skills/skill_job_sheet.dart';
import 'package:hermes_app/src/skills/skills_controller.dart';
import 'package:hermes_app/src/skills/skills_hub_controller.dart';
import 'package:hermes_app/src/skills/widgets/skill_badges.dart';
import 'package:hermes_app/src/skills/widgets/skill_detail_actions.dart';
import 'package:hermes_app/src/skills/widgets/installed_skills_list.dart'
    show SkillUpdatesSection;
import 'package:hermes_app/src/skills/widgets/skill_markdown_panel.dart';
import 'package:hermes_app/src/skills/widgets/skill_job_bar.dart';
import 'package:hermes_app/src/skills/widgets/skill_security_scan.dart';
import 'package:hermes_app/src/widgets/grouped_list.dart';
import 'package:widgetbook/widgetbook.dart';

import '../test/support/fake_hermes_server.dart';
import 'frame.dart';
import 'host.dart';
import 'platform_theme.dart';

/// Skills, the hub, messaging and profiles of one invented dashboard.
FakeHermesServer skillsServer() => FakeHermesServer()
  ..on('GET', '/api/skills', [
    skillRow(
      name: 'apple-notes',
      description: 'Read Apple Notes',
      category: 'apple',
      usage: 14,
    ),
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
      enabled: false,
    ),
  ])
  ..on('GET', '/api/skills/content', {
    'name': 'pr-review',
    'content': '---\nname: pr-review\n---\n\n# Review PRs\n\nBe kind.',
    'path': '/skills/pr-review',
  })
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
        gatewayRunning: true,
      ),
    ]),
  )
  ..on('GET', '/api/profiles/active', activeProfileBody(active: 'default'))
  ..on('GET', '/api/model/options', {
    'model': 'claude-opus-4',
    'provider': 'anthropic',
    'providers': [
      {
        'slug': 'anthropic',
        'name': 'Anthropic',
        'models': ['claude-opus-4', 'claude-sonnet-4-5'],
      },
    ],
  })
  ..on('POST', '/api/model/set', {'ok': true})
  ..on('GET', '/api/skills/hub/official', {
    'skills': [
      hubSkillRow(
        name: 'web-research',
        identifier: 'official/web/web-research',
        source: 'official',
        trustLevel: 'builtin',
        description: 'Search the web and cite sources.',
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
        name: 'web-scraper',
        identifier: 'github/web-scraper',
        description: 'Scrape pages into markdown.',
        tags: ['web'],
      ),
      hubSkillRow(
        name: 'compose',
        identifier: 'github/compose',
        description: 'Manage Compose stacks.',
      ),
    ],
    'installed': {
      'github/compose': {'name': 'compose'},
    },
  })
  ..on('GET', '/api/skills/hub/search', {
    'results': [hubSkillRow(name: 'web-scraper', description: 'Scrape pages')],
    'timed_out': ['clawhub'],
    'installed': {},
  })
  ..on('GET', '/api/skills/hub/preview', {
    'name': 'web-scraper',
    'skill_md': '# Web scraper\n\nFetch pages and turn them into markdown.',
    'files': ['SKILL.md', 'scripts/fetch.sh'],
  })
  ..on(
    'GET',
    '/api/skills/hub/scan',
    hubScanBody(
      verdict: 'caution',
      summary: '1 finding',
      findings: [
        {
          'severity': 'medium',
          'category': 'network',
          'file': 'scripts/fetch.sh',
          'line': 4,
          'description': 'Downloads and runs a remote script',
        },
      ],
      counts: {'critical': 0, 'high': 0, 'medium': 1, 'low': 0},
    ),
  )
  ..on(
    'GET',
    '/api/messaging/platforms',
    platformListBody([
      platformRow(
        id: 'telegram',
        name: 'Telegram',
        description: 'Run Hermes from Telegram.',
        enabled: true,
        configured: true,
        state: 'connected',
      ),
      platformRow(
        id: 'discord',
        name: 'Discord',
        description: 'Chat with Hermes on a Discord server.',
        configured: true,
        state: 'disabled',
        envVars: [
          envVarRow(
            key: 'DISCORD_BOT_TOKEN',
            prompt: 'Discord bot token',
            required: true,
            isPassword: true,
            help: 'Create it in the developer portal',
          ),
          envVarRow(
            key: 'DISCORD_ALLOWED_USERS',
            prompt: 'Allowed Discord users',
            isSet: true,
            redactedValue: '1234...9999',
          ),
        ],
      ),
      platformRow(id: 'whatsapp', name: 'WhatsApp'),
      platformRow(
        id: 'slack',
        name: 'Slack',
        enabled: true,
        configured: true,
        state: 'error',
        errorMessage: 'Invalid bot token',
      ),
    ]),
  )
  ..on(
    'POST',
    '/api/messaging/telegram/onboarding/start',
    telegramPairingStartBody(),
  )
  ..on('GET', '/api/messaging/telegram/onboarding/p1', {'status': 'waiting'})
  ..on('DELETE', '/api/messaging/telegram/onboarding/p1', {'ok': true});

typedef _Skills = (SkillsController, SkillsHubController);

WidgetbookUseCase skillsUseCase(
  String name,
  Widget Function(SkillsController skills, SkillsHubController hub) build, {
  bool loadHub = false,
  FakeHermesServer Function() serve = skillsServer,
}) => WidgetbookUseCase(
  name: name,
  builder: (_) => Hosted<_Skills>(
    create: () async {
      final server = serve();
      final skills = SkillsController(
        repository: HermesSkillsRepository(server.client().raw),
        profiles: HermesProfilesRepository(server.client().raw),
        chatProfile: 'default',
      );
      final hub = SkillsHubController(
        repository: HermesSkillsHubRepository(server.client().raw),
        skills: skills,
      );
      await skills.load();
      if (loadHub) await hub.load();
      return (skills, hub);
    },
    dispose: (pair) {
      pair.$2.dispose();
      pair.$1.dispose();
    },
    builder: (_, pair) => build(pair.$1, pair.$2),
  ),
);

SkillJob _job(String title, {bool? succeeds}) {
  final job = SkillJob(
    title: title,
    start: () async => const StartedJob(name: 'skills-install-web-scraper'),
    status: (_) async => JobStatus(
      running: succeeds == null,
      exitCode: succeeds == null ? null : (succeeds ? 0 : 1),
      lines: const ['Fetching web-scraper', 'Checking the files', 'Installing'],
    ),
    wait: (_) => Completer<void>().future,
  );
  unawaited(job.run());
  return job;
}

WidgetbookUseCase _sheet(String name, SkillJob Function() job) =>
    WidgetbookUseCase(
      name: name,
      builder: (_) => Hosted<SkillJob>(
        create: job,
        dispose: (job) => job.dispose(),
        // Shown as the sheet or dialog shows it, with its rounded top edge,
        // so the top padding is visible.
        builder: (context, job) => Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: Material(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(28),
              ),
              child: SkillJobSheet(job: job),
            ),
          ),
        ),
      ),
    );

WidgetbookNode skillsMessagingNode() => WidgetbookFolder(
  name: 'Skills and profiles',
  children: [
    WidgetbookComponent(
      name: 'SkillDetailActions',
      useCases: [
        for (final state in [
          'Agent',
          'Locked',
          'Locking',
          'Lock route missing',
          'Loading content',
          'Bundled',
          'Hub',
          'Hub busy',
        ])
          ...onEachPlatform(
            state,
            (_) => frame(
              SkillDetailActions(
                enabled: true,
                editable:
                    state == 'Agent' ||
                    state == 'Locked' ||
                    state == 'Locking' ||
                    state == 'Loading content',
                contentReady: state != 'Loading content',
                canUninstall: state == 'Hub' || state == 'Hub busy',
                busy: state == 'Hub busy',
                locked: state == 'Locked' || state == 'Locking',
                locking: state == 'Locking',
                lockSupported: state != 'Lock route missing',
                onToggle: (_) {},
                onLock: (_) {},
                onEdit: () {},
                onAskDelete: () {},
                onUninstall: () {},
              ),
            ),
          ),
      ],
    ),
    WidgetbookComponent(
      name: 'SkillUpdatesSection',
      useCases: [
        for (final scale in const [1.0, 2.0, 3.0])
          WidgetbookUseCase(
            name: 'Text ${scale.toInt()}x (Mac)',
            builder: (context) => Theme(
              data: platformTheme(context, TargetPlatform.macOS),
              child: MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: frame(SkillUpdatesSection(onCheck: () {})),
              ),
            ),
          ),
      ],
    ),
    WidgetbookComponent(
      name: 'SkillMarkdownPanel',
      useCases: onEachPlatform(
        'Contents',
        (_) => frame(
          const SkillMarkdownPanel(
            text: '# Review PRs\n\nBe kind and check the behavior.\n\n- Read the changes\n- Run relevant checks',
          ),
        ),
      ),
    ),
    WidgetbookComponent(
      name: 'SkillJobBar',
      useCases: [
        ...onEachPlatform(
          'Background install',
          (_) => frame(
            SkillJobBar(
              title: 'Installing an example skill with a long descriptive name',
              onTap: () {},
            ),
          ),
        ),
        ...onEachPlatform(
          'Reduced motion',
          (context) => frame(
            MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: SkillJobBar(title: 'Installing example', onTap: () {}),
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'SkillDetailScreen',
      useCases: [
        skillsUseCase(
          'Agent skill',
          (skills, hub) => SkillDetailScreen(
            controller: skills,
            hub: hub,
            name: 'pr-review',
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'SkillEditorScreen',
      useCases: [
        ...onEachPlatform(
          'Create',
          (_) => SkillEditorScreen.create(onSave: (_, _, _) async => null),
        ),
        ...onEachPlatform(
          'Edit',
          (_) => SkillEditorScreen.edit(
            name: 'pr-review',
            initialText:
                '---\nname: pr-review\n---\n\n# Review PRs\n\nBe kind.',
            onSave: (_, _, _) async => null,
          ),
        ),
        ...onEachPlatform(
          'Save returns an error',
          (_) => SkillEditorScreen.edit(
            name: 'pr-review',
            initialText: '# Review PRs\n\nBe kind.',
            onSave: (_, _, _) async => 'Could not save this skill. Try again.',
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'SkillSecurityScan',
      useCases: [
        for (final state in [
          'Loading',
          'Failed',
          'Passed',
          'Caution',
          'Blocked',
        ])
          ...onEachPlatform(
            state,
            (_) => frame(
              SkillSecurityScan(
                failed: state == 'Failed',
                onRetry: () {},
                scan: state == 'Loading' || state == 'Failed'
                    ? null
                    : HubScan(
                        identifier: 'example/skill',
                        policy: state == 'Passed'
                            ? InstallPolicy.allow
                            : state == 'Caution'
                            ? InstallPolicy.ask
                            : InstallPolicy.block,
                        summary: state == 'Passed'
                            ? 'No issues found.'
                            : 'The scan found operations that need attention.',
                        policyReason: 'Blocked by server policy.',
                        severityCounts: state == 'Passed'
                            ? const {}
                            : const {'high': 1},
                        findings: state == 'Passed'
                            ? const []
                            : const [
                                ScanFinding(
                                  severity: 'high',
                                  description:
                                      'Downloads and runs remote code.',
                                  file: 'scripts/setup.sh',
                                  line: 12,
                                ),
                              ],
                      ),
              ),
            ),
          ),
      ],
    ),
    WidgetbookComponent(
      name: 'HubSkillScreen',
      useCases: [
        skillsUseCase(
          'Preview and scan',
          (skills, hub) => HubSkillScreen(
            hub: hub,
            skill: const HubSkill(
              name: 'web-scraper',
              identifier: 'github/web-scraper',
              description: 'Scrape pages into markdown.',
              source: 'github',
              tags: ['web'],
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'SkillJobSheet',
      useCases: [
        _sheet('Running', () => _job('Installing web-scraper')),
        _sheet(
          'Succeeded',
          () => _job('Installing web-scraper', succeeds: true),
        ),
        _sheet('Failed', () => _job('Installing web-scraper', succeeds: false)),
        WidgetbookUseCase(
          name: 'Large text in a short sheet',
          builder: (_) => Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: Hosted<SkillJob>(
                create: () => _job('Installing web-scraper', succeeds: false),
                dispose: (job) => job.dispose(),
                builder: (_, job) => Scaffold(
                  body: Align(
                    alignment: Alignment.bottomCenter,
                    child: SizedBox(
                      height: 320,
                      child: SkillJobSheet(job: job),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'TrustBadge and SourceBadge',
      useCases: [
        WidgetbookUseCase(
          name: 'Trust levels',
          builder: (_) => frame(
            const Wrap(
              spacing: 8,
              children: [
                TrustBadge('builtin'),
                TrustBadge('trusted'),
                TrustBadge('community'),
              ],
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'Sources',
          builder: (_) => frame(
            Wrap(
              spacing: 8,
              children: [for (final s in SkillSource.values) SourceBadge(s)],
            ),
          ),
        ),
        WidgetbookUseCase(
          name: 'All six',
          builder: (_) => frame(
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                const TrustBadge('builtin'),
                const TrustBadge('trusted'),
                const TrustBadge('community'),
                for (final s in SkillSource.values) SourceBadge(s),
              ],
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'ProfileTile',
      useCases: [
        ..._profileTiles('Active and inactive', const [
          (
            HermesProfile(
              name: 'default',
              model: 'claude-opus-4',
              skillCount: 58,
              path: '/home/hermes/.hermes',
            ),
            true,
          ),
          (
            HermesProfile(
              name: 'work',
              displayName: 'Work assistant',
              description: 'Day job',
              model: 'openai/gpt-5.1',
              skillCount: 12,
            ),
            false,
          ),
          (HermesProfile(name: 'scratch'), false),
        ]),
        ..._profileTiles('Long text', const [
          (
            HermesProfile(
              name: 'research',
              displayName: 'Long-running research assistant for papers',
              description: 'Reads papers, keeps notes and writes summaries',
              model:
                  'meta-llama/llama-4-maverick-17b-128e-instruct-long-context',
              skillCount: 31,
            ),
            true,
          ),
        ]),
      ],
    ),
    WidgetbookComponent(
      name: 'ProfilesScreen',
      useCases: onEachPlatform('Profiles', (_) {
        final server = skillsServer();
        return pushed(
          ProfilesScreen(
            repository: HermesProfilesRepository(server.client().raw),
            models: HermesModelsRepository(server.client().raw),
            chatProfile: 'default',
            onSwitched: (_) {},
          ),
        );
      }),
    ),
  ],
);

List<WidgetbookUseCase> _profileTiles(
  String state,
  List<(HermesProfile, bool)> profiles,
) => onEachPlatform(
  state,
  (context) => frame(
    GroupedSection(
      dividerIndent: GroupedMetrics.of(context).indentAfterTile,
      children: [
        for (final (profile, active) in profiles)
          ProfileTile(
            profile: profile,
            active: active,
            onTap: () {},
            onChangeModel: () {},
          ),
      ],
    ),
  ),
);
