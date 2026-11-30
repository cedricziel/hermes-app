import 'package:flutter/foundation.dart';

/// One chat's draft, under one server and one account.
///
/// The profile is part of it because a session id is only unique within one,
/// and the account because two accounts on one server hold different chats.
@immutable
class DraftScope {
  const DraftScope({
    required this.serverKey,
    required this.accountKey,
    required this.profile,
    required this.conversationId,
  });

  final String serverKey;
  final String accountKey;
  final String? profile;
  final String conversationId;

  Map<String, Object?> toJson() => {
    'server': serverKey,
    'account': accountKey,
    'profile': profile,
    'conversation': conversationId,
  };

  @override
  bool operator ==(Object other) =>
      other is DraftScope &&
      other.serverKey == serverKey &&
      other.accountKey == accountKey &&
      other.profile == profile &&
      other.conversationId == conversationId;

  @override
  int get hashCode =>
      Object.hash(serverKey, accountKey, profile, conversationId);

  @override
  String toString() =>
      'DraftScope(profile: $profile, conversation: $conversationId)';
}
