import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_chat_core/flutter_chat_core.dart';
import 'package:flutter_chat_ui/flutter_chat_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hermes_app/src/chat/chat_message_kinds.dart';
import 'package:hermes_app/src/chat/chat_models.dart'
    show AttachmentKind, ChatAttachment, ToolCall;
import 'package:hermes_app/src/chat/widgets/chat_builders.dart';
import 'package:hermes_app/src/chat/widgets/day_separator.dart';
import 'package:hermes_app/src/chat/widgets/message_actions.dart';
import 'package:hermes_app/src/chat/widgets/message_time.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';

import '../support/test_localizations.dart';

Message _text(String id, String authorId, String text, DateTime? at) =>
    Message.text(id: id, authorId: authorId, text: text, createdAt: at);

Future<void> _pumpChat(
  WidgetTester tester,
  List<Message> messages, {
  ValueChanged<String>? onQuote,
}) async {
  tester.view.physicalSize = const Size(900, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = InMemoryChatController(messages: messages);
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      builder: (_, child) => AppThemeScopes(child: child!),
      theme: buildHermesLightTheme(),
      localizationsDelegates: kTestLocalizationsDelegates,
      home: Scaffold(
        body: Chat(
          currentUserId: kUserAuthorId,
          resolveUser: (id) async => User(id: id),
          chatController: controller,
          builders: buildChatBuilders(
            onPickPrompt: (_) {},
            transcriptController: controller,
            onQuote: onQuote,
          ).copyWith(composerBuilder: (_) => const SizedBox.shrink()),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
}

DateTime get _dayStart {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

void main() {
  group('day separators', () {
    testWidgets('a separator is a heading for a screen reader', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHermesLightTheme(platform: TargetPlatform.macOS),
          localizationsDelegates: kTestLocalizationsDelegates,
          home: const Scaffold(
            body: Center(child: ChatDaySeparator(label: 'Today')),
          ),
        ),
      );
      final node = tester.getSemantics(find.byType(ChatDaySeparator));
      expect(node.label, 'Today');
      expect(node.flagsCollection.isHeader, isTrue);
      semantics.dispose();
    });

    testWidgets('one opens a day that follows another, and none the first', (
      tester,
    ) async {
      final dayStart = _dayStart;
      final yesterday = dayStart.subtract(const Duration(minutes: 10));
      final today = dayStart.add(const Duration(minutes: 10));
      await _pumpChat(tester, [
        _text('u1', kUserAuthorId, 'late yesterday', yesterday),
        _text('a1', kAssistantAuthorId, 'early today', today),
      ]);

      expect(find.byType(ChatDaySeparator), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      final separator = tester.getTopLeft(find.byType(ChatDaySeparator)).dy;
      final first = tester.getTopLeft(find.text('late yesterday')).dy;
      final second = tester.getTopLeft(find.text('early today')).dy;
      expect(separator, greaterThan(first));
      expect(separator, lessThan(second));
    });

    testWidgets('a chat that starts on one day has no separator', (
      tester,
    ) async {
      final dayStart = _dayStart;
      await _pumpChat(tester, [
        _text(
          'u1',
          kUserAuthorId,
          'morning',
          dayStart.add(const Duration(hours: 9)),
        ),
        _text(
          'a1',
          kAssistantAuthorId,
          'noon',
          dayStart.add(const Duration(hours: 12)),
        ),
      ]);
      expect(find.byType(ChatDaySeparator), findsNothing);
    });

    testWidgets('three messages on one day share one separator', (
      tester,
    ) async {
      final dayStart = _dayStart;
      final yesterday = dayStart.subtract(const Duration(minutes: 10));
      await _pumpChat(tester, [
        _text('u1', kUserAuthorId, 'before', yesterday),
        _text(
          'a1',
          kAssistantAuthorId,
          'first',
          dayStart.add(const Duration(minutes: 1)),
        ),
        _text(
          'u2',
          kUserAuthorId,
          'second',
          dayStart.add(const Duration(minutes: 2)),
        ),
        _text(
          'a2',
          kAssistantAuthorId,
          'third',
          dayStart.add(const Duration(minutes: 3)),
        ),
      ]);
      expect(find.byType(ChatDaySeparator), findsOneWidget);
    });

    testWidgets('a long date wraps at 280 pt and twice the text', (
      tester,
    ) async {
      for (final label in ['November 20, 2025', '20. November 2025']) {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildHermesLightTheme(platform: TargetPlatform.iOS),
            localizationsDelegates: kTestLocalizationsDelegates,
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(2)),
                child: SizedBox(
                  width: 280,
                  child: ChatDaySeparator(label: label),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text(label), findsOneWidget);
      }
    });

    testWidgets('a day that opens with an image gets its separator', (
      tester,
    ) async {
      final dayStart = _dayStart;
      final yesterday = dayStart.subtract(const Duration(minutes: 10));
      final photo = ChatAttachment(
        name: 'photo.png',
        kind: AttachmentKind.image,
        bytes: base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
        ),
      );
      await _pumpChat(tester, [
        _text('u1', kUserAuthorId, 'before', yesterday),
        ImageMessage(
          id: 'img1',
          authorId: kUserAuthorId,
          createdAt: dayStart.add(const Duration(minutes: 1)),
          source: 'photo.png',
          size: photo.bytes!.length,
          metadata: {kMetaAttachment: photo},
        ),
      ]);
      expect(find.byType(ChatDaySeparator), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
    });

    testWidgets('a day that opens with a tool card gets its separator', (
      tester,
    ) async {
      final dayStart = _dayStart;
      final yesterday = dayStart.subtract(const Duration(minutes: 10));
      await _pumpChat(tester, [
        _text('u1', kUserAuthorId, 'before', yesterday),
        CustomMessage(
          id: 'tool1',
          authorId: kAssistantAuthorId,
          createdAt: dayStart.add(const Duration(minutes: 1)),
          metadata: {
            kMetaKind: kKindToolGroup,
            kMetaToolCalls: const [ToolCall(name: 'run', summary: 'ls')],
          },
        ),
      ]);
      expect(find.byType(ChatDaySeparator), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
    });
  });

  group('message times', () {
    testWidgets('a user bubble and a finished reply each show their time', (
      tester,
    ) async {
      final dayStart = _dayStart;
      await _pumpChat(tester, [
        _text(
          'u1',
          kUserAuthorId,
          'hi',
          dayStart.add(const Duration(hours: 10, minutes: 40)),
        ),
        _text(
          'a1',
          kAssistantAuthorId,
          'hello',
          dayStart.add(const Duration(hours: 10, minutes: 41)),
        ),
      ]);
      expect(find.byType(ChatMessageTime), findsNWidgets(2));
      expect(find.text('10:40'), findsOneWidget);
      expect(find.text('10:41'), findsOneWidget);
    });

    testWidgets(
      'a finished reply shows when it finished, not when it started',
      (tester) async {
        final dayStart = _dayStart;
        await _pumpChat(tester, [
          _text(
            'u1',
            kUserAuthorId,
            'hi',
            dayStart.add(const Duration(hours: 10, minutes: 40)),
          ),
          Message.text(
            id: 'a1',
            authorId: kAssistantAuthorId,
            text: 'hello',
            createdAt: dayStart.add(const Duration(hours: 10, minutes: 40)),
            metadata: {
              kMetaFinishedAt: dayStart.add(
                const Duration(hours: 10, minutes: 45),
              ),
            },
          ),
        ]);
        expect(find.text('10:45'), findsOneWidget);
        expect(find.text('10:40'), findsOneWidget);
      },
    );

    testWidgets('a finished reply shows how long it took', (tester) async {
      final dayStart = _dayStart;
      final start = dayStart.add(const Duration(hours: 10, minutes: 40));
      await _pumpChat(tester, [
        Message.text(
          id: 'a1',
          authorId: kAssistantAuthorId,
          text: 'hello',
          createdAt: start,
          metadata: {
            kMetaFinishedAt: start.add(const Duration(minutes: 1, seconds: 5)),
          },
        ),
      ]);
      expect(find.text('took 1 minute 5 seconds'), findsOneWidget);
    });

    testWidgets('a reply read from history shows no duration', (tester) async {
      await _pumpChat(tester, [
        _text(
          'a1',
          kAssistantAuthorId,
          'hello',
          _dayStart.add(const Duration(hours: 10, minutes: 41)),
        ),
      ]);
      expect(find.textContaining('took '), findsNothing);
    });

    testWidgets('a failed reply shows its duration too', (tester) async {
      final start = _dayStart.add(const Duration(hours: 10, minutes: 40));
      await _pumpChat(tester, [
        Message.text(
          id: 'a1',
          authorId: kAssistantAuthorId,
          text: 'hello',
          createdAt: start,
          metadata: {
            kMetaFailure: 'generic',
            kMetaFinishedAt: start.add(const Duration(seconds: 3)),
          },
        ),
      ]);
      expect(find.text('took 3 seconds'), findsOneWidget);
    });

    testWidgets('a message without a timestamp shows none', (tester) async {
      await _pumpChat(tester, [
        _text('u1', kUserAuthorId, 'hi', null),
        _text('a1', kAssistantAuthorId, 'hello', null),
      ]);
      expect(find.byType(ChatMessageTime), findsNothing);
    });

    testWidgets('the exact time is a tooltip and a semantics label', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final time = DateTime(2026, 11, 30, 10, 40);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHermesLightTheme(platform: TargetPlatform.macOS),
          localizationsDelegates: kTestLocalizationsDelegates,
          home: Scaffold(
            body: Center(child: ChatMessageTime(time: time)),
          ),
        ),
      );
      expect(find.text('10:40'), findsOneWidget);
      final tooltip = tester.widget<Tooltip>(find.byType(Tooltip));
      expect(tooltip.message, 'November 30, 2026 at 10:40');
      expect(tooltip.excludeFromSemantics, isTrue);
      final exact = find.bySemanticsLabel('November 30, 2026 at 10:40');
      expect(exact, findsOneWidget);
      final node = tester.getSemantics(exact);
      expect(node.label, 'November 30, 2026 at 10:40');
      expect(node.tooltip, isEmpty);
      semantics.dispose();
    });

    testWidgets('a touch platform draws no hover tooltip', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHermesLightTheme(platform: TargetPlatform.iOS),
          localizationsDelegates: kTestLocalizationsDelegates,
          home: Scaffold(
            body: Center(
              child: ChatMessageTime(time: DateTime(2026, 11, 30, 10, 40)),
            ),
          ),
        ),
      );
      expect(find.byType(Tooltip), findsNothing);
    });

    testWidgets('the action row holds at 320 pt and twice the text', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHermesLightTheme(platform: TargetPlatform.iOS),
          localizationsDelegates: kTestLocalizationsDelegates,
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: SizedBox(
                width: 320,
                child: MessageActions(
                  text: 'A finished reply.',
                  time: DateTime(2026, 11, 30, 10, 40),
                  duration: const Duration(hours: 1, minutes: 5),
                  stopped: true,
                  onRetry: () {},
                  onEdit: () {},
                  onBranch: () {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(ChatMessageTime), findsOneWidget);
      expect(find.text('took 1 hour 5 minutes'), findsOneWidget);
    });
  });
}
