import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/bot_screen/widgets/bot_screen_viewer_header.dart';
import 'package:hermes_app/src/bot_screen/widgets/bot_screen_viewer_view.dart'
    show BotScreenViewerPresentation;
import 'package:hermes_app/src/chat/activity/widgets/mac_toolbar_subtitle.dart';
import 'package:hermes_app/src/chat/media/quick_look.dart'
    show doubleClickInterval;
import 'package:hermes_app/src/macos/mac_toolbar.dart';
import 'package:hermes_app/src/macos/mac_window.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';

/// The Flutter view covers the title bar, so a double-click there reaches the
/// drag area and not AppKit: the drag area asks the runner for the action the
/// system's title bar setting names.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('hermes_app/window');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<String> methods;

  setUp(() {
    methods = [];
    MacWindow.enabled = true;
    doubleClickInterval = const Duration(milliseconds: 500);
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      return null;
    });
  });

  tearDown(() {
    MacWindow.enabled = false;
    doubleClickInterval = const Duration(milliseconds: 500);
    messenger.setMockMethodCallHandler(channel, null);
  });

  Widget area({Widget? child}) => MaterialApp(
    home: Scaffold(
      body: Center(
        child: MacWindowDragArea(
          child: SizedBox(width: 400, height: 100, child: child),
        ),
      ),
    ),
  );

  /// One click whose press lands on the engine's timeline at [at].
  Future<void> click(
    WidgetTester tester,
    Offset position,
    Duration at, {
    int buttons = kPrimaryButton,
    Duration hold = Duration.zero,
  }) async {
    final gesture = await tester.createGesture(buttons: buttons);
    await gesture.down(position, timeStamp: at);
    if (hold > Duration.zero) await tester.pump(hold);
    await gesture.up();
    await tester.pump();
  }

  Future<void> doubleClick(
    WidgetTester tester,
    Offset position, {
    Duration gap = const Duration(milliseconds: 50),
    Duration firstHold = Duration.zero,
  }) async {
    await click(tester, position, Duration.zero, hold: firstHold);
    await tester.pump(gap);
    await click(tester, position, gap);
    await tester.pumpAndSettle();
  }

  testWidgets('a double-click on empty title bar room asks for the action', (
    tester,
  ) async {
    await tester.pumpWidget(area());
    await doubleClick(tester, tester.getCenter(find.byType(MacWindowDragArea)));
    expect(methods, ['titlebarDoubleClick']);
  });

  testWidgets('a single click does not', (tester) async {
    await tester.pumpWidget(area());
    await click(
      tester,
      tester.getCenter(find.byType(MacWindowDragArea)),
      Duration.zero,
    );
    await tester.pumpAndSettle();
    expect(methods, isEmpty);
  });

  testWidgets('the system double-click time decides, not a fixed one', (
    tester,
  ) async {
    await tester.pumpWidget(area());
    final at = tester.getCenter(find.byType(MacWindowDragArea));
    doubleClickInterval = const Duration(milliseconds: 900);
    await doubleClick(tester, at, gap: const Duration(milliseconds: 450));
    expect(methods, [
      'titlebarDoubleClick',
    ], reason: 'a slow double-click setting counts 450 ms as a double-click');

    methods.clear();
    doubleClickInterval = const Duration(milliseconds: 200);
    await tester.pump(const Duration(milliseconds: 100));
    await doubleClick(tester, at, gap: const Duration(milliseconds: 450));
    expect(
      methods,
      isEmpty,
      reason: 'a fast setting does not join two presses 450 ms apart',
    );
  });

  testWidgets('a held click still pairs on its press time', (tester) async {
    await tester.pumpWidget(area());
    final at = tester.getCenter(find.byType(MacWindowDragArea));
    doubleClickInterval = const Duration(milliseconds: 350);
    await doubleClick(
      tester,
      at,
      gap: const Duration(milliseconds: 300),
      firstHold: const Duration(milliseconds: 250),
    );
    expect(methods, [
      'titlebarDoubleClick',
    ], reason: 'the presses are 300 ms apart however long the first was held');

    methods.clear();
    doubleClickInterval = const Duration(milliseconds: 200);
    await tester.pump(const Duration(milliseconds: 100));
    await doubleClick(
      tester,
      at,
      gap: const Duration(milliseconds: 300),
      firstHold: const Duration(milliseconds: 250),
    );
    expect(methods, isEmpty);
  });

  testWidgets('presses far apart are not a double-click', (tester) async {
    await tester.pumpWidget(area());
    final at = tester.getCenter(find.byType(MacWindowDragArea));
    await click(tester, at, Duration.zero);
    await tester.pump(const Duration(milliseconds: 50));
    await click(
      tester,
      at + const Offset(40, 0),
      const Duration(milliseconds: 50),
    );
    await tester.pumpAndSettle();
    expect(methods, isEmpty);
  });

  testWidgets('right-clicks are not a double-click', (tester) async {
    await tester.pumpWidget(area());
    final at = tester.getCenter(find.byType(MacWindowDragArea));
    await click(tester, at, Duration.zero, buttons: kSecondaryButton);
    await tester.pump(const Duration(milliseconds: 50));
    await click(
      tester,
      at,
      const Duration(milliseconds: 50),
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
    expect(methods, isEmpty);
  });

  for (final (name, buttons) in [
    ('a right', kSecondaryButton),
    ('a middle', kMiddleMouseButton),
  ]) {
    testWidgets('$name press then a click is not a double-click', (
      tester,
    ) async {
      await tester.pumpWidget(area());
      final at = tester.getCenter(find.byType(MacWindowDragArea));
      await click(tester, at, Duration.zero, buttons: buttons);
      await tester.pump(const Duration(milliseconds: 50));
      await click(tester, at, const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(methods, isEmpty);
    });
  }

  testWidgets('measures the event timeline, not the wall clock', (
    tester,
  ) async {
    await tester.pumpWidget(area());
    final at = tester.getCenter(find.byType(MacWindowDragArea));
    doubleClickInterval = const Duration(milliseconds: 100);
    await click(tester, at, Duration.zero);
    await tester.pump(const Duration(milliseconds: 50));
    await click(tester, at, const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(
      methods,
      isEmpty,
      reason:
          'the presses are 400 ms apart even though they arrived 50 ms '
          'apart in the frame',
    );
  });

  testWidgets('a drag breaks a pair', (tester) async {
    await tester.pumpWidget(area());
    final at = tester.getCenter(find.byType(MacWindowDragArea));
    await click(tester, at, Duration.zero);
    await tester.pump(const Duration(milliseconds: 50));
    final drag = await tester.startGesture(at);
    await drag.moveBy(const Offset(40, 0));
    await drag.up();
    await tester.pump(const Duration(milliseconds: 50));
    await click(tester, at, const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(methods, ['startDrag']);
  });

  testWidgets('a drag forgets the press it started from', (tester) async {
    await tester.pumpWidget(area());
    final at = tester.getCenter(find.byType(MacWindowDragArea));
    final drag = await tester.startGesture(at);
    await drag.moveBy(const Offset(40, 0));
    await drag.up();
    await tester.pump(const Duration(milliseconds: 50));
    await click(tester, at, const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
    expect(methods, ['startDrag']);
  });

  testWidgets('a second press that becomes a drag does not act', (
    tester,
  ) async {
    await tester.pumpWidget(area());
    final at = tester.getCenter(find.byType(MacWindowDragArea));
    await click(tester, at, Duration.zero);
    await tester.pump(const Duration(milliseconds: 50));
    final drag = await tester.startGesture(at);
    await drag.moveBy(const Offset(40, 0));
    await drag.up();
    await tester.pumpAndSettle();
    expect(methods, ['startDrag']);
  });

  testWidgets('a third click does not zoom again', (tester) async {
    await tester.pumpWidget(area());
    final at = tester.getCenter(find.byType(MacWindowDragArea));
    for (final ms in [0, 50, 100]) {
      await click(tester, at, Duration(milliseconds: ms));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(methods, [
      'titlebarDoubleClick',
    ], reason: 'a triple click is one double-click, as on a title bar');
  });

  testWidgets('a control in the drag area answers at once and does not zoom', (
    tester,
  ) async {
    var pressed = 0;
    await tester.pumpWidget(
      area(
        child: Center(
          child: TextButton(
            onPressed: () => pressed++,
            child: const Text('Go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Go'));
    await tester.pump();
    expect(pressed, 1, reason: 'the double-click must not hold the tap');
    expect(methods, isEmpty);

    await tester.tap(find.text('Go'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    expect(pressed, 3);
    expect(methods, isEmpty);
  });

  testWidgets('nothing is sent while the window is not set up', (tester) async {
    MacWindow.enabled = false;
    await tester.pumpWidget(area());
    await doubleClick(tester, tester.getCenter(find.byType(MacWindowDragArea)));
    expect(methods, isEmpty);
  });

  testWidgets('a double-click on the toolbar title asks for the action', (
    tester,
  ) async {
    await tester.pumpWidget(
      area(
        child: const Center(child: MacToolbarTitle(title: 'Chat')),
      ),
    );
    await doubleClick(tester, tester.getCenter(find.text('Chat')));
    expect(methods, ['titlebarDoubleClick']);
  });

  testWidgets('a double-click on a plain subtitle asks for the action', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 600,
              child: MacToolbar(title: 'Memory', subtitle: 'default'),
            ),
          ),
        ),
      ),
    );
    await doubleClick(tester, tester.getCenter(find.text('default')));
    expect(methods, ['titlebarDoubleClick']);
  });

  testWidgets('a double-click on the working subtitle asks for the action', (
    tester,
  ) async {
    await tester.pumpWidget(
      area(
        child: const Center(
          child: MacToolbarTitle(
            title: 'Chat',
            subtitle: 'work · model',
            subtitleBuilder: _subtitle,
          ),
        ),
      ),
    );
    await doubleClick(
      tester,
      tester.getCenter(find.byType(MacToolbarSubtitle)),
    );
    expect(methods, ['titlebarDoubleClick']);
  });

  testWidgets('a double-click on the bot screen header asks for the action', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHermesDarkTheme(platform: TargetPlatform.macOS),
        home: Material(
          color: Colors.black,
          child: Align(
            alignment: Alignment.topLeft,
            child: BotScreenViewerHeader(
              profile: 'research',
              control: 'Hermes is in control',
              inControl: false,
              action: null,
              presentation: BotScreenViewerPresentation.page,
              onClose: () {},
            ),
          ),
        ),
      ),
    );
    await doubleClick(tester, tester.getCenter(find.text('research')));
    expect(methods, ['titlebarDoubleClick']);
  });

  testWidgets('the drag area adds no tap action for screen readers', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 600, child: MacToolbar(title: 'Chat')),
          ),
        ),
      ),
    );
    final node = tester.getSemantics(find.text('Chat'));
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
    semantics.dispose();
  });

  for (final border in [false, true]) {
    testWidgets('a toolbar with border: $border passes the double-click', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 600,
                child: MacToolbar(title: 'Chat', border: border),
              ),
            ),
          ),
        ),
      );
      final bar = tester.getRect(find.byType(MacToolbar));
      expect(bar.height, 52);
      await doubleClick(tester, Offset(bar.right - 30, bar.center.dy));
      expect(methods, ['titlebarDoubleClick']);
    });
  }

  test('the runner performs it in the main window and in a window', () {
    final swift = File('macos/Runner/MainFlutterWindow.swift')
        .readAsStringSync();
    final dart = File('lib/src/macos/mac_window.dart').readAsStringSync();
    expect(
      RegExp(r'case "titlebarDoubleClick":').allMatches(swift),
      hasLength(2),
      reason: 'the main window and every conversation window answer it',
    );
    expect(
      dart,
      contains("invokeMethod<void>('titlebarDoubleClick')"),
      reason: 'Dart and Swift name the same channel method',
    );
    expect(
      RegExp(r'case "Minimize":\s*window\.performMiniaturize\(nil\)')
          .hasMatch(swift),
      isTrue,
    );
    expect(RegExp(r'case "None":\s*break').hasMatch(swift), isTrue);
    expect(
      RegExp(r'default:\s*window\.performZoom\(nil\)').hasMatch(swift),
      isTrue,
    );
    expect(
      RegExp(r'guard !window\.styleMask\.contains\(\.fullScreen\)')
          .hasMatch(swift),
      isTrue,
      reason: 'full screen has no title bar to double-click',
    );
  });
}

Widget _subtitle(BuildContext context, Widget text) =>
    const MacToolbarSubtitle(profile: 'work', model: 'model');
