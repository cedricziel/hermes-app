/// What the user already chose from an options part, in memory only.
///
/// A choice is a receipt, not stored content: it survives a row that scrolls
/// out of the list and back, and is gone when the chat screen is. Keys are the
/// message scope and the call key, never shown or logged. A call without an id
/// uses its position in the run, so two messages whose ids are both empty can
/// share a key for the same position; the tool-call expansion store has the
/// same limit.
class ChatPartReceipts {
  final _chosen = <String, String>{};
  String? _profile;
  String? _chatId;
  var _following = false;

  String? choiceFor(String key) => _chosen[key];

  void record(String key, String label) => _chosen[key] = label;

  void clear() => _chosen.clear();

  bool get isEmpty => _chosen.isEmpty;

  /// Says which chat the receipts belong to, and forgets them when it is
  /// another profile or another chat id. A list re-read that rebuilds the
  /// thread object with the same id keeps them, as the tool-call store does.
  void follow({required String? profile, required String? chatId}) {
    if (_following && (profile != _profile || chatId != _chatId)) clear();
    _following = true;
    _profile = profile;
    _chatId = chatId;
  }
}
