import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/find/conversation_find.dart';

ChatMessage _message(
  String id,
  String content, {
  ChatRole role = ChatRole.assistant,
  String? displayText,
  List<SealedProse> sealed = const [],
  String reasoning = '',
  List<ToolCall> toolCalls = const [],
}) => ChatMessage(
  id: id,
  role: role,
  content: content,
  displayText: displayText,
  sealedProse: sealed,
  reasoning: reasoning,
  toolCalls: toolCalls,
  createdAt: DateTime(2026),
);

ToolCall _call(String path, String result) => ToolCall(
  id: 'call-1',
  name: 'read_file',
  summary: path,
  status: ToolCallStatus.completed,
  args: {'path': path},
  result: result,
);

void main() {
  group('findInConversation', () {
    test('matches regardless of case', () {
      final results = findInConversation([
        _message('a', 'The Release Notes are here'),
      ], 'release NOTES');
      expect(results.count, 1);
      expect(results.hits.single.messageId, 'a');
      expect(results.hits.single.role, ChatRole.assistant);
    });

    test('trims surrounding whitespace from the query', () {
      expect(
        findInConversation([_message('a', 'hello')], '   hello  ').count,
        1,
      );
      expect(
        findInConversation([_message('a', 'hello')], '   ').searching,
        isFalse,
      );
    });

    test('a blank query finds nothing and shows no count', () {
      final results = findInConversation([_message('a', 'hello')], '');
      expect(results.hits, isEmpty);
      expect(results.query, isEmpty);
      expect(results.searching, isFalse);
    });

    test('cuts the query to 200 characters', () {
      final long = '${'a' * 150}needle${'b' * 100}';
      final results = findInConversation([_message('a', long)], long);
      expect(results.query, hasLength(kConversationFindQueryMax));
      expect(results.query.endsWith('needle'), isFalse);
      // The cut query is what is searched.
      expect(results.count, 1);
    });

    test('does not search tool arguments, tool output or reasoning', () {
      final results = findInConversation([
        _message(
          'a',
          'An ordinary answer',
          reasoning: 'I should inspect the secret-token file',
          toolCalls: [_call('/srv/secret-token', 'secret-token: 42')],
        ),
      ], 'secret-token');
      expect(results.hits, isEmpty);
    });

    test('finds text in prose written before a tool call', () {
      final results = findInConversation([
        _message(
          'a',
          'Final words',
          sealed: [
            const SealedProse('Let me check the ledger', beforeToolCall: 0),
          ],
        ),
      ], 'LEDGER');
      expect(results.hits.single.messageId, 'a');
    });

    test('searches displayText instead of the submitted command', () {
      final results = findInConversation([
        _message(
          'a',
          '/help',
          role: ChatRole.user,
          displayText: 'Show the help',
        ),
      ], 'help');
      expect(results.count, 1);
      expect(
        findInConversation([
          _message('a', '/help', role: ChatRole.user, displayText: 'Shown'),
        ], 'help').hits,
        isEmpty,
      );
    });

    test('one hit per message, in transcript order', () {
      final results = findInConversation([
        _message(
          'first',
          'apple pie and apple tart',
          sealed: [
            const SealedProse('An apple before the tool', beforeToolCall: 0),
          ],
        ),
        _message('second', 'nothing'),
        _message('third', 'APPLE again'),
      ], 'apple');
      expect(results.hits.map((h) => h.messageId), ['first', 'third']);
      expect(results.count, 2);
    });

    test('a query with a double space or a newline still matches', () {
      final results = findInConversation([
        _message('a', 'release notes drafted'),
      ], 'release\n  notes');
      expect(results.count, 1);
      expect(results.query, 'release notes');
      expect(findInConversation([_message('a', 'x')], 'a\n\nb').count, 0);
    });

    test('the query is normalized before it is capped', () {
      final raw = '  ${'a ' * 150}needle  ';
      final results = findInConversation([
        _message('a', 'a ' * 150),
        _message('b', 'needle'),
      ], raw);
      expect(
        results.query.length,
        lessThanOrEqualTo(kConversationFindQueryMax),
      );
      expect(results.query.contains('\n'), isFalse);
      expect(results.query.contains('  '), isFalse);
    });

    test('snippets stay within 120 characters around the hit', () {
      final text = '${'x' * 300}needle${'y' * 300}';
      final results = findInConversation([_message('a', text)], 'needle');
      final snippet = results.hits.single.snippet;
      expect(snippet.contains('needle'), isTrue);
      expect(snippet.length, lessThanOrEqualTo(122));
      expect(snippet.startsWith('…'), isTrue);
      expect(snippet.endsWith('…'), isTrue);
    });

    test('a hit longer than a snippet is cut to the snippet bound too', () {
      final needle = 'n' * kConversationFindQueryMax;
      final text = '$needle${'tail' * 50}';
      final results = findInConversation([_message('a', text)], needle);
      final snippet = results.hits.single.snippet;
      expect(snippet.replaceAll('…', '').length, lessThanOrEqualTo(120));
      expect(snippet.length, lessThanOrEqualTo(122));
      expect(snippet.startsWith('n' * 20), isTrue);
      expect(snippet.endsWith('…'), isTrue);
    });

    test('a short text is the whole snippet, without ellipses', () {
      final snippet = conversationFindSnippet('a short answer', 2);
      expect(snippet, 'a short answer');
    });

    test('snippets collapse whitespace and escape unsafe characters', () {
      final results = findInConversation([
        _message('a', 'before\n\n   needle\u202E after'),
      ], 'needle');
      final snippet = results.hits.single.snippet;
      expect(snippet.contains('\n'), isFalse);
      expect(snippet.contains('<U+202E>'), isTrue);
    });

    test('a query with punctuation is plain text, not a pattern', () {
      expect(findInConversation([_message('a', 'a.b')], 'a.b').count, 1);
      expect(findInConversation([_message('a', 'axb')], 'a.b').count, 0);
    });
  });
}
