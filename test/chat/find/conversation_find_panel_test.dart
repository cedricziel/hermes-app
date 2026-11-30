import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/find/widgets/conversation_find_panel.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_localizations.dart';

ChatMessage _message(
  String id,
  String content, {
  ChatRole role = ChatRole.assistant,
}) => ChatMessage(
  id: id,
  role: role,
  content: content,
  createdAt: DateTime(2026),
);

final _messages = [
  _message('m1', 'The apple harvest is late', role: ChatRole.user),
  _message('m2', 'Nothing to see here'),
  _message('m3', 'An apple a day'),
];

Widget _host({
  List<ChatMessage>? messages,
  ValueChanged<String>? onJump,
  VoidCallback? onClose,
  bool olderMessagesNotLoaded = false,
  bool historyNotLoaded = false,
  double width = 700,
  double scale = 1,
}) => MaterialApp(
  localizationsDelegates: kTestLocalizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: buildHermesLightTheme(platform: TargetPlatform.iOS),
  home: MediaQuery(
    data: MediaQueryData(
      size: Size(width, 800),
      textScaler: TextScaler.linear(scale),
    ),
    child: Scaffold(
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: width,
          child: ConversationFindPanel(
            messages: messages ?? _messages,
            onJump: onJump ?? (_) {},
            onClose: onClose ?? () {},
            olderMessagesNotLoaded: olderMessagesNotLoaded,
            historyNotLoaded: historyNotLoaded,
          ),
        ),
      ),
    ),
  ),
);

Future<void> _open(WidgetTester tester, Widget host) async {
  await tester.pumpWidget(host);
  // The panel puts the cursor in its field after the first frame.
  await tester.pump();
}

Future<void> _type(WidgetTester tester, String query) async {
  await tester.enterText(
    find.byKey(const Key('conversation-find-field')),
    query,
  );
  await tester.pump();
}

void main() {
  testWidgets('lists matches with their author and the count', (tester) async {
    await _open(tester, _host());
    await _type(tester, 'APPLE');

    expect(find.text('2 matches'), findsOneWidget);
    expect(find.text('The apple harvest is late'), findsOneWidget);
    expect(find.text('An apple a day'), findsOneWidget);
    // m1 is the user's, m3 the assistant's.
    expect(find.text('You'), findsOneWidget);
    expect(find.text('Hermes'), findsOneWidget);
    expect(find.text('Nothing to see here'), findsNothing);
  });

  testWidgets('a blank query lists nothing and shows no count', (tester) async {
    await _open(tester, _host());
    expect(find.byKey(const Key('conversation-find-count')), findsNothing);
    expect(find.byKey(const ValueKey('conversation-find-hit-0')), findsNothing);
  });

  testWidgets('picking a hit jumps to that message', (tester) async {
    final jumps = <String>[];
    await _open(tester, _host(onJump: jumps.add));
    await _type(tester, 'apple');

    await tester.tap(find.byKey(const ValueKey('conversation-find-hit-1')));
    await tester.pump();
    expect(jumps, ['m3']);
  });

  testWidgets('next and previous wrap around', (tester) async {
    final jumps = <String>[];
    await _open(tester, _host(onJump: jumps.add));
    await _type(tester, 'apple');

    await tester.tap(find.byKey(const Key('conversation-find-next')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('conversation-find-next')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('conversation-find-next')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('conversation-find-previous')));
    await tester.pump();
    expect(jumps, ['m1', 'm3', 'm1', 'm3']);
  });

  testWidgets('no matches says so and offers no step', (tester) async {
    await _open(tester, _host());
    await _type(tester, 'pineapple');

    expect(find.text('No matches in this conversation.'), findsOneWidget);
    final next = tester.widget<IconButton>(
      find.descendant(
        of: find.byKey(const Key('conversation-find-next')),
        matching: find.byType(IconButton),
      ),
    );
    expect(next.onPressed, isNull);
  });

  testWidgets('says older messages are not searched when they exist', (
    tester,
  ) async {
    await _open(tester, _host(olderMessagesNotLoaded: true));
    expect(
      find.byKey(const Key('conversation-find-older-note')),
      findsOneWidget,
    );
    await _type(tester, 'apple');
    expect(
      find.byKey(const Key('conversation-find-older-note')),
      findsOneWidget,
    );
  });

  testWidgets('Escape dismisses the panel', (tester) async {
    var closed = 0;
    await _open(tester, _host(onClose: () => closed++));
    await _type(tester, 'apple');
    expect(find.byKey(const Key('conversation-find-field')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(closed, 1);
  });

  testWidgets('each match is a button a screen reader can activate', (
    tester,
  ) async {
    final jumps = <String>[];
    await _open(tester, _host(onJump: jumps.add));
    await _type(tester, 'apple');

    final node = tester.getSemantics(
      find.bySemanticsLabel('You: The apple harvest is late'),
    );
    final data = node.getSemanticsData();
    expect(data.flagsCollection.isButton, isTrue);
    expect(data.hasAction(SemanticsAction.tap), isTrue);
  });

  testWidgets('typing keeps the caret and an input method composition', (
    tester,
  ) async {
    await _open(tester, _host());
    final field = find.descendant(
      of: find.byKey(const Key('conversation-find-field')),
      matching: find.byType(EditableText),
    );
    await tester.showKeyboard(field);

    // What the engine reports while a composition is in flight and the caret
    // sits in the middle of the text.
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'app',
        selection: TextSelection.collapsed(offset: 1),
        composing: TextRange(start: 0, end: 3),
      ),
    );
    await tester.pump();

    final editable = tester.widget<EditableText>(field).controller;
    expect(editable.text, 'app');
    expect(editable.selection, const TextSelection.collapsed(offset: 1));
    expect(editable.value.composing, const TextRange(start: 0, end: 3));
  });

  testWidgets('says there is nothing to search while no messages are loaded', (
    tester,
  ) async {
    await _open(tester, _host(messages: const [], historyNotLoaded: true));
    await _type(tester, 'apple');

    expect(
      find.text(
        "This chat's messages aren't loaded yet, so there is nothing to search.",
      ),
      findsOneWidget,
    );
    expect(find.text('No matches in this conversation.'), findsNothing);
  });

  testWidgets('a message whose text grows is searched again', (tester) async {
    final message = _message('m1', 'hello');
    Widget host() => _host(messages: [message]);
    await _open(tester, host());
    await _type(tester, 'world');
    expect(find.text('No matches in this conversation.'), findsOneWidget);

    message.content = 'hello world';
    await tester.pumpWidget(host());
    await tester.pump();

    expect(find.text('1 match'), findsOneWidget);
  });

  testWidgets('the close button dismisses the panel', (tester) async {
    var closed = 0;
    await _open(tester, _host(onClose: () => closed++));
    await tester.tap(find.byKey(const Key('conversation-find-close')));
    await tester.pump();
    expect(closed, 1);
  });

  testWidgets('fits a 320 pt phone at 2x text', (tester) async {
    await _open(tester, _host(width: 320, scale: 2));
    await _type(tester, 'apple');
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey('conversation-find-hit-0')),
      findsOneWidget,
    );
  });

  testWidgets('the field carries the hint', (tester) async {
    await _open(tester, _host());
    expect(find.text('Search this conversation'), findsOneWidget);
  });
}
