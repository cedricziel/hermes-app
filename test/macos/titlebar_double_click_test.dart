import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      return null;
    });
  });

  tearDown(() {
    MacWindow.enabled = false;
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
  }) async {
    await tester.tap(target, warnIfMissed: warnIfMissed);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(target, warnIfMissed: warnIfMissed);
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

  test('the runner performs it in the main window and in a window', () {
    final swift = File('macos/Runner/MainFlutterWindow.swift')
        .readAsStringSync();
    expect(
      RegExp(r'case "titlebarDoubleClick":').allMatches(swift),
      hasLength(2),
      reason: 'the main window and every conversation window answer it',
    );
    expect(swift, contains('AppleActionOnDoubleClick'));
    expect(swift, contains('performZoom'));
    expect(swift, contains('performMiniaturize'));
  });
}
