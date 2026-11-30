import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/find/widgets/conversation_find_panel.dart';
import 'package:widgetbook/widgetbook.dart';

import 'frame.dart';

ChatMessage _message(
  String id,
  String text, {
  ChatRole role = ChatRole.assistant,
}) => ChatMessage(id: id, role: role, content: text, createdAt: DateTime(2026));

/// The conversation Find in Conversation draws over an open chat: nothing
/// typed, matches, no matches, and a chat whose older messages are not loaded.
WidgetbookComponent conversationFindNode() => WidgetbookComponent(
  name: 'Find in Conversation',
  useCases: [
    _case('Empty', query: '', messages: _messages),
    _case('Matches', query: 'release', messages: _messages),
    _case('No matches', query: 'pineapple', messages: _messages),
    _case(
      'Older messages not loaded',
      query: 'release',
      messages: _messages,
      olderMessagesNotLoaded: true,
    ),
    _case(
      'Messages not loaded',
      query: 'release',
      messages: const [],
      historyNotLoaded: true,
    ),
    _case(
      'Long snippet, phone width',
      query: 'migration',
      messages: _longMessages,
      maxWidth: 320,
    ),
  ],
);

final _messages = [
  _message(
    'm1',
    'Where did we leave the release checklist?',
    role: ChatRole.user,
  ),
  _message(
    'm2',
    'The release notes are drafted; the checklist is at the top of the '
        'milestone.',
  ),
  _message(
    'm3',
    'Thanks — the migration plan comes next.',
    role: ChatRole.user,
  ),
  _message('m4', 'The migration plan runs after the release is tagged.'),
];

final _longMessages = [
  _message(
    'm1',
    '${'Before the migration plan there is a long stretch of context. ' * 4}'
        'and then the migration plan itself, followed by more words.',
  ),
];

WidgetbookUseCase _case(
  String name, {
  required String query,
  required List<ChatMessage> messages,
  bool olderMessagesNotLoaded = false,
  bool historyNotLoaded = false,
  double maxWidth = 560,
}) => WidgetbookUseCase(
  name: name,
  builder: (context) => frame(
    ConversationFindPanel(
      messages: messages,
      initialQuery: query,
      olderMessagesNotLoaded: olderMessagesNotLoaded,
      historyNotLoaded: historyNotLoaded,
      onJump: (_) {},
      onClose: () {},
    ),
    maxWidth: maxWidth,
  ),
);
