import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/tool_progress.dart';
import 'package:hermes_app/src/chat/widgets/tool_call_card.dart';
import 'package:hermes_app/src/chat/widgets/tool_call_progress.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';
import 'package:hermes_app/src/widgets/busy_bar.dart';

const call = ToolCall(
  id: 'call-1',
  name: 'index_repository',
  summary: 'lib/src',
  status: ToolCallStatus.running,
);

Widget host(Widget child) => MaterialApp(
  theme: buildHermesLightTheme(),
  builder: (_, child) => AppThemeScopes(child: child!),
  home: Scaffold(
    body: SingleChildScrollView(child: SizedBox(width: 360, child: child)),
  ),
);

void main() {
  late ToolProgressStore progress;

  setUp(() => progress = ToolProgressStore());
  tearDown(() => progress.dispose());

  Future<void> pump(WidgetTester tester, {ToolCall shown = call}) => tester
      .pumpWidget(host(ToolCallCard(call: shown, toolProgress: progress)));

  testWidgets('a running call shows the percentage and the message', (
    tester,
  ) async {
    progress.update(
      call.id,
      const ToolProgress(
        progress: 42,
        total: 100,
        percent: 42,
        message: 'Indexing lib/src',
      ),
    );
    await pump(tester);

    expect(find.text('42%'), findsOneWidget);
    expect(find.text('Indexing lib/src'), findsOneWidget);
    expect(find.byType(BusyBar), findsOneWidget);
    expect(tester.widget<BusyBar>(find.byType(BusyBar)).value, 0.42);
  });

  testWidgets('a later report updates the same card in place', (tester) async {
    progress.update(
      call.id,
      const ToolProgress(progress: 42, total: 100, percent: 42),
    );
    await pump(tester);
    expect(find.text('42%'), findsOneWidget);

    progress.update(
      call.id,
      const ToolProgress(
        progress: 80,
        total: 100,
        percent: 80,
        message: 'Indexing tests',
      ),
    );
    await tester.pump();

    expect(find.text('42%'), findsNothing);
    expect(find.text('80%'), findsOneWidget);
    expect(find.text('Indexing tests'), findsOneWidget);
    expect(find.byType(ToolCallCard), findsOneWidget);
  });

  testWidgets('without a percentage only the message is drawn', (tester) async {
    progress.update(
      call.id,
      // The server said progress and total, but no percent: no share is
      // invented from them.
      const ToolProgress(
        progress: 3,
        total: 12,
        message: 'Reading lib/src/chat',
      ),
    );
    await pump(tester);

    expect(find.text('Reading lib/src/chat'), findsOneWidget);
    expect(find.byType(BusyBar), findsNothing);
    expect(find.textContaining('%'), findsNothing);
  });

  testWidgets('a report with nothing to draw adds no line', (tester) async {
    progress.update(call.id, const ToolProgress(progress: 3, total: 12));
    await pump(tester);

    expect(find.byType(ToolCallProgress), findsNothing);
    expect(find.byType(BusyBar), findsNothing);
  });

  testWidgets('a settled call shows no line, even with a report held', (
    tester,
  ) async {
    progress.update(
      call.id,
      const ToolProgress(progress: 42, total: 100, percent: 42),
    );
    await pump(tester, shown: call.copyWith(status: ToolCallStatus.completed));

    expect(find.text('42%'), findsNothing);
    expect(find.byType(ToolCallProgress), findsNothing);
  });

  testWidgets('clearing the report removes the line', (tester) async {
    progress.update(
      call.id,
      const ToolProgress(
        progress: 42,
        total: 100,
        percent: 42,
        message: 'Indexing lib/src',
      ),
    );
    await pump(tester);
    expect(find.text('42%'), findsOneWidget);

    progress.clearFor(call.id);
    await tester.pump();

    expect(find.text('42%'), findsNothing);
    expect(find.text('Indexing lib/src'), findsNothing);
  });

  testWidgets(
    'an opened card keeps the line under the header, above the details',
    (tester) async {
      progress.update(
        call.id,
        const ToolProgress(progress: 42, total: 100, percent: 42),
      );
      await tester.pumpWidget(
        host(
          ToolCallCard(
            call: call.copyWith(args: const {'path': 'lib/main.dart'}),
            toolProgress: progress,
            initiallyOpen: true,
          ),
        ),
      );

      expect(find.text('Raw arguments'), findsOneWidget);
      final bar = tester.getTopLeft(find.byType(BusyBar)).dy;
      expect(
        bar,
        greaterThan(tester.getTopLeft(find.text('index_repository')).dy),
      );
      expect(bar, lessThan(tester.getTopLeft(find.text('Raw arguments')).dy));
    },
  );

  testWidgets('a call without progress draws today\'s card', (tester) async {
    await pump(tester);

    expect(find.byType(ToolCallProgress), findsNothing);
    expect(find.text('index_repository'), findsOneWidget);
  });
}
