import 'package:material_ui/material_ui.dart';
import 'package:flutter_chat_core/flutter_chat_core.dart' hide MessageStatus;
import 'package:flutter_chat_ui/flutter_chat_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/chat/chat_message_kinds.dart';
import 'package:hermes_app/src/chat/chat_transport.dart' show ReplyStatusKind;
import 'package:hermes_app/src/chat/chat_models.dart'
    show
        ApprovalRequest,
        ClarifyQuestion,
        ClarifyRequest,
        ToolCall,
        ToolCallStatus,
        UnsupportedKind,
        UnsupportedRequest,
        VaultKind,
        VaultRequest;
import 'package:hermes_app/src/chat/sources/turn_sources.dart';
import 'package:hermes_app/src/chat/starter_prompts.dart';
import 'package:hermes_app/src/chat/widgets/sources_row.dart';
import 'package:hermes_app/src/chat/widgets/approval_card.dart';
import 'package:hermes_app/src/chat/widgets/chat_builders.dart';
import 'package:hermes_app/src/chat/widgets/clarify_card.dart';
import 'package:hermes_app/src/chat/widgets/message_time.dart';
import 'package:hermes_app/src/chat/widgets/relative_time.dart';
import 'package:hermes_app/src/chat/widgets/reasoning_block.dart';
import 'package:hermes_app/src/chat/widgets/tool_call_card.dart';
import 'package:hermes_app/src/chat/widgets/unsupported_request_card.dart';
import 'package:hermes_app/src/chat/widgets/vault_request_card.dart';
import 'package:hermes_app/src/chat/widgets/welcome_view.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';

import 'support/test_localizations.dart';

final _l10n = lookupAppLocalizations(const Locale('en'));

Message _custom(Map<String, dynamic> metadata) => Message.custom(
  id: 'm-${metadata.hashCode}',
  authorId: kAssistantAuthorId,
  metadata: metadata,
);

Message _text(String authorId, String text) => Message.text(
  id: '$authorId-text',
  authorId: authorId,
  text: text,
  createdAt: DateTime.utc(2026, 1, 1, 14, 30),
);

Future<void> _pumpChat(
  WidgetTester tester, {
  List<Message> messages = const [],
  ValueChanged<StarterPrompt>? onPickPrompt,
  String? greetingName,
  Future<void> Function(String requestId, String choice)? onAnswerApproval,
  Future<void> Function(String requestId, Map<String, List<String>> answers)?
  onAnswerClarify,
  Future<bool> Function(Uri uri)? openLink,
  bool showSources = true,
}) async {
  final controller = InMemoryChatController(messages: messages);
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      builder: (_, child) => AppThemeScopes(child: child!),
      theme: buildHermesLightTheme(),
      home: Scaffold(
        body: Chat(
          currentUserId: kUserAuthorId,
          resolveUser: (id) async => User(id: id),
          chatController: controller,
          // The default composer needs a material_ui Material ancestor; the
          // real screen supplies its own composer.
          builders: buildChatBuilders(
            onPickPrompt: onPickPrompt ?? (_) {},
            greetingName: greetingName,
            onAnswerApproval: onAnswerApproval,
            onAnswerClarify: onAnswerClarify,
            openLink: openLink,
            showSources: showSources,
          ).copyWith(composerBuilder: (_) => const SizedBox.shrink()),
        ),
      ),
    ),
  );
  // The thinking indicator animates forever, so settle by pumping a bounded
  // amount of time instead of pumpAndSettle.
  await tester.pump(const Duration(milliseconds: 500));
}

Message _failed(String text, String error) => Message.text(
  id: 'error-text',
  authorId: kAssistantAuthorId,
  text: text,
  createdAt: DateTime.utc(2026, 1, 1, 14, 30),
  metadata: {kMetaError: error},
);

Color? _textColor(WidgetTester tester, String text) {
  final rich = tester.widget<RichText>(
    find.byWidgetPredicate(
      (w) => w is RichText && w.text.toPlainText().contains(text),
    ),
  );
  Color? color;
  rich.text.visitChildren((span) {
    if (color == null &&
        span is TextSpan &&
        (span.text?.contains(text) ?? false)) {
      color = span.style?.color;
    }
    return true;
  });
  return color;
}

Finder get waitingForReasoning => find.byWidgetPredicate(
  (widget) => widget is ReasoningBlock && widget.active && widget.text.isEmpty,
);

