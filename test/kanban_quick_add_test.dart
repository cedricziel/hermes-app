import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/kanban/widgets/kanban_quick_add.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    Future<bool> Function(String) onSubmit,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHermesLightTheme(),
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: KanbanQuickAdd(hint: 'Add a card', onSubmit: onSubmit),
          ),
        ),
      ),
    );
  }

  testWidgets('creates a card from a typed title, clears the field and keeps '
      'focus', (tester) async {
    final answer = Completer<bool>();
    final titles = <String>[];
    await pump(tester, (title) {
      titles.add(title);
      return answer.future;
    });

    await tester.enterText(find.byType(TextField), '  Update the docs  ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    // One frame with the request in flight, as a real network call has.
    await tester.pump();
    answer.complete(true);
    await tester.pumpAndSettle();

    expect(titles, ['Update the docs']);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, '');
    expect(
      field.focusNode!.hasFocus,
      isTrue,
      reason: 'the next card can be typed without another tap',
    );
  });

  testWidgets('sends nothing for an empty title', (tester) async {
    final titles = <String>[];
    await pump(tester, (title) async {
      titles.add(title);
      return true;
    });

    await tester.enterText(find.byType(TextField), '   ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(titles, isEmpty);
  });

  testWidgets('keeps the title when the card could not be created', (
    tester,
  ) async {
    await pump(tester, (_) async => false);

    await tester.enterText(find.byType(TextField), 'Update the docs');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Update the docs',
    );
  });

  testWidgets('shows a spinner and takes no second title while it runs', (
    tester,
  ) async {
    final answers = <Completer<bool>>[];
    await pump(tester, (_) {
      final answer = Completer<bool>();
      answers.add(answer);
      return answer.future;
    });

    await tester.enterText(find.byType(TextField), 'One');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    // A second Enter while the first request is out sends nothing.
    await tester.enterText(find.byType(TextField), 'Two');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    expect(answers, hasLength(1));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).enabled,
      isNot(false),
    );

    answers.single.complete(true);
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
