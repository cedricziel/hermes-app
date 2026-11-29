import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/activity/widgets/mac_toolbar_subtitle.dart';
import 'package:hermes_app/src/chat/media/quick_look.dart'
    show doubleClickInterval;
import 'package:hermes_app/src/macos/mac_toolbar.dart';
import 'package:hermes_app/src/macos/mac_window.dart';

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

  Future<void> doubleClick(
    WidgetTester tester,
    Finder target, {
    bool warnIfMissed = true,
    Duration gap = const Duration(milliseconds: 50),
  }) async {
    await tester.tap(target, warnIfMissed: warnIfMissed);
    await tester.pump(gap);
    await tester.tap(target, warnIfMissed: warnIfMissed);
    await tester.pumpAndSettle();
  }

  /// A press held for [firstHold], then [gap] of nothing, then a press held
  /// for [secondHold], as the system counts presses and not releases.
  Future<void> twoPresses(
    WidgetTester tester, {
    required Duration firstHold,
    required Duration gap,
    required Duration secondHold,
  }) async {
    final at = tester.getCenter(find.byType(MacWindowDragArea));
    var gesture = await tester.startGesture(at);
    await tester.pump(firstHold);
    await gesture.up();
    await tester.pump(gap);
    gesture = await tester.startGesture(at);
    await tester.pump(secondHold);
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('a double-click on empty title bar room asks for the action', (
    tester,
  ) async {
    await tester.pumpWidget(area());
    await doubleClick(tester, find.byType(MacWindowDragArea));
    expect(methods, ['titlebarDoubleClick']);
  });

  testWidgets('a single click does not', (tester) async {
    await tester.pumpWidget(area());
    await tester.tap(find.byType(MacWindowDragArea));
    await tester.pumpAndSettle();
    expect(methods, isEmpty);
  });

  testWidgets('the system double-click time decides, not a fixed one', (
    tester,
  ) async {
    await tester.pumpWidget(area());
    doubleClickInterval = const Duration(milliseconds: 900);
    await doubleClick(
      tester,
      find.byType(MacWindowDragArea),
      gap: const Duration(milliseconds: 450),
    );
    expect(methods, [
      'titlebarDoubleClick',
    ], reason: 'a slow double-click setting counts 450 ms as a double-click');

    methods.clear();
    doubleClickInterval = const Duration(milliseconds: 200);
    await doubleClick(
      tester,
      find.byType(MacWindowDragArea),
      gap: const Duration(milliseconds: 450),
    );
    expect(
      methods,
      isEmpty,
      reason: 'a fast setting does not join two presses 450 ms apart',
    );
  });

  testWidgets('counts from press to press, not from release to release', (
    tester,
  ) async {
    await tester.pumpWidget(area());
    doubleClickInterval = const Duration(milliseconds: 100);
    await twoPresses(
      tester,
      firstHold: const Duration(milliseconds: 250),
      gap: const Duration(milliseconds: 50),
      secondHold: Duration.zero,
    );
    expect(
      methods,
      isEmpty,
      reason: 'the presses are 300 ms apart even though the releases are 50',
    );

    doubleClickInterval = const Duration(milliseconds: 400);
    await twoPresses(
      tester,
      firstHold: const Duration(milliseconds: 250),
      gap: const Duration(milliseconds: 50),
      secondHold: Duration.zero,
    );
    expect(methods, ['titlebarDoubleClick']);
  });

  testWidgets('presses far apart are not a double-click', (tester) async {
    await tester.pumpWidget(area());
    final at = tester.getCenter(find.byType(MacWindowDragArea));
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(at + const Offset(40, 0));
    await tester.pumpAndSettle();
    expect(methods, isEmpty);
  });

  testWidgets('right-clicks are not a double-click', (tester) async {
    await tester.pumpWidget(area());
    final at = tester.getCenter(find.byType(MacWindowDragArea));
    for (var i = 0; i < 2; i++) {
      await tester.tapAt(at, buttons: kSecondaryButton);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(methods, isEmpty);
  });

  testWidgets('a drag forgets the press it started from', (tester) async {
    await tester.pumpWidget(area());
    final at = tester.getCenter(find.byType(MacWindowDragArea));
    final drag = await tester.startGesture(at);
    await drag.moveBy(const Offset(40, 0));
    await drag.up();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(methods, ['startDrag']);
  });

  testWidgets('a second press that becomes a drag does not act', (
    tester,
  ) async {
    await tester.pumpWidget(area());
    final at = tester.getCenter(find.byType(MacWindowDragArea));
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 50));
    final drag = await tester.startGesture(at);
    await drag.moveBy(const Offset(40, 0));
    await drag.up();
    await tester.pumpAndSettle();
    expect(methods, ['startDrag']);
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

    await doubleClick(tester, find.text('Go'));
    expect(pressed, 3);
    expect(methods, isEmpty);
  });

  testWidgets('nothing is sent while the window is not set up', (tester) async {
    MacWindow.enabled = false;
    await tester.pumpWidget(area());
    await doubleClick(tester, find.byType(MacWindowDragArea));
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
    await doubleClick(tester, find.text('Chat'), warnIfMissed: false);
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
    final at = tester.getCenter(find.text('default'));
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(at);
    await tester.pumpAndSettle();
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
    await tester.tapAt(tester.getCenter(find.byType(MacToolbarSubtitle)));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(tester.getCenter(find.byType(MacToolbarSubtitle)));
    await tester.pumpAndSettle();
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
      await tester.tapAt(Offset(bar.right - 30, bar.center.dy));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(Offset(bar.right - 30, bar.center.dy));
      await tester.pumpAndSettle();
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
