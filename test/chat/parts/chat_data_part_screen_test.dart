import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/app_lock/app_lock_controller.dart';
import 'package:hermes_app/src/chat/chat_transport.dart';
import 'package:hermes_app/src/chat/widgets/chat_thread_view.dart';
import 'package:hermes_app/src/share/share_controller.dart';
import 'package:hermes_app/src/share/shared_item.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/attachment_fixtures.dart';
import '../../support/fake_chat_transport.dart';
import '../../support/fake_device_authenticator.dart';
import '../../support/fake_hermes_server.dart';
import '../../support/fake_share_inbox.dart';
import '../../support/pump_chat.dart';
import '../../support/tooltip_finder.dart';

const _options = {
  'type': 'options',
  'prompt': 'Retry the build?',
  'options': [
    {'id': 'retry', 'label': 'Retry'},
    {'id': 'skip', 'label': 'Skip'},
  ],
};

/// Pumps a chat, sends one prompt and finishes its turn with a tool call that
/// returns the options part, leaving the part in the transcript.
Future<FakeChatTransport> _openOptions(
  WidgetTester tester, {
  ShareController? share,
  AppLockController? lock,
}) async {
  final server = FakeHermesServer()
    ..on('GET', '/api/sessions', sessionListBody(const []));
  final transport = FakeChatTransport();
  await pumpChatScreen(
    tester,
    server: server,
    transport: transport,
    providers: [
      if (share != null)
        ChangeNotifierProvider<ShareController>.value(value: share),
      if (lock != null)
        ChangeNotifierProvider<AppLockController>.value(value: lock),
    ],
  );
  await tester.enterText(composerField, 'render the build');
  await tester.pump();
  await tester.tap(find.byIcon(Icons.arrow_upward));
  await tester.pump();
  final turn = transport.sends.single;
  turn.emit(const ToolStarted(id: 't1', name: 'plugin_render', summary: ''));
  turn.emit(
    ToolFinished(
      id: 't1',
      name: 'plugin_render',
      resultData: {'ui': _options},
      result: jsonEncode({'ui': _options}),
    ),
  );
  turn.emit(const ReplyCompleted('Done.'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  return transport;
}

Future<void> _settleSend(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets(
    'one tap sends one prompt, leaves a receipt and keeps the draft',
    (tester) async {
      final transport = await _openOptions(tester);

      await tester.enterText(composerField, 'Retry');
      await tester.pump();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Retry'));
      await _settleSend(tester);

      expect(transport.sends, hasLength(2));
      expect(transport.sends.last.text, 'Retry');
      expect(find.text('Sent'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Retry'), findsNothing);
      expect(
        tester.widget<EditableText>(composerField).controller.text,
        'Retry',
        reason: 'the part did not send the composer draft',
      );
    },
  );

  testWidgets('a second tap after acceptance sends nothing', (tester) async {
    final transport = await _openOptions(tester);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Retry'));
    await _settleSend(tester);
    expect(transport.sends, hasLength(2));

    // A live control again would send a second prompt; a receipt does not.
    final again = find.widgetWithText(OutlinedButton, 'Retry');
    if (again.evaluate().isNotEmpty) {
      await tester.tap(again);
      await _settleSend(tester);
      // The first choice's turn is still running. Finish it, so a second
      // choice that was queued would go out and show up as a third send.
      transport.sends.last.emit(const ReplyCompleted('Done.'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(transport.sends, hasLength(2));
    expect(find.text('Sent'), findsOneWidget);
  });

  testWidgets('a choice carries no draft attachments and keeps them', (
    tester,
  ) async {
    final file = writeTemp(tempDir('chat_data_part'), 'report.pdf', [1, 2, 3]);
    final report = SharedFile(path: file.path, name: 'report.pdf');
    final inbox = FakeShareInbox();
    final share = ShareController(inbox);
    await share.start();
    final transport = await _openOptions(tester, share: share);

    inbox.emit([report]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.tooltip('Remove report.pdf'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Retry'));
    await _settleSend(tester);

    expect(transport.sends, hasLength(2));
    expect(transport.sends.last.attachments, isEmpty);
    expect(find.tooltip('Remove report.pdf'), findsOneWidget);
  });

  testWidgets('App Lock turns the choices off and sends nothing', (
    tester,
  ) async {
    final lock = _Lock();
    addTearDown(lock.dispose);
    final transport = await _openOptions(tester, lock: lock);

    lock.covered = true;
    await tester.pump();

    expect(find.text('A choice can\'t be sent from here.'), findsOneWidget);
    final button = find.widgetWithText(OutlinedButton, 'Retry');
    expect(button, findsOneWidget);
    await tester.tap(button);
    await _settleSend(tester);
    expect(transport.sends, hasLength(1));

    lock.covered = false;
    await tester.pump();
    expect(find.text('A choice can\'t be sent from here.'), findsNothing);
  });

  testWidgets('a choice receipt is dropped for another chat', (tester) async {
    final server = FakeHermesServer()
      ..on(
        'GET',
        '/api/sessions',
        sessionListBody([
          sessionRow(id: 's1', title: 'First', lastActive: 1780000200),
          sessionRow(id: 's2', title: 'Second', lastActive: 1780000100),
        ]),
      )
      ..on(
        'GET',
        '/api/sessions/s1/messages',
        messageListBody('s1', [
          messageRow(id: 1, role: 'user', content: 'One'),
        ]),
      )
      ..on(
        'GET',
        '/api/sessions/s2/messages',
        messageListBody('s2', [
          messageRow(id: 2, role: 'user', content: 'Two'),
        ]),
      );
    await pumpChatScreen(tester, server: server);
    await openThread(tester, 'First');

    final receipts = tester
        .widget<ChatThreadView>(find.byType(ChatThreadView))
        .partReceipts!;
    receipts.record('k', 'Retry');

    await openThread(tester, 'Second');
    expect(receipts.choiceFor('k'), isNull);
  });
}

/// An [AppLockController] whose covered state a test sets.
class _Lock extends AppLockController {
  _Lock() : super(authenticator: FakeDeviceAuthenticator());

  var _covered = false;

  @override
  bool get covered => _covered;

  set covered(bool value) {
    _covered = value;
    notifyListeners();
  }
}
