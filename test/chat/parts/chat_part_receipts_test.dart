import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/parts/chat_part_receipts.dart';

void main() {
  test('a receipt follows the chat id, not the thread object', () {
    final receipts = ChatPartReceipts()
      ..follow(profile: 'default', chatId: 'chat-1')
      ..record('message\u0000id:1', 'Retry');

    // A list re-read rebuilds the thread object; the same chat keeps it.
    receipts.follow(profile: 'default', chatId: 'chat-1');
    expect(receipts.choiceFor('message\u0000id:1'), 'Retry');

    receipts.follow(profile: 'default', chatId: 'chat-2');
    expect(receipts.choiceFor('message\u0000id:1'), isNull);

    receipts
      ..record('message\u0000id:1', 'Skip')
      ..follow(profile: 'other', chatId: 'chat-2');
    expect(receipts.choiceFor('message\u0000id:1'), isNull);
  });

  test('a new chat with no id clears what came before', () {
    final receipts = ChatPartReceipts()
      ..follow(profile: 'default', chatId: 'chat-1')
      ..record('k', 'Retry')
      ..follow(profile: 'default', chatId: null);

    expect(receipts.choiceFor('k'), isNull);
  });
}
