import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Every prompt library's key starts with this; the rest is a digest of the
/// server and the account, so neither appears in the preferences.
const String kPromptLibraryKeyPrefix = 'hermes.prompt_library.';

/// Which server and account one prompt library belongs to.
///
/// The two values are kept in memory for the session and never written as
/// they are: [storageKey] is a digest of both. A different account (or a
/// different server) therefore reads a different, empty library, and the app
/// deletes a scope's prompts when the user signs out or moves to another
/// server.
class PromptLibraryScope {
  const PromptLibraryScope({required this.serverKey, required this.accountKey});

  /// The connection's base URL, in memory only.
  final String serverKey;

  /// The signed-in owner's key (`windowSessionOwnerKey`), already a digest.
  final String accountKey;

  String get storageKey =>
      '$kPromptLibraryKeyPrefix${sha256.convert(utf8.encode('$serverKey\u0000$accountKey'))}';

  @override
  bool operator ==(Object other) =>
      other is PromptLibraryScope &&
      other.serverKey == serverKey &&
      other.accountKey == accountKey;

  @override
  int get hashCode => Object.hash(serverKey, accountKey);

  @override
  String toString() => 'PromptLibraryScope($accountKey)';
}

/// The library of the connection [serverUrl] with the signed-in [accountKey];
/// null until both are known, so nothing is read or written unnamed.
PromptLibraryScope? promptLibraryScopeFor({
  required String? serverUrl,
  required String? accountKey,
}) {
  if (serverUrl == null ||
      serverUrl.isEmpty ||
      accountKey == null ||
      accountKey.isEmpty) {
    return null;
  }
  return PromptLibraryScope(serverKey: serverUrl, accountKey: accountKey);
}
