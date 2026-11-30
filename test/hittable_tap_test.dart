import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/hittable_tap.dart';

void main() {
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
