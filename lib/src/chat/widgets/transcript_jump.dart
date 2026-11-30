import 'package:flutter/foundation.dart';

/// Asks the transcript to bring one message into view, for Find in
/// Conversation. The list reads the newest request and scrolls to it; the
/// notifier holds only message ids and never text.
class TranscriptJump extends ChangeNotifier {
  String? _messageId;

  /// The message the last request named, or null before the first one.
  String? get messageId => _messageId;

  /// Asks for [messageId] again even when it is the one before: listeners hear
  /// every call.
  void to(String messageId) {
    _messageId = messageId;
    notifyListeners();
  }
}
