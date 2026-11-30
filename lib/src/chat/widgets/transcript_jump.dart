import 'package:flutter/foundation.dart';

/// Asks the transcript to bring one message into view, for Find in
/// Conversation. The list reads the newest request and scrolls to it; the
/// notifier holds only message ids and never text.
class TranscriptJump extends ChangeNotifier {
  String? _messageId;
  int _requests = 0;

  /// The message the last request named, or null before the first one.
  String? get messageId => _messageId;

  /// How many requests were made, so the same id asked for twice runs twice.
  int get requests => _requests;

  void to(String messageId) {
    _messageId = messageId;
    _requests++;
    notifyListeners();
  }
}
