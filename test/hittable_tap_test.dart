import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/hittable_tap.dart';

void main() {
  testWidgets('fails instead of tapping the covering overlay', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: [
            Center(
              child: TextButton(
                onPressed: () => taps++,
                child: const Text('send'),
              ),
            ),
            const Positioned.fill(
              child: AbsorbPointer(
                child: ColoredBox(color: Colors.transparent),
              ),
            ),
          ],
        ),
      ),
    );

    await expectLater(
      tapWhenHittable(tester, find.text('send')),
      throwsA(isA<TestFailure>()),
    );
    expect(taps, 0);
  });

  testWidgets('waits until the control is hittable', (tester) async {
    var taps = 0;
    var blocked = true;

    Widget app() => MaterialApp(
      home: Stack(
        children: [
          Center(
            child: TextButton(
              onPressed: () => taps++,
              child: const Text('send'),
            ),
          ),
          if (blocked)
            const Positioned.fill(
              child: AbsorbPointer(
                child: ColoredBox(color: Colors.transparent),
              ),
            ),
        ],
      ),
    );

    await tester.pumpWidget(app());
    final send = find.text('send');
    var unblocked = false;

    await tapWhenHittable(
      tester,
      send,
      onBlocked: () async {
        if (unblocked) return;
        unblocked = true;
        blocked = false;
        await tester.pumpWidget(app());
      },
    );

    expect(unblocked, isTrue);
    expect(taps, 1);
  });
}
