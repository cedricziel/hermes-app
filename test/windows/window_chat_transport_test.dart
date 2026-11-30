import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/api/hermes_api_client.dart';
import 'package:hermes_app/src/chat/reasoning_settings.dart';
import 'package:hermes_app/src/windows/window_chat_transport.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/fake_gateway.dart';
import '../support/fake_hermes_server.dart';

void main() {
  late FakeGateway gateway;
  late FakeHermesServer dashboard;
  late ReasoningSettings reasoning;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({
          'hermes.chat.stream_reasoning': false,
        });
    gateway = FakeGateway();
    dashboard = FakeHermesServer()
      ..on('POST', '/api/auth/ws-ticket', {'ticket': 'ticket-1'});
    reasoning = ReasoningSettings(prefs: SharedPreferencesAsync());
  });

  tearDown(() => reasoning.dispose());

  test('a window chat asks for the saved display choice', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({
          'hermes.chat.stream_reasoning': false,
        });
    gateway.turn = (g, sid) => g.event('message.complete', sid, {
      'text': 'Hello',
      'status': 'complete',
    });

    final transport = windowChatTransport(
      baseUrl: 'http://hermes.test',
      authRequired: true,
      api: HermesApiClient(dashboard.dio()),
      reasoning: reasoning,
      open: (_) => gateway.connect(),
    );
    addTearDown(transport.close);

    await transport.send(text: 'hi').toList();

    final set = gateway.requests.firstWhere(
      (r) =>
          r['method'] == 'config.set' &&
          (r['params'] as Map)['key'] == 'reasoning',
    );
    expect((set['params'] as Map)['value'], 'hide');
  });
}
