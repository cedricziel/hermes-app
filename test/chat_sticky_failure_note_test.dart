import 'package:material_ui/material_ui.dart';
import 'package:flutter_chat_core/flutter_chat_core.dart' show TextMessage;
import 'package:flutter_chat_ui/flutter_chat_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/auth/auth_controller.dart';
import 'package:hermes_app/src/chat/chat_message_kinds.dart';
import 'package:hermes_app/src/chat/chat_screen.dart';
import 'package:hermes_app/src/chat/chat_transport.dart';
import 'package:hermes_app/src/chat/gateway/gateway_rpc_client.dart'
    show GatewayRpcException;
import 'package:hermes_app/src/chat/hermes_chat_repository.dart';
import 'package:hermes_app/src/share/share_controller.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/fake_chat_transport.dart';
import 'support/fake_hermes_server.dart';
import 'support/fake_share_inbox.dart';
import 'support/pump_chat.dart' show composerField, openThread;

/// A live reply the client settled as failed (its stream ended without a
/// completion) keeps its failure note unless a later completion, or a pick-up
/// that finds the finished turn, clears it. One failure is one note.
const _failedText = 'Something went wrong. Try sending it again.';

void main() {
  late FakeHermesServer server;
  late FakeChatTransport transport;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    server = FakeHermesServer();
    transport = FakeChatTransport();
    server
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
        messageListBody('s1', [
          messageRow(id: 1, role: 'user', content: 'Why did the run fail?'),
          messageRow(id: 2, role: 'assistant', content: 'A connection reset.'),
        ]),
      );
  });

  /// Opens the stored chat, ready for a prompt.
  Future<void> openChat(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthController>(
            create: (_) => AuthController(),
          ),
          ChangeNotifierProvider<ShareController>(
            create: (_) => ShareController(FakeShareInbox()),
          ),
        ],
        child: MaterialApp(
          builder: (_, child) => AppThemeScopes(child: child!),
          theme: buildHermesLightTheme(),
          home: ChatScreen(
            repository: HermesChatRepository(server.client().raw),
            transport: transport,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openThread(tester, 'Run failure');
  }

  /// Sends [text] through the composer and returns its reply stream.
  Future<FakeSend> sendPrompt(WidgetTester tester, String text) async {
    await tester.enterText(composerField, text);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward));
    await tester.pump();
    return transport.sends.last;
  }

  /// Ends the reply's stream without a completion, which the client settles as
  /// a generic failure.
  Future<void> failQuietly(WidgetTester tester, FakeSend send) async {
    send
      ..emit(const ReplyDelta('Half an ans'))
      ..finish();
    await tester.pump();
  }

  Finder inTranscript(String text) => find.descendant(
    of: find.byType(Chat),
    matching: find.textContaining(text, findRichText: true),
  );

  List<Object> transcriptMessages(WidgetTester tester) =>
      tester.widget<Chat>(find.byType(Chat)).chatController.messages;

  testWidgets('a failed reply that a later completion proves finished drops '
      'its failure note and keeps the answer', (tester) async {
    await openChat(tester);
    final send = await sendPrompt(tester, 'Any news?');
    await failQuietly(tester, send);
    expect(inTranscript(_failedText), findsOneWidget);

    transport.followUpStreams['s1']!.emit(const ReplyCompleted('It finished.'));
    await tester.pump();

    expect(inTranscript(_failedText), findsNothing);
    expect(inTranscript('It finished.'), findsOneWidget);
    final last = transcriptMessages(tester).last as TextMessage;
    // The failure note went; the reply settled, so only its time is left.
    expect(last.metadata?[kMetaFailure], isNull);
    expect(last.metadata?[kMetaFinishedAt], isA<DateTime>());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a later failed completion does not add a second failure note', (
    tester,
  ) async {
    await openChat(tester);
    final send = await sendPrompt(tester, 'Any news?');
    await failQuietly(tester, send);

    transport.followUpStreams['s1']!.emit(
      const ReplyCompleted('Boom', failed: true),
    );
    await tester.pump();

    expect(inTranscript(_failedText), findsOneWidget);
    expect(inTranscript('Boom'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a withdrawn send gives its failed reply back its completion', (
    tester,
  ) async {
    await openChat(tester);
    final send = await sendPrompt(tester, 'Any news?');
    await failQuietly(tester, send);

    final stop = await sendPrompt(tester, 'stop');
    stop
      ..emit(const PromptAccepted(PromptAccepted.voiceStopped))
      ..finish();
    await tester.pump();

    transport.followUpStreams['s1']!.emit(const ReplyCompleted('It finished.'));
    await tester.pump();

    expect(inTranscript(_failedText), findsNothing);
    expect(inTranscript('It finished.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a completion does not fill a reply the server refused', (
    tester,
  ) async {
    await openChat(tester);
    final send = await sendPrompt(tester, 'Any news?');
    send.fail(const GatewayRpcException(4000, 'refused'));
    await tester.pump();
    expect(inTranscript(_failedText), findsOneWidget);

    transport.followUpStreams['s1']!.emit(
      const ReplyCompleted('An answer of another turn.'),
    );
    await tester.pump();

    expect(inTranscript(_failedText), findsOneWidget);
    expect(inTranscript('An answer of another turn.'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });
}
