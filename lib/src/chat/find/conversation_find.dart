import 'dart:math' as math;

import 'package:characters/characters.dart';

import '../../files/widgets/safe_path_text.dart' show safePathText;
import '../chat_models.dart';

/// The longest query Find in Conversation searches, in characters.
const kConversationFindQueryMax = 200;

/// The longest snippet a hit shows, in characters.
const kConversationFindSnippetMax = 120;

/// How much of a snippet sits before the first hit, in characters.
const kConversationFindSnippetLead = 60;

/// One message of the open chat that matches, with the line the surface shows.
class ConversationFindHit {
  const ConversationFindHit({
    required this.messageId,
    required this.role,
    required this.snippet,
  });

  final String messageId;
  final ChatRole role;

  /// The message's text around the first hit, at most
  /// [kConversationFindSnippetMax] characters, with `…` where the text was
  /// cut, made safe to show.
  final String snippet;
}

/// What Find in Conversation found in the messages the open chat has loaded.
class ConversationFindResults {
  const ConversationFindResults({required this.query, required this.hits});

  static const none = ConversationFindResults(query: '', hits: []);

  /// The query that was searched: trimmed and cut to
  /// [kConversationFindQueryMax]. Empty means nothing was searched.
  final String query;

  /// One hit per matching message, in transcript order.
  final List<ConversationFindHit> hits;

  int get count => hits.length;

  bool get isEmpty => hits.isEmpty;

  bool get searching => query.isNotEmpty;
}

/// Finds [rawQuery] in the text [messages] show, one hit per message, in
/// transcript order. Case-insensitive plain text; no tool arguments, tool
/// output, reasoning or request cards.
///
/// The query is normalized like the text: trimmed, runs of whitespace drawn
/// as one space, and cut to [kConversationFindQueryMax] characters. So a
/// pasted line break or a double space still matches. A blank query finds
/// nothing, so the surface shows no count for it.
///
/// Only what it is given is searched: the open chat's loaded messages.
ConversationFindResults findInConversation(
  Iterable<ChatMessage> messages,
  String rawQuery,
) {
  final query = _cappedQuery(rawQuery);
  if (query.isEmpty) return ConversationFindResults.none;
  final needle = query.toLowerCase();
  final hits = <ConversationFindHit>[];
  for (final message in messages) {
    for (final text in _shownText(message)) {
      final haystack = _collapseWhitespace(text);
      final index = haystack.toLowerCase().indexOf(needle);
      if (index < 0) continue;
      hits.add(
        ConversationFindHit(
          messageId: message.id,
          role: message.role,
          snippet: conversationFindSnippet(haystack, index),
        ),
      );
      break;
    }
  }
  return ConversationFindResults(query: query, hits: hits);
}

/// [rawQuery] made to match the way the text is searched: whitespace runs
/// drawn as one space, trimmed, and cut to [kConversationFindQueryMax]
/// characters (a cut never splits an emoji).
String _cappedQuery(String rawQuery) {
  final normalized = _collapseWhitespace(rawQuery);
  final characters = normalized.characters;
  if (characters.length <= kConversationFindQueryMax) return normalized;
  return characters.take(kConversationFindQueryMax).toString();
}

/// What the transcript shows of [message] as its own text: its bubble and the
/// prose it wrote before a tool call. Reasoning and tool data are not text a
/// message says.
Iterable<String> _shownText(ChatMessage message) sync* {
  final bubble = message.displayText ?? message.content;
  if (bubble.trim().isNotEmpty) yield bubble;
  for (final prose in message.sealedProse) {
    if (prose.text.trim().isNotEmpty) yield prose.text;
  }
}

/// [text] with each run of whitespace drawn as one space and the ends trimmed,
/// so a snippet reads as one line whatever the message's line breaks are.
String _collapseWhitespace(String text) =>
    text.replaceAll(RegExp(r'\s+'), ' ').trim();

/// The line a hit shows: up to [kConversationFindSnippetMax] characters of
/// [text] around the hit at [index], with `…` where the text was cut and
/// [safePathText]'s placeholders for characters that would reorder or hide the
/// line. A hit longer than the snippet (a very long query) shows its start.
String conversationFindSnippet(String text, int index) {
  if (index <= 0 && text.length <= kConversationFindSnippetMax) {
    return safePathText(text);
  }
  final start = math.max(0, index - kConversationFindSnippetLead);
  final end = math.min(text.length, start + kConversationFindSnippetMax);
  final lead = start > 0 ? '…' : '';
  final tail = end < text.length ? '…' : '';
  return safePathText('$lead${text.substring(start, end)}$tail');
}
