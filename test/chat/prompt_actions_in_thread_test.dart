import 'package:flutter_chat_core/flutter_chat_core.dart'
    show InMemoryChatController;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_message_mapper.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/media/media_store.dart';
import 'package:hermes_app/src/chat/widgets/chat_thread_view.dart';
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
          onEditPrompt: (id) => edited = id,
          welcome: false,
        ),
      ),
      platform: TargetPlatform.iOS,
    );

    // Two user prompts, each with its own Edit, and the latest reply's bar
    // still offers the last prompt's Edit.
    expect(find.bySemanticsLabel('Edit prompt'), findsNWidgets(3));

    await tester.tap(find.bySemanticsLabel('Edit prompt').first);
    expect(edited, 'u1');
  });
}
