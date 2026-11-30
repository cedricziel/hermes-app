import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:hermes_app/src/plugins/plugin_updates.dart';
import 'package:hermes_app/src/plugins/widgets/plugins_update_section.dart';

import 'support/pump_on_platform.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    PluginsUpdateSection section, {
    Locale? locale,
  }) => pumpOnPlatform(
    tester,
    SingleChildScrollView(padding: const EdgeInsets.all(16), child: section),
    platform: TargetPlatform.iOS,
    locale: locale,
  );

  Finder switchOf() => find.descendant(
    of: find.byKey(const Key('plugins-auto-update')),
    matching: find.byType(Switch),
  );

  testWidgets('names the plugins that can update, without a switch yet', (
    tester,
  ) async {
    await pump(
      tester,
      const PluginsUpdateSection(pluginCount: 3, updateCount: 2),
    );

    expect(find.text('PLUGIN UPDATES'), findsOneWidget);
    expect(find.text('2 plugins can update.'), findsOneWidget);
    expect(find.byKey(const Key('plugins-auto-update')), findsNothing);
    expect(find.byKey(const Key('plugins-update-all')), findsOneWidget);
  });

  testWidgets('shows the read switch with its interval', (tester) async {
    await pump(
      tester,
      const PluginsUpdateSection(
        pluginCount: 3,
        updateCount: 0,
        autoUpdate: PluginsAutoUpdateView(
          kind: PluginsAutoUpdateViewKind.ready,
          checkHours: 24,
        ),
      ),
    );

    expect(find.byKey(const Key('plugins-auto-update')), findsOneWidget);
    expect(tester.widget<Switch>(switchOf()).value, isFalse);
    expect(find.textContaining('Hermes checks every 24 hours'), findsOneWidget);
    expect(
      find.text('Hermes checks every installed plugin for updates.'),
      findsOneWidget,
    );
  });

  testWidgets('says saving and stops the switch', (tester) async {
    await pump(
      tester,
      const PluginsUpdateSection(
        pluginCount: 3,
        updateCount: 0,
        autoUpdate: PluginsAutoUpdateView(
          kind: PluginsAutoUpdateViewKind.ready,
          enabled: true,
          saving: true,
        ),
      ),
    );

    expect(find.text('Saving…'), findsOneWidget);
    expect(tester.widget<Switch>(switchOf()).onChanged, isNull);
  });

  testWidgets('a refusal reads as the row\'s error', (tester) async {
    await pump(
      tester,
      const PluginsUpdateSection(
        pluginCount: 3,
        updateCount: 0,
        autoUpdate: PluginsAutoUpdateView(
          kind: PluginsAutoUpdateViewKind.ready,
          problem: 'Managed by a package manager.',
        ),
      ),
    );

    expect(find.text('Managed by a package manager.'), findsOneWidget);
  });

  testWidgets('a refusal without a reason shows the app\'s line', (
    tester,
  ) async {
    await pump(
      tester,
      const PluginsUpdateSection(
        pluginCount: 3,
        updateCount: 0,
        autoUpdate: PluginsAutoUpdateView(
          kind: PluginsAutoUpdateViewKind.ready,
          refused: true,
        ),
      ),
    );

    expect(find.text('Could not change auto-update'), findsOneWidget);
  });

  testWidgets('a lost write says so and shows the read value', (tester) async {
    await pump(
      tester,
      const PluginsUpdateSection(
        pluginCount: 3,
        updateCount: 0,
        autoUpdate: PluginsAutoUpdateView(
          kind: PluginsAutoUpdateViewKind.ready,
          enabled: true,
          lost: true,
        ),
      ),
    );

    expect(tester.widget<Switch>(switchOf()).value, isTrue);
    expect(
      find.text("Couldn't confirm the setting. Pull to refresh."),
      findsOneWidget,
    );
  });

  testWidgets('a failed read offers Try again and calls it', (tester) async {
    var retried = 0;
    await pump(
      tester,
      PluginsUpdateSection(
        pluginCount: 3,
        updateCount: 0,
        autoUpdate: const PluginsAutoUpdateView(
          kind: PluginsAutoUpdateViewKind.failed,
        ),
        onRetryAutoUpdate: () => retried++,
      ),
    );

    expect(find.text("Couldn't read this setting."), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    await tester.tap(find.byKey(const Key('plugins-auto-update-retry')));
    await tester.pump();

    expect(retried, 1);
  });

  testWidgets('the run shows progress and takes no second tap', (tester) async {
    var runs = 0;
    await pump(
      tester,
      PluginsUpdateSection(
        pluginCount: 3,
        updateCount: 1,
        run: const PluginsUpdateRunView(kind: PluginsUpdateRunViewKind.running),
        onUpdateAll: () => runs++,
      ),
    );

    expect(find.text('Updating plugins…'), findsOneWidget);
    await tester.tap(find.byKey(const Key('plugins-update-all')));
    await tester.pump();

    expect(runs, 0);
  });

  testWidgets('a partial run shows every row and its warning detail', (
    tester,
  ) async {
    await pump(
      tester,
      const PluginsUpdateSection(
        pluginCount: 3,
        updateCount: 0,
        run: PluginsUpdateRunView(
          kind: PluginsUpdateRunViewKind.done,
          summary: PluginUpdateAllSummary(
            results: [
              PluginUpdateResult(
                name: 'netbox',
                status: PluginUpdateStatus.updated,
              ),
              PluginUpdateResult(
                name: 'snap',
                status: PluginUpdateStatus.needsReview,
                detail: 'Widens access',
              ),
              PluginUpdateResult(
                name: 'broken',
                status: PluginUpdateStatus.failed,
                detail: 'No such repo',
              ),
            ],
            skipped: [
              PluginUpdateSkip(name: 'pinned', reason: 'Pinned with --ref'),
            ],
            current: 2,
          ),
        ),
      ),
    );

    expect(find.text('Updated 1 plugin'), findsOneWidget);
    expect(find.text('1 needs review · 1 skipped · 1 failed'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('plugin-update-result-netbox')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('plugin-update-result-snap')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('plugin-update-skipped-pinned')),
      findsOneWidget,
    );
    expect(find.text('Widens access'), findsOneWidget);
    expect(find.text('No such repo'), findsOneWidget);
    expect(find.text('Pinned with --ref'), findsOneWidget);
    expect(find.text('Needs review'), findsOneWidget);
    expect(find.text('Skipped'), findsOneWidget);
    expect(
      find.textContaining('Use the plugin\'s own Update action'),
      findsOneWidget,
    );
  });

  testWidgets('an answer that names nothing says the run finished', (
    tester,
  ) async {
    await pump(
      tester,
      const PluginsUpdateSection(
        pluginCount: 3,
        updateCount: 0,
        run: PluginsUpdateRunView(
          kind: PluginsUpdateRunViewKind.done,
          summary: PluginUpdateAllSummary(),
        ),
      ),
    );

    expect(find.text('Update finished'), findsOneWidget);
    expect(find.text('No plugins needed an update'), findsNothing);
    expect(find.text('This run'), findsNothing);
  });

  testWidgets('a run with nothing to move says so and names no rows', (
    tester,
  ) async {
    await pump(
      tester,
      const PluginsUpdateSection(
        pluginCount: 3,
        updateCount: 0,
        run: PluginsUpdateRunView(
          kind: PluginsUpdateRunViewKind.done,
          summary: PluginUpdateAllSummary(current: 2),
        ),
      ),
    );

    expect(find.text('No plugins needed an update'), findsOneWidget);
    expect(find.text('This run'), findsNothing);
  });

  testWidgets('a lost run says it may still be going', (tester) async {
    await pump(
      tester,
      const PluginsUpdateSection(
        pluginCount: 3,
        updateCount: 1,
        run: PluginsUpdateRunView(kind: PluginsUpdateRunViewKind.unconfirmed),
      ),
    );

    expect(find.text("Couldn't confirm the update"), findsOneWidget);
    expect(
      find.textContaining('It may still be running on the server'),
      findsOneWidget,
    );
  });

  testWidgets('a refused run shows the server text, or a plain line', (
    tester,
  ) async {
    await pump(
      tester,
      const PluginsUpdateSection(
        pluginCount: 3,
        updateCount: 1,
        run: PluginsUpdateRunView(
          kind: PluginsUpdateRunViewKind.refused,
          problem: 'Plugins are locked.',
        ),
      ),
    );
    expect(find.text('Plugins are locked.'), findsOneWidget);

    await pump(
      tester,
      const PluginsUpdateSection(
        pluginCount: 3,
        updateCount: 1,
        run: PluginsUpdateRunView(kind: PluginsUpdateRunViewKind.refused),
      ),
    );
    expect(find.text('Could not update plugins'), findsOneWidget);
  });

  testWidgets('both controls gone draw nothing', (tester) async {
    await pump(
      tester,
      const PluginsUpdateSection(
        pluginCount: 3,
        updateCount: 0,
        showUpdateAll: false,
      ),
    );

    expect(find.text('PLUGIN UPDATES'), findsNothing);
    expect(find.byKey(const Key('plugins-update-all')), findsNothing);
  });

  testWidgets('says the count in German with plural agreement', (tester) async {
    await pump(
      tester,
      const PluginsUpdateSection(pluginCount: 3, updateCount: 2),
      locale: const Locale('de'),
    );

    expect(find.text('PLUGIN-UPDATES'), findsOneWidget);
    expect(find.text('2 Plugins können aktualisiert werden.'), findsOneWidget);
  });

  testWidgets('the largest text does not overflow', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(
      tester,
      const PluginsUpdateSection(
        pluginCount: 3,
        updateCount: 2,
        autoUpdate: PluginsAutoUpdateView(
          kind: PluginsAutoUpdateViewKind.ready,
          checkHours: 24,
        ),
        run: PluginsUpdateRunView(
          kind: PluginsUpdateRunViewKind.done,
          summary: PluginUpdateAllSummary(
            results: [
              PluginUpdateResult(
                name: 'a-plugin-with-a-long-name',
                status: PluginUpdateStatus.needsReview,
                detail: 'A long detail that has to wrap rather than run off.',
              ),
            ],
          ),
        ),
      ),
      locale: const Locale('de'),
    );

    expect(tester.takeException(), isNull);
  });
}