void main() {
  group('textMessageBuilder', () {
    testWidgets('a failed reply keeps its text and says why in the error '
        'colour', (tester) async {
      await _pumpChat(
        tester,
        messages: [_failed('Shall I run it', 'Lost the connection')],
      );

      final scheme = Theme.of(tester.element(find.byType(Chat))).colorScheme;
      expect(_textColor(tester, 'Shall I run it'), scheme.onSurface);
      expect(_textColor(tester, 'Lost the connection'), scheme.error);
    });

    testWidgets('a failed reply with no text shows only why', (tester) async {
      await _pumpChat(tester, messages: [_failed('', 'Lost the connection')]);

      expect(find.text('Lost the connection'), findsOneWidget);
    });

    testWidgets('a normal reply keeps the regular text colour', (tester) async {
      await _pumpChat(
        tester,
        messages: [_text(kAssistantAuthorId, 'All good')],
      );

      final scheme = Theme.of(tester.element(find.byType(Chat))).colorScheme;
      expect(_textColor(tester, 'All good'), scheme.onSurface);
    });
  });

  group('spacing', () {
    testWidgets('messages keep a gutter from the edge of the chat', (
      tester,
    ) async {
      await _pumpChat(tester, messages: [_text(kAssistantAuthorId, 'Reply')]);

      final chat = tester.getTopLeft(find.byType(Chat)).dx;
      expect(tester.getTopLeft(find.text('Reply')).dx - chat, kChatGutter);
    });

    testWidgets('a tool card and the text of one reply are set apart', (
      tester,
    ) async {
      await _pumpChat(
        tester,
        messages: [
          _custom({
            kMetaKind: kKindToolGroup,
            kMetaToolCalls: const [ToolCall(name: 'terminal', summary: '')],
          }),
          _text(kAssistantAuthorId, 'Reply'),
        ],
      );

      final card = tester.getBottomLeft(find.byType(ToolCallCard)).dy;
      final text = tester.getTopLeft(find.text('Reply')).dy;
      expect(text - card, greaterThanOrEqualTo(kChatItemGap));
    });
  });

  group('customMessageBuilder', () {
    testWidgets('tool_group of one call renders a bare ToolCallCard', (
      tester,
    ) async {
      await _pumpChat(
        tester,
        messages: [
          _custom({
            kMetaKind: kKindToolGroup,
            kMetaToolCalls: const [
              ToolCall(name: 'shell.exec', summary: 'ls -la /var/log'),
            ],
          }),
        ],
      );

      final card = tester.widget<ToolCallCard>(find.byType(ToolCallCard));
      expect(card.call.name, 'shell.exec');
      expect(card.call.summary, 'ls -la /var/log');
      expect(card.call.status, ToolCallStatus.completed);
      expect(find.text('shell.exec'), findsOneWidget);
      expect(waitingForReasoning, findsNothing);
    });

    testWidgets('tool_group of several calls collapses behind one row', (
      tester,
    ) async {
      await _pumpChat(
        tester,
        messages: [
          _custom({
            kMetaKind: kKindToolGroup,
            kMetaToolCalls: const [
              ToolCall(name: 'shell.exec', summary: 'ls -la'),
              ToolCall(name: 'web.search', summary: 'flutter chat ui'),
            ],
          }),
        ],
      );

      expect(find.byType(ToolCallCard), findsNothing);
      expect(find.text('Used 2 tools'), findsOneWidget);

      await tester.tap(find.text('Used 2 tools'));
      await tester.pump();

      expect(find.byType(ToolCallCard), findsNWidgets(2));
    });

    testWidgets('reasoning is folded until tapped', (tester) async {
      await _pumpChat(
        tester,
        messages: [
          _custom({
            kMetaKind: kKindReasoning,
            kMetaReasoningText: 'Because of the logs.',
            kMetaReasoningActive: false,
          }),
        ],
      );

      expect(find.byType(ReasoningBlock), findsOneWidget);
      expect(find.text('Reasoning'), findsOneWidget);
      expect(find.text('Because of the logs.'), findsNothing);

      await tester.tap(find.text('Reasoning'));
      await tester.pump();

      expect(find.text('Because of the logs.'), findsOneWidget);
    });

    testWidgets('reasoning of a running reply reads Thinking…', (tester) async {
      await _pumpChat(
        tester,
        messages: [
          _custom({
            kMetaKind: kKindReasoning,
            kMetaReasoningText: 'Hmm',
            kMetaReasoningActive: true,
          }),
        ],
      );

      expect(find.text('Thinking…'), findsOneWidget);
    });

    testWidgets('thinking renders an expandable reasoning disclosure', (
      tester,
    ) async {
      await _pumpChat(
        tester,
        messages: [
          _custom({
            kMetaKind: kKindThinking,
            kMetaThinkingStartedAt: DateTime.now(),
            kMetaThinkingActivity: 'Thinking…',
          }),
        ],
      );

      expect(waitingForReasoning, findsOneWidget);
      expect(find.byType(ToolCallCard), findsNothing);
    });

    testWidgets('a compressing status is worded in the reader\'s language', (
      tester,
    ) async {
      Future<void> pump(Locale locale) async {
        final controller = InMemoryChatController(
          messages: [
            _custom({
              kMetaKind: kKindThinking,
              kMetaThinkingStartedAt: DateTime.now(),
              kMetaThinkingActivity: 'Thinking…',
              kMetaThinkingActivityKind: ReplyStatusKind.compressing,
            }),
          ],
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            builder: (_, child) => AppThemeScopes(child: child!),
            locale: locale,
            localizationsDelegates: kTestLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildHermesLightTheme(),
            home: Scaffold(
              body: Chat(
                currentUserId: kUserAuthorId,
                resolveUser: (id) async => User(id: id),
                chatController: controller,
                builders: buildChatBuilders(onPickPrompt: (_) {})
                    .copyWith(composerBuilder: (_) => const SizedBox.shrink()),
              ),
            ),
          ),
        );
        await tester.pump();
      }

      await pump(const Locale('en'));
      expect(
        find.textContaining('Compressing the conversation'),
        findsOneWidget,
      );
      await pump(const Locale('de'));
      await tester.pump();
      expect(
        find.textContaining('Die Unterhaltung wird komprimiert'),
        findsOneWidget,
      );
    });

    testWidgets('an approval request renders as an ApprovalCard', (
      tester,
    ) async {
      const request = ApprovalRequest(
        requestId: 'r1',
        command: 'rm -rf build',
        description: 'delete files',
        choices: ['once', 'deny'],
      );
      await _pumpChat(
        tester,
        messages: [
          _custom({kMetaKind: kKindInputRequest, kMetaInputRequest: request}),
        ],
      );

      final card = tester.widget<ApprovalCard>(find.byType(ApprovalCard));
      expect(card.request, same(request));
    });

    testWidgets('a clarify request renders as a ClarifyCard', (tester) async {
      const request = ClarifyRequest(
        requestId: 'r2',
        questions: [
          ClarifyQuestion(qid: '', question: 'Which?', choices: ['a']),
        ],
      );
      await _pumpChat(
        tester,
        messages: [
          _custom({kMetaKind: kKindInputRequest, kMetaInputRequest: request}),
        ],
      );

      expect(find.byType(ClarifyCard), findsOneWidget);
    });

    testWidgets('a secret request renders as an UnsupportedRequestCard', (
      tester,
    ) async {
      const request = UnsupportedRequest(
        requestId: 'r3',
        kind: UnsupportedKind.secret,
      );
      await _pumpChat(
        tester,
        messages: [
          _custom({kMetaKind: kKindInputRequest, kMetaInputRequest: request}),
        ],
      );

      final card = tester.widget<UnsupportedRequestCard>(
        find.byType(UnsupportedRequestCard),
      );
      expect(card.request, same(request));
    });

    testWidgets('a vault request renders as a VaultRequestCard', (
      tester,
    ) async {
      const request = VaultRequest(
        requestId: 'srq-1',
        kind: VaultKind.saveLogin,
        origin: 'https://www.example.com',
        site: 'www.example.com',
      );
      await _pumpChat(
        tester,
        messages: [
          _custom({kMetaKind: kKindInputRequest, kMetaInputRequest: request}),
        ],
      );

      final card = tester.widget<VaultRequestCard>(
        find.byType(VaultRequestCard),
      );
      expect(card.request, same(request));
    });

    testWidgets(
      'a card answer reaches the screen callback with its request id',
      (tester) async {
        const request = ApprovalRequest(
          requestId: 'r1',
          command: 'ls',
          description: 'list',
          choices: ['once', 'deny'],
        );
        final answers = <(String, String)>[];
        await _pumpChat(
          tester,
          messages: [
            _custom({kMetaKind: kKindInputRequest, kMetaInputRequest: request}),
          ],
          onAnswerApproval: (id, choice) async => answers.add((id, choice)),
        );

        await tester.tap(find.text('Allow once'));
        await tester.pump();

        expect(answers, [('r1', 'once')]);
      },
    );

    testWidgets('unknown kind renders nothing and does not throw', (
      tester,
    ) async {
      await _pumpChat(
        tester,
        messages: [
          _custom({kMetaKind: 'mystery'}),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(ToolCallCard), findsNothing);
      expect(waitingForReasoning, findsNothing);
    });

    testWidgets('missing metadata renders nothing and does not throw', (
      tester,
    ) async {
      await _pumpChat(
        tester,
        messages: [
          const Message.custom(id: 'bare', authorId: kAssistantAuthorId),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(ToolCallCard), findsNothing);
    });
  });

  group('textMessageBuilder', () {
    testWidgets('assistant markdown is rendered, not shown raw', (
      tester,
    ) async {
      await _pumpChat(
        tester,
        messages: [
          _text(
            kAssistantAuthorId,
            'Here is **bold** and `inline`\n\n```sh\necho hello\n```',
          ),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.textContaining('**', findRichText: true), findsNothing);
      expect(find.textContaining('```', findRichText: true), findsNothing);
      expect(find.textContaining('bold', findRichText: true), findsOneWidget);
      expect(
        find.textContaining('echo hello', findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets('tapping a link in a reply opens it', (tester) async {
      final opened = <Uri>[];
      await _pumpChat(
        tester,
        messages: [
          _text(kAssistantAuthorId, 'See [the docs](https://example.com/a).'),
        ],
        openLink: (uri) async {
          opened.add(uri);
          return true;
        },
      );

      await tester.tap(find.text('the docs', findRichText: true));
      await tester.pump();

      expect(opened, [Uri.parse('https://example.com/a')]);
    });

    testWidgets('user text shows its local time underneath', (tester) async {
      await _pumpChat(tester, messages: [_text(kUserAuthorId, 'hi hermes')]);

      expect(find.textContaining('hi hermes', findRichText: true), findsOne);
      expect(find.byType(ChatMessageTime), findsOneWidget);
      expect(
        find.text(
          clockTimeLabel(
            lookupAppLocalizations(const Locale('en')),
            DateTime.utc(2026, 1, 1, 14, 30),
          ),
        ),
        findsOneWidget,
      );
    });
  });

  group('emptyChatListBuilder', () {
    testWidgets('shows the welcome view with the greeting name', (
      tester,
    ) async {
      await _pumpChat(tester, greetingName: 'Ada');

      expect(find.byType(WelcomeView), findsOneWidget);
      expect(find.text('Where should we begin, Ada?'), findsOneWidget);
    });

    testWidgets('picking a starter prompt calls onPickPrompt', (tester) async {
      final picked = <StarterPrompt>[];
      await _pumpChat(tester, onPickPrompt: picked.add);

      await tester.tap(find.text(kStarterPrompts.first(_l10n)));
      expect(picked.map((p) => p.text(_l10n)), [kStarterPrompts.first(_l10n)]);
    });

    testWidgets('is not shown once there are messages', (tester) async {
      await _pumpChat(tester, messages: [_text(kUserAuthorId, 'hello')]);

      expect(find.byType(WelcomeView), findsNothing);
    });
  });

  group('the sources row of a reply', () {
    final reply = Message.text(
      id: 'reply',
      authorId: kAssistantAuthorId,
      text: 'The answer.',
      createdAt: DateTime.utc(2026, 1, 1, 14, 30),
      metadata: {
        kMetaSources: [
          const TurnSource(
            address: 'https://site.example/page',
            title: 'A page',
            host: 'site.example',
          ),
        ],
      },
    );

    testWidgets('shows under the reply', (tester) async {
      await _pumpChat(tester, messages: [reply]);

      expect(find.byType(SourcesRow), findsOneWidget);
    });

    testWidgets('is left out where the chat asks for none', (tester) async {
      await _pumpChat(tester, messages: [reply], showSources: false);

      expect(find.text('The answer.'), findsOneWidget);
      expect(find.byType(SourcesRow), findsNothing);
    });
  });
}
