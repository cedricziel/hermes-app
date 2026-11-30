import 'package:flutter_chat_core/flutter_chat_core.dart'
    show InMemoryChatController;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_branch_family.dart';
import 'package:hermes_app/src/chat/chat_message_mapper.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/media/media_store.dart';
import 'package:hermes_app/src/chat/widgets/chat_thread_view.dart';
import 'package:hermes_app/src/chat/widgets/message_drag_grip.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../support/fake_attachment_source.dart';
import '../support/pump_on_platform.dart';

void main() {
  testWidgets('every user prompt offers Edit, the reply bar keeps its own', (
    tester,
  ) async {
    final messages = [
      ChatMessage(
        id: 'u1',
        role: ChatRole.user,
        content: 'First prompt',
        createdAt: DateTime(2026, 11, 20),
      ),
      ChatMessage(
        id: 'a1',
        role: ChatRole.assistant,
        content: 'First answer',
        createdAt: DateTime(2026, 11, 20),
      ),
      ChatMessage(
        id: 'u2',
        role: ChatRole.user,
        content: 'Second prompt',
        createdAt: DateTime(2026, 11, 20),
      ),
      ChatMessage(
        id: 'a2',
        role: ChatRole.assistant,
        content: 'Second answer',
        createdAt: DateTime(2026, 11, 20),
      ),
    ];
    final thread = ChatThread(
      id: 's1',
      title: 'Plan',
      updatedAt: DateTime(2026, 11, 20),
      remote: true,
      messages: messages,
    );
    final controller = InMemoryChatController(
      messages: [
        for (final message in messages) ...chatMessageToFlyer(message),
      ],
    );
    final text = TextEditingController();
    final focus = FocusNode();
    final latest = ValueNotifier<String?>('a2');
    addTearDown(() {
      controller.dispose();
      text.dispose();
      focus.dispose();
      latest.dispose();
    });
    String? edited;

    await pumpOnPlatform(
      tester,
      Provider<MediaStore?>.value(
        value: null,
        child: ChatThreadView(
          thread: thread,
          chatController: controller,
          composerController: text,
          composerFocus: focus,
          attachments: const [],
          attachmentSource: FakeAttachmentSource(),
          onAddAttachments: (_) {},
          onRemoveAttachment: (_) {},
          onSend: (_) {},
          onPickStarter: (_) {},
          latestReplyId: latest,
          onEdit: () {},
          promptEditPlan: (id) => PromptEditPlan(
            text: id == 'u1' ? 'First prompt' : 'Second prompt',
            droppedTurns: id == 'u1' ? 1 : 0,
          ),
          onEditPrompt: (id, plan) => edited = id,
          welcome: false,
        ),
      ),
      platform: TargetPlatform.iOS,
    );

    // Only the earlier prompt has a bubble Edit; the last prompt is edited
    // from the latest reply's bar, so there is no second identical button.
    expect(find.bySemanticsLabel('Edit prompt'), findsNWidgets(2));

    // The action row does not stretch the bubble: it keeps its intrinsic
    // width and stays against the right edge, as before the action existed.
    final bubble = tester.getSize(
      find
          .ancestor(
            of: find.text('First prompt'),
            matching: find.byType(MessageDragGrip),
          )
          .first,
    );
    expect(bubble.width, lessThan(300));

    await tester.tap(find.bySemanticsLabel('Edit prompt').first);
    expect(edited, 'u1');
  });

  testWidgets('a prompt the controller cannot take back draws no Edit', (
    tester,
  ) async {
    final messages = [
      ChatMessage(
        id: 'u1',
        role: ChatRole.user,
        content: 'First prompt',
        createdAt: DateTime(2026, 11, 20),
      ),
      ChatMessage(
        id: 'a1',
        role: ChatRole.assistant,
        content: 'First answer',
        createdAt: DateTime(2026, 11, 20),
      ),
    ];
    final thread = ChatThread(
      id: 's1',
      title: 'Plan',
      updatedAt: DateTime(2026, 11, 20),
      remote: true,
      messages: messages,
    );
    final controller = InMemoryChatController(
      messages: [
        for (final message in messages) ...chatMessageToFlyer(message),
      ],
    );
    final text = TextEditingController();
    final focus = FocusNode();
    final latest = ValueNotifier<String?>('a1');
    addTearDown(() {
      controller.dispose();
      text.dispose();
      focus.dispose();
      latest.dispose();
    });

    await pumpOnPlatform(
      tester,
      Provider<MediaStore?>.value(
        value: null,
        child: ChatThreadView(
          thread: thread,
          chatController: controller,
          composerController: text,
          composerFocus: focus,
          attachments: const [],
          attachmentSource: FakeAttachmentSource(),
          onAddAttachments: (_) {},
          onRemoveAttachment: (_) {},
          onSend: (_) {},
          onPickStarter: (_) {},
          latestReplyId: latest,
          onEdit: () {},
          promptEditPlan: (_) => null,
          onEditPrompt: (_, _) {},
          welcome: false,
        ),
      ),
      platform: TargetPlatform.iOS,
    );

    // Only the reply bar's Edit remains; the prompt offers none.
    expect(find.bySemanticsLabel('Edit prompt'), findsOneWidget);
  });

  testWidgets('a thread ending on a prompt with no reply still offers Edit', (
    tester,
  ) async {
    final messages = [
      ChatMessage(
        id: 'u1',
        role: ChatRole.user,
        content: 'Only prompt',
        createdAt: DateTime(2026, 11, 20),
      ),
    ];
    final thread = ChatThread(
      id: 's1',
      title: 'Plan',
      updatedAt: DateTime(2026, 11, 20),
      remote: true,
      messages: messages,
    );
    final controller = InMemoryChatController(
      messages: [
        for (final message in messages) ...chatMessageToFlyer(message),
      ],
    );
    final text = TextEditingController();
    final focus = FocusNode();
    final latest = ValueNotifier<String?>(null);
    addTearDown(() {
      controller.dispose();
      text.dispose();
      focus.dispose();
      latest.dispose();
    });
    var edits = 0;

    await pumpOnPlatform(
      tester,
      Provider<MediaStore?>.value(
        value: null,
        child: ChatThreadView(
          thread: thread,
          chatController: controller,
          composerController: text,
          composerFocus: focus,
          attachments: const [],
          attachmentSource: FakeAttachmentSource(),
          onAddAttachments: (_) {},
          onRemoveAttachment: (_) {},
          onSend: (_) {},
          onPickStarter: (_) {},
          latestReplyId: latest,
          promptEditPlan: (id) =>
              PromptEditPlan(text: 'Only prompt', droppedTurns: 0),
          onEditPrompt: (_, _) => edits++,
          welcome: false,
        ),
      ),
      platform: TargetPlatform.iOS,
    );

    // There is no reply bar to carry the last prompt's Edit.
    expect(find.bySemanticsLabel('Edit prompt'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Edit prompt'));
    expect(edits, 1);
  });
}
