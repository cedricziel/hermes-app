import 'package:flutter_test/flutter_test.dart';

/// Taps [finder] once it can receive a hit at its centre. A snackbar, a
/// banner or another overlay may cover it for a moment; a plain tap would go
/// to the overlay and the intended action would never run.
Future<void> tapWhenHittable(
  WidgetTester tester,
  Finder finder, {
  Future<void> Function()? onBlocked,
}) async {
  var hittable = false;
  for (var i = 0; i < 100; i++) {
    final target = tester.renderObject(finder);
    final hit = tester.hitTestOnBinding(tester.getCenter(finder));
    if (hit.path.any((entry) => entry.target == target)) {
      hittable = true;
      break;
    }
    await onBlocked?.call();
    await tester.pump(const Duration(milliseconds: 100));
  }
  if (!hittable) fail('the target stayed covered');
  await tester.tap(finder);
}
