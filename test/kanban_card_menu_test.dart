import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/kanban/kanban_models.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_card.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_card_menu.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const todo = KanbanTask(id: 't1', title: 'Rotate keys', status: 'todo');

  Future<List<KanbanCardAction>> pump(
    WidgetTester tester, {
    required TargetPlatform platform,
    KanbanTask task = todo,
    bool selecting = false,
  }) async {
    final actions = <KanbanCardAction>[];
    tester.view.physicalSize = const Size(500, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHermesLightTheme(platform: platform),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: KanbanCardMenu(
              task: task,
              selecting: selecting,
              onAction: actions.add,
              child: KanbanCard(task: task),
            ),
          ),
        ),
      ),
    );
    return actions;
  }

  testWidgets('a right-click opens the menu and its pick reports', (
    tester,
  ) async {
    final actions = await pump(tester, platform: TargetPlatform.macOS);

    await tester.tap(find.text('Rotate keys'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();

    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Select'), findsOneWidget);
    expect(find.text('Move to…'), findsOneWidget);
    expect(find.text('Copy ID'), findsOneWidget);
    await tester.tap(find.text('Complete'));
    await tester.pumpAndSettle();

    expect(actions, [KanbanCardAction.complete]);
  });

  testWidgets('a secondary click opens the menu at the pointer', (
    tester,
  ) async {
    await pump(tester, platform: TargetPlatform.macOS);
    final point = tester.getCenter(find.text('Rotate keys'));

    await tester.tapAt(point, buttons: kSecondaryButton);
    await tester.pumpAndSettle();

    final left = tester.getTopLeft(find.text('Open')).dx;
    expect(left, greaterThanOrEqualTo(point.dx - 2));
    expect(left, lessThanOrEqualTo(point.dx + 40));
  });

  testWidgets('a secondary click opens the menu at the pointer on Material', (
    tester,
  ) async {
    await pump(tester, platform: TargetPlatform.android);
    final point = tester.getCenter(find.text('Rotate keys'));

    await tester.tapAt(point, buttons: kSecondaryButton);
    await tester.pumpAndSettle();

    final left = tester.getTopLeft(find.text('Open')).dx;
    expect(left, greaterThanOrEqualTo(point.dx - 2));
    expect(left, lessThanOrEqualTo(point.dx + 40));
  });

  testWidgets('a long press opens the menu on a touch platform', (
    tester,
  ) async {
    final actions = await pump(tester, platform: TargetPlatform.iOS);

    await tester.longPress(find.text('Rotate keys'));
    await tester.pumpAndSettle();

    expect(find.text('Select'), findsOneWidget);
    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();

    expect(actions, [KanbanCardAction.select]);
  });

  testWidgets('a done card has no Complete', (tester) async {
    await pump(
      tester,
      platform: TargetPlatform.macOS,
      task: const KanbanTask(id: 't2', title: 'Shipped', status: 'done'),
    );

    await tester.tap(find.text('Shipped'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();

    expect(find.text('Complete'), findsNothing);
    expect(find.text('Block'), findsOneWidget);
  });

  testWidgets('a blocked card has no Block', (tester) async {
    await pump(
      tester,
      platform: TargetPlatform.macOS,
      task: const KanbanTask(id: 't3', title: 'Waiting', status: 'blocked'),
    );

    await tester.tap(find.text('Waiting'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();

    expect(find.text('Block'), findsNothing);
    expect(find.text('Complete'), findsOneWidget);
  });

  testWidgets('selection mode offers no second Select', (tester) async {
    await pump(tester, platform: TargetPlatform.macOS, selecting: true);

    await tester.tap(find.text('Rotate keys'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();

    expect(find.text('Select'), findsNothing);
    expect(find.text('Open'), findsOneWidget);
  });
}
