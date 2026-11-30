import '../chat_models.dart';
import '../tool_result.dart';
import 'chat_data_part.dart';

/// How a tool result's `ui` payload ended up.
enum ChatDataPartOutcome {
  /// A part was parsed and has a view.
  rendered,

  /// A part parsed but nothing could be drawn, so the generic card shows.
  fallback,

  /// The payload was not a valid part, so the generic card shows.
  invalid,
}

/// What a tool call's result holds for the structured-result channel.
class ChatDataPartResolution {
  const ChatDataPartResolution({
    this.part,
    this.type = 'unknown',
    this.outcome,
  });

  /// The parsed part, or null when there is nothing to draw.
  final ChatDataPart? part;

  /// The part type the payload named, one of the six, or `unknown`.
  final String type;

  /// How the payload ended up; null for a call with no `ui` object at all, so
  /// an ordinary tool call records nothing.
  final ChatDataPartOutcome? outcome;

  /// Whether the call carries a valid part (not necessarily a drawable one).
  bool get hasPart => part != null;
}

const _types = {'card', 'facts', 'table', 'options', 'progress', 'link'};

/// Reads the structured part a tool call's result carries.
///
/// The ingress is the tool result object itself: Hermes, an MCP server, a
/// plugin or a skill may put a `ui` object next to its ordinary result. A
/// failed, cancelled or still-running call gets no part; a malformed payload
/// is [ChatDataPartOutcome.invalid] and leaves the generic tool card in place.
ChatDataPartResolution resolveChatDataPart(ToolCall call) {
  if (call.preparing ||
      call.status == ToolCallStatus.error ||
      call.status == ToolCallStatus.cancelled ||
      call.status == ToolCallStatus.running) {
    return const ChatDataPartResolution();
  }
  final ui = toolResultMap(call)?['ui'];
  if (ui == null) return const ChatDataPartResolution();
  if (ui is! Map) {
    return const ChatDataPartResolution(outcome: ChatDataPartOutcome.invalid);
  }
  final declared = ui['type'];
  final type = declared is String && _types.contains(declared)
      ? declared
      : 'unknown';
  final part = ChatDataPart.parse(ui);
  return ChatDataPartResolution(
    part: part,
    type: type,
    outcome: part == null
        ? ChatDataPartOutcome.invalid
        : ChatDataPartOutcome.rendered,
  );
}
