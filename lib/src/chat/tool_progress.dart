import 'package:flutter/foundation.dart' show ChangeNotifier;

/// What a running tool call reported about itself: an MCP server's
/// `notifications/progress`, relayed by Hermes as `tool.progress`.
///
/// [percent] is the server's own whole-number share, and the card shows a
/// percentage only when it is here. [progress] and [total] are kept as the
/// server stated them; nothing derives a share from them.
///
/// [message] is server-provided tool text. It is drawn in the chat only: it
/// never reaches a breadcrumb, span, log, notification or the watch, and
/// [toString] prints neither it nor an id.
class ToolProgress {
  const ToolProgress({
    required this.progress,
    this.total,
    this.percent,
    this.message,
  });

  final double progress;
  final double? total;
  final int? percent;
  final String? message;

  /// Whether the card has anything to draw for this report.
  bool get isEmpty => percent == null && message == null;

  @override
  bool operator ==(Object other) =>
      other is ToolProgress &&
      other.progress == progress &&
      other.total == total &&
      other.percent == percent &&
      other.message == message;

  @override
  int get hashCode => Object.hash(progress, total, percent, message);

  @override
  String toString() => 'ToolProgress';
}

/// One running call: its runtime session and Hermes' id for it, the pair the
/// controller identifies a call by (`tool_id` alone is not unique across the
/// sessions one controller follows).
typedef ToolProgressKey = ({String runtimeId, String toolId});

/// The latest report of each running tool call, by [ToolProgressKey], for the
/// cards that show them.
///
/// It lives beside the chat's messages, not in them: a report updates one
/// entry and notifies this store, so each mounted running card's progress
/// builder re-runs (the non-owners return a const `SizedBox.shrink()`) and one
/// line is laid out; the reply, its messages and the transcript are not
/// rebuilt. That keeps a frame that can arrive twice a second off the
/// chat-speed path.
///
/// Holds no text beyond what the widget draws, and nothing from it is logged.
class ToolProgressStore extends ChangeNotifier {
  final _latest = <ToolProgressKey, ToolProgress>{};

  /// What the call [toolId] of [runtimeId] last reported, or null when nothing
  /// is known for it.
  ToolProgress? forCall(String toolId, {String runtimeId = ''}) =>
      _latest[(runtimeId: runtimeId, toolId: toolId)];

  /// Records [progress] for the call [toolId] of [runtimeId]. A report that
  /// says the same as the last one notifies nobody, so a repeated frame costs
  /// no rebuild.
  void update(String toolId, ToolProgress progress, {String runtimeId = ''}) {
    if (toolId.isEmpty) return;
    final key = (runtimeId: runtimeId, toolId: toolId);
    if (_latest[key] == progress) return;
    _latest[key] = progress;
    notifyListeners();
  }

  /// Forgets the call [toolId] of [runtimeId]: it settled, or the report
  /// cannot be shown.
  void clearFor(String toolId, {String runtimeId = ''}) {
    if (_latest.remove((runtimeId: runtimeId, toolId: toolId)) == null) return;
    notifyListeners();
  }

  /// Forgets everything: following stopped, or the chat changed.
  void clear() {
    if (_latest.isEmpty) return;
    _latest.clear();
    notifyListeners();
  }

  bool get isEmpty => _latest.isEmpty;

  @override
  String toString() => 'ToolProgressStore(${_latest.length})';
}
