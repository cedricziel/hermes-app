import 'package:flutter_otel/flutter_otel.dart' show BreadcrumbTrail;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/widgets/branch_family_sheet.dart';
import 'package:hermes_app/src/chat/widgets/chat_branch_notice.dart';
import 'package:hermes_app/src/telemetry/breadcrumbs.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../support/fake_chat_transport.dart';
import '../support/fake_hermes_server.dart';
import '../support/pump_chat.dart';

FakeHermesServer _server() {
  final server = FakeHermesServer()
    ..on(
      'GET',
      '/api/sessions',
      sessionListBody([
        sessionRow(id: 'p1', title: 'The original', lastActive: 1780000300),
        sessionRow(id: 'b1', title: 'Try another way', lastActive: 1780000500)
          ..['_branched_from'] = 'p1',
        sessionRow(id: 'b2', title: 'Another branch', lastActive: 1780000400)
          ..['_branched_from'] = 'p1',
        sessionRow(id: 'plain', title: 'A plain chat', lastActive: 1780000200),
      ]),
    );
  for (final id in ['p1', 'b1', 'b2', 'plain']) {
    server.on('GET', '/api/sessions/$id/messages', messageListBody(id, []));
  }
  return server;
}

void main() {
  testWidgets('a chat with no provable family has no Branches entry', (
    tester,
  ) async {
    final server = _server();
    await pumpChatScreen(tester, server: server);
    await openThread(tester, 'A plain chat');

    await tester.tap(find.byKey(const Key('header-thread-actions')));
    await tester.pumpAndSettle();

    expect(find.text('Branches'), findsNothing);
  });

  testWidgets('Branches opens the loaded family, and a row opens that chat '
      'without sending anything', (tester) async {
    final server = _server();
    final transport = FakeChatTransport();
    final trail = BreadcrumbTrail();
    await pumpChatScreen(
      tester,
      server: server,
      transport: transport,
      providers: [Provider<Breadcrumbs>.value(value: Breadcrumbs.of(trail))],
    );

    await openThread(tester, 'Try another way');
    await tester.tap(find.byKey(const Key('header-thread-actions')));
    await tester.pumpAndSettle();
    expect(find.text('Branches'), findsOneWidget);

    await tester.tap(find.text('Branches'));
    await tester.pumpAndSettle();

    expect(find.byType(BranchFamilySheet), findsOneWidget);
    expect(find.text('The original'), findsWidgets);
    expect(find.text('Try another way'), findsWidgets);
    expect(find.text('Another branch'), findsWidgets);

    await tester.tap(find.text('Another branch').last);
    await tester.pumpAndSettle();

    // The sheet closed and the chosen chat is the one in front.
    expect(find.byType(BranchFamilySheet), findsNothing);
    expect(find.byType(ChatBranchNotice), findsOneWidget);
    expect(find.text('Another branch'), findsWidgets);
    expect(transport.sends, isEmpty);
    expect(transport.branches, isEmpty);

    final open = trail.recent.where(
      (crumb) => crumb.name == 'chat.branch_family.open',
    );
    expect(open, hasLength(1));
    expect(open.single.attributes, {'rows': '3'});
    expect(open.single.attributes.toString(), isNot(contains('original')));
    expect(open.single.attributes.toString(), isNot(contains('p1')));
    expect(open.single.attributes.toString(), isNot(contains('default')));
  });
}
