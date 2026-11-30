import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_branch_family.dart';
import 'package:hermes_app/src/chat/widgets/branch_family_sheet.dart';
import 'package:hermes_app/src/chat/widgets/prompt_actions.dart';
import 'package:hermes_app/src/chat/widgets/prompt_edit_confirmation.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pump_on_platform.dart';

const _family = BranchFamily(
  parentId: 'p1',
  rows: [
    BranchFamilyRow(
      id: 'p1',
      title: 'Original plan',
      kind: BranchFamilyKind.original,
    ),
    BranchFamilyRow(
      id: 'b1',
      title: 'Try the other approach',
      kind: BranchFamilyKind.branch,
      current: true,
    ),
    BranchFamilyRow(
      id: 'b2',
      title: 'Nightly backup to the NAS',
      kind: BranchFamilyKind.branch,
    ),
  ],
);

void main() {
  group('PromptActions', () {
    testWidgets('offers Edit and calls it', (tester) async {
      var edits = 0;
      await pumpOnPlatform(
        tester,
        PromptActions(onEdit: () => edits++),
        platform: TargetPlatform.iOS,
      );

      expect(find.bySemanticsLabel('Edit prompt'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Edit prompt'));
      expect(edits, 1);
    });

    testWidgets('draws nothing when the prompt cannot be taken back', (
      tester,
    ) async {
      await pumpOnPlatform(
        tester,
        const PromptActions(),
        platform: TargetPlatform.android,
      );

      expect(find.byType(PromptActions), findsOneWidget);
      expect(find.bySemanticsLabel('Edit prompt'), findsNothing);
    });
  });

  group('confirmPromptEdit', () {
    testWidgets('names the dropped turns and says files are not restored', (
      tester,
    ) async {
      await pumpOnPlatform(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => confirmPromptEdit(
              context,
              const PromptEditPlan(text: 'Change me', droppedTurns: 3),
            ),
            child: const Text('Edit'),
          ),
        ),
        platform: TargetPlatform.iOS,
      );

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();

      expect(find.text('Edit this prompt?'), findsOneWidget);
      expect(
        find.text('3 later turns will be dropped. Files are not restored.'),
        findsOneWidget,
      );
      expect(find.text('Cancel'), findsOneWidget);
    });
  });

  group('BranchFamilySheet', () {
    testWidgets('lists the family and opens a chosen chat', (tester) async {
      BranchFamilyRow? opened;
      await pumpOnPlatform(
        tester,
        BranchFamilySheet(family: _family, onOpen: (row) => opened = row),
        platform: TargetPlatform.iOS,
      );

      expect(find.text('Original plan'), findsOneWidget);
      expect(find.text('Try the other approach'), findsOneWidget);
      expect(find.text('Nightly backup to the NAS'), findsOneWidget);
      expect(find.text('Branch, Current chat'), findsOneWidget);
      final row = tester.getSemantics(
        find.bySemanticsLabel('Nightly backup to the NAS, Branch'),
      );
      expect(row.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      expect(row.getSemanticsData().hint, 'Open Nightly backup to the NAS');

      await tester.tap(find.text('Nightly backup to the NAS'));
      expect(opened?.id, 'b2');
    });

    testWidgets('the open chat cannot be chosen again', (tester) async {
      BranchFamilyRow? opened;
      await pumpOnPlatform(
        tester,
        BranchFamilySheet(family: _family, onOpen: (row) => opened = row),
        platform: TargetPlatform.android,
      );

      await tester.tap(find.text('Try the other approach'));
      expect(opened, isNull);
    });
  });
}
