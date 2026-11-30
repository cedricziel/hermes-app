/// What the user already chose from an options part, in memory only.
///
/// A choice is a receipt, not stored content: it survives a row that scrolls
/// out of the list and back, and is gone when the chat screen is. Keys are the
/// message scope and the call key, never shown or logged.
class ChatPartReceipts {
  final _chosen = <String, String>{};

  String? choiceFor(String key) => _chosen[key];

  void record(String key, String label) => _chosen[key] = label;

  void clear() => _chosen.clear();

  bool get isEmpty => _chosen.isEmpty;
}
