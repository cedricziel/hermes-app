import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/chat/chat_branch_family.dart';
import 'package:hermes_app/src/chat/chat_controller.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/hermes_chat_repository.dart';
import 'package:hermes_app/src/chat/widgets/thread_actions_menu.dart';
import 'package:hermes_app/src/notifications/attention_notifier.dart';
import 'package:material_ui/material_ui.dart' show Locale, PopupMenuItem;
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/fake_chat_transport.dart';
import '../support/fake_hermes_server.dart';
import '../support/fake_notification_service.dart';

/// A branch family is built only from what the loaded session rows prove: one
/// original, the branches whose `_branched_from` names it, and nothing else.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeHermesServer server;
  late FakeChatTransport transport;
  late FakeNotificationService notifications;
  late AttentionNotifier attention;
  late ChatController chat;

  Future<void> openList(List<Map<String, Object?>> rows) async {
    server = FakeHermesServer()
      ..on('GET', '/api/sessions', sessionListBody(rows));
    transport = FakeChatTransport();
    notifications = FakeNotificationService();
    attention = AttentionNotifier(
      service: notifications,
      settings: null,
      onOpen: (_) {},
    );
    chat = ChatController(
      repository: HermesChatRepository(server.client().raw),
      transport: transport,
      attention: attention,
      report: (_) {},
    );
    addTearDown(() {
      chat.dispose();
      attention.dispose();
    });
    await chat.loadThreads('default');
  }

  ChatThread thread(String id) => chat.threads.firstWhere((t) => t.id == id);

  Map<String, Object?> branchRow(String id, String parent) => {
    ...sessionRow(id: id, title: 'Chat $id'),
    '_branched_from': parent,
  };

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('a branch lists its loaded original and loaded siblings', () async {
    await openList([
      sessionRow(id: 'p1', title: 'Original'),
      branchRow('b1', 'p1'),
      branchRow('b2', 'p1'),
      sessionRow(id: 'plain', title: 'Plain'),
    ]);

    final family = chat.branchFamilyOf(thread('b1'))!;

    expect(family.parentId, 'p1');
    expect(family.rows.map((row) => (row.id, row.kind, row.current)), [
      ('p1', BranchFamilyKind.original, false),
      ('b1', BranchFamilyKind.branch, true),
      ('b2', BranchFamilyKind.branch, false),
    ]);
  });

  test('the original lists the loaded branches made from it', () async {
    await openList([
      sessionRow(id: 'p1', title: 'Original'),
      branchRow('b1', 'p1'),
      branchRow('b2', 'p1'),
    ]);

    final family = chat.branchFamilyOf(thread('p1'))!;

    expect(family.rows.map((row) => (row.id, row.kind, row.current)), [
      ('p1', BranchFamilyKind.original, true),
      ('b1', BranchFamilyKind.branch, false),
      ('b2', BranchFamilyKind.branch, false),
    ]);
  });

  test(
    'a branch whose original and siblings are not loaded has no family',
    () async {
      await openList([
        sessionRow(id: 'plain', title: 'Plain'),
        branchRow('b9', 'gone'),
      ]);

      expect(chat.branchFamilyOf(thread('b9')), isNull);
    },
  );

  test('a chat with no parent and no loaded child has no family', () async {
    await openList([sessionRow(id: 'plain', title: 'Plain')]);

    expect(chat.branchFamilyOf(thread('plain')), isNull);
  });

  test('only rows whose _branched_from names the parent count', () async {
    await openList([
      sessionRow(id: 'p1', title: 'Original'),
      branchRow('b1', 'p1'),
      // A compression continuation or a sub-agent carries parent_session_id
      // and is not a branch.
      {
        ...sessionRow(id: 'continuation', title: 'Continued'),
        'parent_session_id': 'p1',
      },
    ]);

    final family = chat.branchFamilyOf(thread('p1'))!;

    expect(family.rows.map((row) => row.id), ['p1', 'b1']);
  });

  test('branchFamilies builds each family once from the loaded list', () async {
    await openList([
      sessionRow(id: 'p1', title: 'Original'),
      branchRow('b1', 'p1'),
      branchRow('b2', 'p1'),
      sessionRow(id: 'plain', title: 'Plain'),
    ]);

    final families = chat.branchFamilies();

    expect(families.keys, unorderedEquals(['p1', 'b1', 'b2']));
    for (final id in ['p1', 'b1', 'b2']) {
      expect(families[id]!.rows.map((row) => row.id), ['p1', 'b1', 'b2']);
    }
  });

  test('the menu offers Branches only when a family is passed', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    final without = macThreadMenuItems(l10n, pinned: false, manageable: true);
    final withFamily = macThreadMenuItems(
      l10n,
      pinned: false,
      manageable: true,
      branches: BranchFamilyOffer(onSelected: () {}),
    );

    expect(
      without.whereType<PopupMenuItem<ThreadAction>>().map((e) => e.value),
      isNot(contains(ThreadAction.branches)),
    );
    expect(
      withFamily.whereType<PopupMenuItem<ThreadAction>>().map((e) => e.value),
      contains(ThreadAction.branches),
    );
  });
}
