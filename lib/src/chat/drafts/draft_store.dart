import 'package:characters/characters.dart';

import 'draft_scope.dart';

/// The longest draft kept, counted in grapheme clusters so an emoji is one.
const kMaxDraftCharacters = 20000;

/// How many chats keep a draft under one account. The least recently written
/// draft goes when one more chat gets a draft.
const kMaxStoredDrafts = 50;

class DraftStorageException implements Exception {
  const DraftStorageException(this.reason);
  final String reason;
  @override
  String toString() => 'DraftStorageException($reason)';
}

/// Whether [text] fits a stored draft.
bool draftFits(String text) => text.characters.length <= kMaxDraftCharacters;

/// The composer drafts of the chats of one server and account, held on the
/// device and nowhere else.
abstract interface class DraftStore {
  /// The chat's stored draft, or null when it has none or the row cannot be
  /// read.
  Future<String?> read(DraftScope scope);

  /// Stores [text] for [scope], replacing an earlier draft. Empty text deletes
  /// the draft. Text over [kMaxDraftCharacters] is not stored.
  Future<void> write(DraftScope scope, String text);

  /// Forgets one chat's draft.
  Future<void> delete(DraftScope scope);

  /// Forgets every draft of the account [scope] names.
  Future<void> deleteAccount(DraftScope scope);

  /// Forgets every draft of the server [serverKey] names, under every account.
  Future<void> deleteServer(String serverKey);
}
