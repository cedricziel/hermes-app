import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/kanban/kanban_models.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_board_switcher.dart';
import 'package:hermes_app/src/theme/focus_ring.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';

import 'support/tooltip_finder.dart';

/// What [FocusRing] paints.
final _ring = find.byWidgetPredicate(
  (w) => w is CustomPaint && w.foregroundPainter is FocusRingPainter,
);

void main() {
  Future<void> pump(WidgetTester tester, KanbanBoardSwitcher switcher) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHermesLightTheme(platform: TargetPlatform.macOS),
        home: Scaffold(body: Center(child: switcher)),
      ),
    );
    await tester.pumpAndSettle();
  }

  KanbanBoardSwitcher switcher({
    String? selected = 'ops',
    List<KanbanBoardInfo>? boards,
    VoidCallback? onNewBoard,
    VoidCallback? onManage,
    ValueChanged<String>? onSelected,
  }) => KanbanBoardSwitcher(
    boards:
        boards ??
        const [
          KanbanBoardInfo(slug: 'default', name: 'Default', total: 2),
          KanbanBoardInfo(
            slug: 'ops',
            name: 'Ops team',
            total: 1,
            isCurrent: true,
          ),
        ],
    selected: selected,
    onSelected: onSelected ?? (_) {},
    onNewBoard: onNewBoard ?? () {},
    onManage: onManage ?? () {},
  );

  testWidgets('names the open board beside the board glyph', (tester) async {
    await pump(tester, switcher());

    expect(find.text('Ops team'), findsOneWidget);
    // With room for it, the board glyph stays beside the name.
    expect(find.byIcon(CupertinoIcons.square_grid_2x2), findsOneWidget);
    expect(find.tooltip('Switch board'), findsOneWidget);
  });

  testWidgets('the trigger is named and carries the open board as its value', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(tester, switcher());

    final data = tester
        .getSemantics(find.bySemanticsLabel('Switch board'))
        .getSemanticsData();
    expect(data.label, 'Switch board');
    expect(data.value, 'Ops team');
    expect(data.flagsCollection.isButton, isTrue);
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    handle.dispose();
  });

  testWidgets('keeps the board glyph when a scaled label cannot fit', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHermesLightTheme(platform: TargetPlatform.macOS),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(3)),
          child: child!,
        ),
        home: Scaffold(
          body: Center(child: SizedBox(width: 60, child: switcher())),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The label cannot fit the 28 pt control; the glyph still names it.
    expect(find.text('Ops team'), findsNothing);
    expect(find.byIcon(CupertinoIcons.square_grid_2x2), findsOneWidget);
    final data = tester
        .getSemantics(find.bySemanticsLabel('Switch board'))
        .getSemanticsData();
    expect(data.value, 'Ops team');
  });

  testWidgets('shows a keyboard focus ring when reached by Tab', (
    tester,
  ) async {
    resetFocusRingInput();
    addTearDown(forgetFocusRingWatchers);
    await pump(tester, switcher());
    expect(_ring, findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();

    expect(
      tester.binding.focusManager.primaryFocus?.hasFocus,
      isTrue,
      reason: 'the trigger takes focus from Tab',
    );
    expect(_ring, findsOneWidget);
  });

  testWidgets('offers a new board above managing them all', (tester) async {
    var newBoard = 0;
    var manage = 0;
    await pump(
      tester,
      switcher(onNewBoard: () => newBoard++, onManage: () => manage++),
    );

    await tester.tap(find.tooltip('Switch board'));
    await tester.pumpAndSettle();
    expect(find.text('New board…'), findsOneWidget);
    expect(find.text('Manage boards…'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('New board…')).dy,
      lessThan(tester.getTopLeft(find.text('Manage boards…')).dy),
    );

    await tester.tap(find.text('New board…'));
    await tester.pumpAndSettle();
    expect(newBoard, 1);
    expect(manage, 0);
  });

  testWidgets('with no boards, its menu has no divider and both actions', (
    tester,
  ) async {
    await pump(tester, switcher(boards: const [], selected: null));

    await tester.tap(find.tooltip('Switch board'));
    await tester.pumpAndSettle();

    expect(find.byType(PopupMenuDivider), findsNothing);
    expect(find.text('New board…'), findsOneWidget);
    expect(find.text('Manage boards…'), findsOneWidget);
  });

  testWidgets('the menu still switches boards', (tester) async {
    String? picked;
    await pump(tester, switcher(onSelected: (slug) => picked = slug));

    await tester.tap(find.tooltip('Switch board'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Default (2)'));

    expect(picked, 'default');
  });

  testWidgets('a board the list cannot name falls back to Boards', (
    tester,
  ) async {
    await pump(tester, switcher(selected: 'gone'));

    expect(find.text('Boards'), findsOneWidget);
  });
}
