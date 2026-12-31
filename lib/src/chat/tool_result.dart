import 'dart:convert';

import '../memory/memory_tool_outcome.dart';
import 'chat_models.dart';
import 'report_chat_bug.dart';

/// How a tool call ended, read from what it returned: Hermes sends no status
/// of its own, live or in history.
///
/// A result is cancelled when the run was killed, which every Hermes executor
/// marks by ending the output with a bracketed "[Command interrupted]" or
/// "[execution interrupted]" line (Hermes' `is_interrupted_tool_result`). It
/// failed when it carries an `error`, or a shell command exited non-zero.
///
/// The `memory` tool (given as [name]) reports a full file as an error, but
/// nothing went wrong: Hermes usually makes room and tries again, so that
/// is a warning.
ToolCallStatus toolResultStatus(Object? result, {String name = ''}) {
  if (isInterruptedToolResult(result)) return ToolCallStatus.cancelled;
  if (result is! Map) return ToolCallStatus.completed;
  if (name == 'memory' &&
      MemoryToolOutcome.parse(result: result)?.kind == MemoryOutcomeKind.full) {
    return ToolCallStatus.warning;
  }
  final error = result['error'];
  if (error != null && error != '' && error != false) {
    return ToolCallStatus.error;
  }
  final code = result['exit_code'];
  if (code is int && code != 0) return ToolCallStatus.error;
  return ToolCallStatus.completed;
}

final _interruptMarker = RegExp(
  r'^\[(?:command|execution) interrupted\b[^\n]*\]\s*$',
  caseSensitive: false,
);

/// Whether [result] has the shape of a killed run: the interrupt marker is
/// the last line of its output, and a JSON result also has a non-zero exit
/// code. The marker quoted inside a successful output is ordinary data.
bool isInterruptedToolResult(Object? result) {
  final String output;
  switch (result) {
    case String():
      output = result;
    case {'output': final String text}:
      final code = result['exit_code'];
      if (code == null || code == 0) return false;
      output = text;
    default:
      return false;
  }
  final lines = output.trimRight().split('\n');
  return _interruptMarker.hasMatch(lines.last);
}

/// The text of a result's `error` field, when it has one.
String toolResultError(Object? result) => switch (result) {
  {'error': final String error} => error.trim(),
  _ => '',
};

/// A result as the card shows it: a string as it is, an object's `output` when
/// it has one (the rest is bookkeeping such as the exit code), and any other
/// object as JSON.
String toolResultText(Object? result) {
  if (result == null) return '';
  if (result is String) return result;
  if (result is Map && result['output'] is String) {
    return result['output'] as String;
  }
  try {
    return const JsonEncoder.withIndent('  ').convert(result);
  } on Object catch (error, stack) {
    reportChatBug(error, stack, 'a tool result encode');
    return result.toString();
  }
}

/// What a call's result is as JSON, for the views that read its keys: the
/// decoded [ToolCall.resultData] when it is an object or a list, else the
/// JSON that [ToolCall.resultData] or [ToolCall.result] holds as text (live,
/// a result may reach a view as a string). Null for a text that is not JSON
/// and a call with no result.
Object? toolResultJson(ToolCall call) {
  final data = call.resultData;
  if (data is Map || data is List) return data;
  // A JSON text can arrive as the result data itself (live) or as the
  // result text.
  final text = data is String ? data : call.result;
  if (data != null && data is! String || text.isEmpty) return null;
  try {
    return jsonDecode(text);
  } on FormatException {
    return null;
  }
}

/// The object a call's result is, for the views that read its keys: see
/// [toolResultJson]. Null for a list, a text that is not JSON and a call with
/// no result.
Map<String, Object?>? toolResultMap(ToolCall call) {
  final json = toolResultJson(call);
  return json is Map ? json.cast<String, Object?>() : null;
}
