import '../../chat_models.dart';
import '../../tool_result.dart';
import 'mcp_content.dart';

/// Reads the MCP call result a tool call returned, or null when it returned
/// none.
///
/// The ingress is the tool result object itself: an MCP server answers with a
/// CallToolResult, which Hermes passes on unchanged. A failed, cancelled or
/// still-running Hermes call is not read, and a result of another shape leaves
/// the card's own body. Nothing is fetched or stored; the parse is kept per
/// call, so a card rebuilt while it is open does not read the result again.
/// The image bytes it draws are decoded by the mounted view, never here.
McpContentResult? resolveMcpContent(ToolCall call) {
  if (call.preparing ||
      call.status == ToolCallStatus.error ||
      call.status == ToolCallStatus.cancelled ||
      call.status == ToolCallStatus.running) {
    return null;
  }
  return (_parsed[call] ??= _Parsed(
    parseMcpContent(toolResultJson(call)),
  )).result;
}

final _parsed = Expando<_Parsed>();

class _Parsed {
  const _Parsed(this.result);

  final McpContentResult? result;
}
