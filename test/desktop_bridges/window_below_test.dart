import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/desktop_bridges/window_below.dart';

WindowInfo _window(
  int pid,
  int id, {
  double x = 0,
  double y = 0,
  double width = 100,
  double height = 100,
  String app = 'app',
  String title = 'title',
}) => WindowInfo(
  app: app,
  title: title,
  bounds: WindowBounds(x: x, y: y, width: width, height: height),
  id: id,
  pid: pid,
);

void main() {
  const selfPid = 7;

  test('picks the first other-process window behind the app that overlaps', () {
    final self = _window(selfPid, 1);
    final behind = _window(9, 2, app: 'Browser');
    final further = _window(10, 3, app: 'Editor');

    final (window, frontmost) = pickWindowBelow(
      windows: [self, behind, further],
      selfPid: selfPid,
      selfBounds: self.bounds,
      selfWindowId: self.id,
    );

    expect(window?.app, 'Browser');
    expect(frontmost?.app, 'Browser');
  });

  test('skips every window of this process', () {
    final self = _window(selfPid, 1);
    final other = _window(selfPid, 2);
    final browser = _window(9, 3, app: 'Browser');

    final (window, frontmost) = pickWindowBelow(
      windows: [self, other, browser],
      selfPid: selfPid,
      selfBounds: self.bounds,
      selfWindowId: self.id,
    );

    expect(window?.app, 'Browser');
    expect(frontmost?.app, 'Browser');
  });

  test('frontmost is the first other process even in front of the app', () {
    final terminal = _window(8, 1, app: 'Terminal');
    final self = _window(selfPid, 2);
    final browser = _window(9, 3, app: 'Browser');

    final (window, frontmost) = pickWindowBelow(
      windows: [terminal, self, browser],
      selfPid: selfPid,
      selfBounds: self.bounds,
      selfWindowId: self.id,
    );

    expect(frontmost?.app, 'Terminal');
    expect(window?.app, 'Browser');
  });

  test('a window that does not overlap is not below', () {
    final self = _window(selfPid, 1);
    final far = _window(9, 2, x: 500, app: 'Browser');

    final (window, frontmost) = pickWindowBelow(
      windows: [self, far],
      selfPid: selfPid,
      selfBounds: self.bounds,
      selfWindowId: self.id,
    );

    expect(window, isNull);
    expect(frontmost?.app, 'Browser');
  });

  test('only this process on screen answers null for both', () {
    final self = _window(selfPid, 1);

    final (window, frontmost) = pickWindowBelow(
      windows: [self],
      selfPid: selfPid,
      selfBounds: self.bounds,
      selfWindowId: self.id,
    );

    expect(window, isNull);
    expect(frontmost, isNull);
  });

  test('an empty list answers null for both', () {
    final (window, frontmost) = pickWindowBelow(
      windows: const [],
      selfPid: selfPid,
      selfBounds: const WindowBounds(x: 0, y: 0, width: 1, height: 1),
    );

    expect(window, isNull);
    expect(frontmost, isNull);
  });

  test('the walk starts after the main window, not the first own window', () {
    final conversation = _window(selfPid, 3, app: 'Conversation');
    final self = _window(selfPid, 1);
    final browser = _window(9, 2, app: 'Browser');
    final editor = _window(10, 4, app: 'Editor');

    final (window, frontmost) = pickWindowBelow(
      windows: [conversation, browser, self, editor],
      selfPid: selfPid,
      selfBounds: self.bounds,
      selfWindowId: self.id,
    );

    expect(frontmost?.app, 'Browser');
    expect(window?.app, 'Editor');
  });

  test('with no own window the walk starts at the frontmost other window', () {
    final browser = _window(9, 1, app: 'Browser');

    final (window, frontmost) = pickWindowBelow(
      windows: [browser],
      selfPid: selfPid,
      selfBounds: const WindowBounds(x: 0, y: 0, width: 100, height: 100),
    );

    expect(window?.app, 'Browser');
    expect(frontmost?.app, 'Browser');
  });
}
