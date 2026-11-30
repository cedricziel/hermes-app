import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/schedules/widgets/schedule_stop.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/widgets/adaptive_dialog.dart';

Future<void> _pumpRow(
  WidgetTester tester,
  StopRunState state, {
  String? error,
  VoidCallback? onStop,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildHermesLightTheme(),
      home: Scaffold(
        body: ScheduleStopRow(
          state: state,
          onStop: onStop ?? () {},
          error: error,
        ),
      ),
    ),
  );
}

/// A button that asks the stop question and remembers the answer.
Widget _questionHost(void Function(bool) onAnswer) => MaterialApp(
  theme: buildHermesLightTheme(),
  home: Scaffold(
    body: Builder(
      builder: (context) => TextButton(
        onPressed: () async =>
            onAnswer(await confirmStopRun(context, 'Morning brief')),
        child: const Text('Ask'),
      ),
    ),
  ),
);

Future<void> _pumpDialog(WidgetTester tester, TargetPlatform platform) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildHermesLightTheme(platform: platform),
      home: Scaffold(
        body: StopRunDialog(
          title: 'Stop this run?',
          message: 'It keeps its schedule.',
          cancelLabel: 'Keep running',
          confirmLabel: 'Stop run',
          onCancel: () {},
          onConfirm: () {},
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('a live run can be stopped', (tester) async {
    var taps = 0;
    await _pumpRow(tester, StopRunState.live, onStop: () => taps++);

    expect(find.text('Stops the run in progress'), findsOneWidget);
    await tester.tap(find.text('Stop run'));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('a sent stop waits and takes no second tap', (tester) async {
    var taps = 0;
    await _pumpRow(tester, StopRunState.stopping, onStop: () => taps++);

    expect(find.text('Stopping…'), findsOneWidget);
    expect(find.text('Waiting for the server'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.text('Stopping…'));
    await tester.pump();
    expect(taps, 0);
  });

  testWidgets('a lost answer is a line under the row', (tester) async {
    await _pumpRow(
      tester,
      StopRunState.live,
      error: "Couldn't confirm the stop. Check the run before trying again.",
    );

    expect(
      find.text(
        "Couldn't confirm the stop. Check the run before trying again.",
      ),
      findsOneWidget,
    );
    expect(find.text('Stops the run in progress'), findsOneWidget);
  });

  testWidgets('the question names the task, and Cancel sends nothing', (
    tester,
  ) async {
    bool? answer;
    await tester.pumpWidget(_questionHost((value) => answer = value));

    await tester.tap(find.text('Ask'));
    await tester.pumpAndSettle();

    expect(find.text('Stop this run?'), findsOneWidget);
    expect(
      find.text(
        '“Morning brief” stops at its next cancel check. '
        'The task keeps its schedule.',
      ),
      findsOneWidget,
    );
    expect(find.text('Keep running'), findsOneWidget);
    expect(find.text('Stop run'), findsOneWidget);

    await tester.tap(find.text('Keep running'));
    await tester.pumpAndSettle();
    expect(answer, isFalse);
    expect(find.text('Stop this run?'), findsNothing);
  });

  testWidgets('confirming the question answers true', (tester) async {
    bool? answer;
    await tester.pumpWidget(_questionHost((value) => answer = value));

    await tester.tap(find.text('Ask'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stop run'));
    await tester.pumpAndSettle();

    expect(answer, isTrue);
  });

  testWidgets('Cancel is the default on Apple and the stop stays destructive', (
    tester,
  ) async {
    await _pumpDialog(tester, TargetPlatform.iOS);

    final actions = tester
        .widgetList<AppDialogAction>(find.byType(AppDialogAction))
        .toList();
    expect(actions, hasLength(2));
    expect(
      actions.first.isDefault,
      isTrue,
      reason: 'Keep running is the safe answer',
    );
    expect(actions.first.isDestructive, isFalse);
    expect(
      actions.last.isDefault,
      isFalse,
      reason: 'the stop is never the default',
    );
    expect(actions.last.isDestructive, isTrue);
  });

  testWidgets('on Material neither button is the filled default', (
    tester,
  ) async {
    await _pumpDialog(tester, TargetPlatform.android);

    final actions = tester
        .widgetList<AppDialogAction>(find.byType(AppDialogAction))
        .toList();
    expect(actions, hasLength(2));
    expect(actions.every((action) => !action.isDefault), isTrue);
    expect(actions.last.isDestructive, isTrue);
  });
}
