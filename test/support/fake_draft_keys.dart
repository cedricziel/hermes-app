import 'package:hermes_app/src/chat/drafts/draft_keys.dart';

class FakeDraftKeys implements DraftKeys {
  final values = <String, List<int>>{};
  bool unavailable = false;

  @override
  Future<List<int>?> read(String account) async {
    if (unavailable) throw StateError('Draft keys unavailable');
    return values[account];
  }

  @override
  Future<void> write(String account, List<int> key) async {
    if (unavailable) throw StateError('Draft keys unavailable');
    values[account] = key;
  }

  @override
  Future<void> delete(String account) async {
    if (unavailable) throw StateError('Draft keys unavailable');
    values.remove(account);
  }
}
