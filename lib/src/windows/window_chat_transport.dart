import 'package:stream_channel/stream_channel.dart';

import '../api/hermes_api_client.dart';
import '../chat/gateway/gateway_connection.dart';
import '../chat/gateway/hermes_gateway_transport.dart';
import '../chat/reasoning_settings.dart';

/// The transport a conversation window or the quick panel runs its chats on:
/// its own socket, with the main window's headers, and the app's reasoning
/// choice, so a turn in a window asks for the display like the main window's.
HermesGatewayTransport windowChatTransport({
  required String baseUrl,
  required bool authRequired,
  required HermesApiClient api,
  required ReasoningSettings reasoning,
  Future<StreamChannel<String>> Function(Uri uri) open = openWebSocket,
}) => HermesGatewayTransport(
  connect: hermesGatewayConnect(
    baseUrl: baseUrl,
    authRequired: authRequired,
    api: api,
    open: open,
  ),
  showReasoning: reasoning.streamChoice,
);
