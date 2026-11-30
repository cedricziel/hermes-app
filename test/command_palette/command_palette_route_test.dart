import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_otel/flutter_otel.dart' show BreadcrumbTrail;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/app_lock/app_lock_controller.dart';
import 'package:hermes_app/src/app_lock/device_authenticator.dart';
import 'package:hermes_app/src/command_palette/palette_models.dart';
import 'package:hermes_app/src/command_palette/palette_sources.dart';
import 'package:hermes_app/src/command_palette/show_command_palette.dart';
import 'package:hermes_app/src/telemetry/breadcrumbs.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/test_localizations.dart';

PaletteResult _command(
  String label, {
  VoidCallback? onRun,
  bool enabled = true,
}) => PaletteResult(
  kind: PaletteKind.command,
  label: label,
  enabled: enabled,
  onRun: enabled ? (onRun ?? () {}) : null,
);

void main() {
  late BuildContext context;
  late PaletteSources sources;

  setUp(() {
    sources = PaletteSources();
  });

  tearDown(() {
    sources.dispose();
  });

  Future<void> pump(
    WidgetTester tester, {
    TargetPlatform platform = TargetPlatform.macOS,
    BreadcrumbTrail? trail,
    AppLockController? lock,
  }) {
    final app = Provider<Breadcrumbs>.value(
      value: trail == null ? Breadcrumbs.none : Breadcrumbs.of(trail),
      child: MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildHermesLightTheme(platform: platform),
        home: Builder(
          builder: (c) {
            context = c;
            return const Scaffold(body: SizedBox());
          },
        ),
      ),
    );
    return tester.pumpWidget(
      lock == null
          ? app
          : ChangeNotifierProvider<AppLockController>.value(
              value: lock,
              child: app,
            ),
    );
  }

  Future<CommandPaletteHandle> open(
    WidgetTester tester,
    List<PaletteResult> commands,
  ) async {
    final handle = showCommandPalette(
      context,
      commands: commands,
      sources: sources,
    );
    await tester.pump();
    return handle;
  }

  testWidgets('opens with the field focused and lists the commands', (
    tester,
  ) async {
    await pump(tester);
    await open(tester, [_command('New Chat'), _command('Rename…')]);

    expect(find.byKey(const Key('command-palette-field')), findsOneWidget);
    expect(find.text('New Chat'), findsOneWidget);
    expect(find.text('Rename…'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('command-palette-field')),
      'ren',
    );
    await tester.pump();
    expect(find.text('New Chat'), findsNothing);
    expect(find.text('Rename…'), findsOneWidget);
  });

  testWidgets('the arrow keys move the selection and Enter runs it once', (
    tester,
  ) async {
    var runs = 0;
    await pump(tester);
    final handle = await open(tester, [
      _command('Alpha'),
      _command('Alpine', onRun: () => runs++),
      _command('Altitude', onRun: () => runs += 10),
    ]);
    await tester.enterText(
      find.byKey(const Key('command-palette-field')),
      'al',
    );
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();

    expect(runs, 10);
    expect(handle.closed, completes);
    expect(find.byKey(const Key('command-palette-field')), findsNothing);
  });

  testWidgets('a disabled row is shown and runs nothing', (tester) async {
    await pump(tester);
    final handle = await open(tester, [_command('Delete…', enabled: false)]);
    await tester.enterText(
      find.byKey(const Key('command-palette-field')),
      'delete',
    );
    await tester.pump();
    expect(find.text('Delete…'), findsOneWidget);

    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pump();
    expect(find.byKey(const Key('command-palette-field')), findsOneWidget);

    handle.close();
    await tester.pumpAndSettle();
  });

  testWidgets('Escape closes the palette', (tester) async {
    await pump(tester);
    final handle = await open(tester, [_command('New Chat')]);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('command-palette-field')), findsNothing);
    expect(handle.closed, completes);
  });

  testWidgets('the opening chord closes it too', (tester) async {
    await pump(tester, platform: TargetPlatform.linux);
    await open(tester, [_command('New Chat')]);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('command-palette-field')), findsNothing);
  });

  testWidgets('a tap outside closes it', (tester) async {
    await pump(tester);
    await open(tester, [_command('New Chat')]);
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('command-palette-field')), findsNothing);
  });

  testWidgets('tapping a row runs it once and closes', (tester) async {
    var runs = 0;
    await pump(tester);
    await open(tester, [_command('Rename…', onRun: () => runs++)]);
    await tester.tap(find.text('Rename…'));
    await tester.pumpAndSettle();
    expect(runs, 1);
    expect(find.byKey(const Key('command-palette-field')), findsNothing);
  });

  testWidgets('the footer counts the rows as a live region', (tester) async {
    await pump(tester);
    await open(tester, [_command('New Chat'), _command('Rename…')]);

    final count = find.text('2 results');
    expect(count, findsOneWidget);
    final semantics = tester.widget<Semantics>(
      find.ancestor(of: count, matching: find.byType(Semantics)).first,
    );
    expect(semantics.properties.liveRegion, isTrue);
  });

  testWidgets('a run records its kind and a bucket, never its label', (
    tester,
  ) async {
    final trail = BreadcrumbTrail();
    await pump(tester, trail: trail);
    await open(tester, [_command('Rename…'), _command('Archive')]);
    await tester.enterText(
      find.byKey(const Key('command-palette-field')),
      'archive',
    );
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();

    final crumbs = [
      for (final crumb in trail.recent) '${crumb.name} ${crumb.attributes}',
    ];
    expect(crumbs, [
      'palette.opened {}',
      'palette.run {kind: command, index: 0}',
    ]);
    expect(crumbs.join(' '), isNot(contains('Archive')));
  });

  testWidgets('App Lock closes the palette and drops its rows', (tester) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final lock = AppLockController(
      authenticator: _AvailableAuthenticator(),
      coverWhenInactive: true,
    );
    await tester.runAsync(lock.load);
    await tester.runAsync(() => lock.setEnabled(true));
    addTearDown(lock.dispose);

    await pump(tester, lock: lock);
    await open(tester, [_command('New Chat')]);
    expect(find.byKey(const Key('command-palette-field')), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('command-palette-field')), findsNothing);
  });

  testWidgets('a tap after the palette starts closing runs nothing', (
    tester,
  ) async {
    var runs = 0;
    await pump(tester);
    final handle = await open(tester, [
      _command('New Chat', onRun: () => runs++),
    ]);

    // The closing route ignores pointers, so take the row's callback while it
    // is live and activate it as a tap would.
    final row = find.ancestor(
      of: find.text('New Chat'),
      matching: find.byType(InkWell),
    );
    final onTap = tester.widget<InkWell>(row.first).onTap!;
    handle.close();
    onTap();
    await tester.pumpAndSettle();
    expect(runs, 0);
  });

  testWidgets('a disabled row speaks why it cannot run', (tester) async {
    await pump(tester);
    final handle = await open(tester, [
      PaletteResult(
        kind: PaletteKind.command,
        label: 'Delete…',
        enabled: false,
        disabledReason: 'Select a chat first',
      ),
    ]);
    await tester.enterText(
      find.byKey(const Key('command-palette-field')),
      'delete',
    );
    await tester.pump();

    final labels = [
      for (final element
          in find
              .ancestor(
                of: find.text('Delete…'),
                matching: find.byType(Semantics),
              )
              .evaluate())
        (element.widget as Semantics).properties.label,
    ];
    expect(
      labels.whereType<String>().any(
        (label) => label.contains('Select a chat first'),
      ),
      isTrue,
    );

    handle.close();
    await tester.pumpAndSettle();
  });

  testWidgets('a screen reader can activate a row through its semantics', (
    tester,
  ) async {
    var runs = 0;
    await pump(tester);
    final handle = await open(tester, [
      _command('New Chat', onRun: () => runs++),
    ]);
    await tester.pumpAndSettle();

    // Activate the row on the semantics tree, as a screen reader does: the
    // nearest Semantics widget belongs to the row's ink response, so reading
    // its onTap would not prove the row's own node has an action.
    final semantics = tester.ensureSemantics();
    await tester.pump();
    // ignore: deprecated_member_use
    final owner = tester.binding.pipelineOwner.semanticsOwner!;
    final node = _tappableNode(owner.rootSemanticsNode!, 'New Chat');
    expect(node, isNotNull, reason: 'the row has no tappable semantics node');
    owner.performAction(node!.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(runs, 1);
    expect(find.byKey(const Key('command-palette-field')), findsNothing);
    handle.close();
    semantics.dispose();
  });
}

class _AvailableAuthenticator implements DeviceAuthenticator {
  @override
  Future<bool?> isAvailable() async => true;

  @override
  Future<DeviceAuthResult> authenticate(String reason) async =>
      DeviceAuthResult.confirmed;
}

/// The semantics node whose label names [text] and that a screen reader can
/// tap, or null before the fix.
SemanticsNode? _tappableNode(SemanticsNode node, String text) {
  final data = node.getSemanticsData();
  if (data.label.contains(text) && data.hasAction(SemanticsAction.tap)) {
    return node;
  }
  SemanticsNode? found;
  node.visitChildren((child) {
    found ??= _tappableNode(child, text);
    return found == null;
  });
  return found;
}
