import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_hermes_server.dart';
import 'support/pump_chat.dart';

/// The composer keeps taking what is typed after its field is rebuilt (a chat
/// is opened, the app comes back from another window), not only right after it
/// was clicked.
void main() {
  late FakeHermesServer server;

  setUp(() {
    server = FakeHermesServer()
      ..on(
        'GET',
        '/api/sessions',
        sessionListBody([
          sessionRow(id: 's1', title: 'Run failure', lastActive: 1780000600),
        ]),
      )
      ..on(
        'GET',
        '/api/sessions/s1/messages',
        messageListBody('s1', [messageRow(id: 1, role: 'user', content: 'hi')]),
      );
  });

  bool composerFocused(WidgetTester tester) =>
      tester.widget<EditableText>(composerField).focusNode.hasFocus;

  String composerText(WidgetTester tester) =>
      tester.widget<EditableText>(composerField).controller.text;

  testWidgets('a chat opened after launch keeps the composer typing', (
    tester,
  ) async {
    await pumpChatScreen(tester, server: server);
    expect(composerFocused(tester), isTrue);

    await openThread(tester, 'Run failure');
    expect(composerFocused(tester), isTrue);

    tester.testTextInput.enterText('still typing');
    await tester.pump();

    expect(composerText(tester), 'still typing');
  });

  testWidgets('typing continues after the app comes back', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    FocusManager.instance.listenToApplicationLifecycleChangesIfSupported();
    try {
      await pumpChatScreen(tester, server: server);
      await openThread(tester, 'Run failure');
      await tester.tap(composerField);
      await tester.pump();
      tester.testTextInput.enterText('hello');
      await tester.pump();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(composerFocused(tester), isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(composerFocused(tester), isTrue);

      tester.testTextInput.enterText('hello world');
      await tester.pump();

      expect(composerText(tester), 'hello world');
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('the composer shows the input again when the app resumes', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      await pumpChatScreen(tester, server: server);
      await openThread(tester, 'Run failure');
      await tester.tap(composerField);
      await tester.pump();
      expect(composerFocused(tester), isTrue);

      // The engine hid the text input while the app was away; the field kept
      // the focus.
      tester.testTextInput.hide();
      await tester.pump();
      expect(tester.testTextInput.isVisible, isFalse);
      expect(composerFocused(tester), isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(tester.testTextInput.isVisible, isTrue);
      tester.testTextInput.enterText('back');
      await tester.pump();
      expect(composerText(tester), 'back');
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
