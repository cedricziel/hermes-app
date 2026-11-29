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

/// The latest report of each running tool call, by `tool_id`, for the cards
/// that show them.
///
/// It lives beside the chat's messages, not in them: a frame updates one entry
/// and the card that listens to this store redraws its progress line, while the
/// reply, its messages and the transcript stay as they were. That keeps a
/// frame that can arrive twice a second off the chat-speed path.
///
/// Holds no text beyond what the widget draws, and nothing from it is logged.
class ToolProgressStore extends ChangeNotifier {
  final _latest = <String, ToolProgress>{};

  /// What [toolId] last reported, or null when nothing is known for it.
  ToolProgress? forCall(String toolId) => _latest[toolId];

  /// Records [progress] for [toolId]. A report that says the same as the last
  /// one notifies nobody, so a repeated frame costs no rebuild.
  void update(String toolId, ToolProgress progress) {
    if (toolId.isEmpty) return;
    if (_latest[toolId] == progress) return;
    _latest[toolId] = progress;
    notifyListeners();
  }

  /// Forgets [toolId]: its call settled, or the report cannot be shown.
  void clearFor(String toolId) {
    if (_latest.remove(toolId) == null) return;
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
