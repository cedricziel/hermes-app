import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:macos_window_utils/macos_window_utils.dart';

/// The height of the unified toolbar area at the top of a macOS window, which
/// the traffic lights are centred in.
const double kMacToolbarHeight = 52;

/// The room the traffic lights take at the left edge of the window.
const double kMacTrafficLightsWidth = 78;

const _channel = MethodChannel('hermes_app/window');

/// The macOS window around the app: a transparent title bar over a full-size
/// content view, so the sidebar can start at the top of the window.
abstract final class MacWindow {
  /// Whether the window has been set up. False in tests and off macOS, where
  /// nothing here may touch a native window.
  static bool enabled = false;

  /// The native title bar's height, which the content view extends under.
  static double titlebarHeight = 28;

  /// How long the system allows between the two presses of a double-click
  /// (`NSEvent.doubleClickInterval`), half a second until that is known.
  static Duration doubleClickInterval = const Duration(milliseconds: 500);

  /// Whether this engine runs a conversation window, whose chrome its runner
  /// sets up natively. macos_window_utils works on the main window only.
  static bool _conversation = false;

  static Future<void> initialize() async {
    if (kIsWeb || !Platform.isMacOS) return;
    try {
      await WindowManipulator.initialize();
      await WindowManipulator.makeTitlebarTransparent();
      await WindowManipulator.enableFullSizeContentView();
      await WindowManipulator.hideTitle();
      await WindowManipulator.setMaterial(
        NSVisualEffectViewMaterial.windowBackground,
      );
      await WindowManipulator.addToolbar();
      await WindowManipulator.setToolbarStyle(
        toolbarStyle: NSWindowToolbarStyle.unified,
      );
      final height = await WindowManipulator.getTitlebarHeight();
      if (height > 0) titlebarHeight = height;
      enabled = true;
    } on Object catch (error, stack) {
      debugPrint('Mac window setup failed: ${error.runtimeType}\n$stack');
    }
    await _readDoubleClickInterval();
  }

  /// Sets up a conversation window's engine, whose window the runner has
  /// already given its transparent title bar and toolbar.
  static Future<void> initializeConversationWindow() async {
    if (kIsWeb || !Platform.isMacOS) return;
    try {
      final height = await _channel.invokeMethod<double>('titlebarHeight');
      if (height != null && height > 0) titlebarHeight = height;
      _conversation = true;
      enabled = true;
    } on Object catch (error) {
      debugPrint('Conversation window setup failed: ${error.runtimeType}');
    }
    await _readDoubleClickInterval();
  }

  /// Keeps the system's double-click time, so a slower setting is counted as
  /// a double-click still. Its own failure leaves the default and the setup on.
  static Future<void> _readDoubleClickInterval() async {
    if (!enabled) return;
    try {
      final seconds = await _channel.invokeMethod<double>(
        'doubleClickInterval',
      );
      if (seconds != null && seconds > 0) {
        doubleClickInterval = Duration(microseconds: (seconds * 1e6).round());
      }
    } on Object catch (error) {
      debugPrint(
        'Mac window double-click interval failed: ${error.runtimeType}',
      );
    }
  }

  /// Makes the system materials follow the app's theme, not the system's.
  static Future<void> follow(Brightness brightness) => _run(
    'brightness',
    () => _conversation
        ? _channel.invokeMethod<void>(
            'setAppearance',
            brightness == Brightness.dark,
          )
        : WindowManipulator.overrideMacOSBrightness(
            dark: brightness == Brightness.dark,
          ),
  );

  /// Closes the window as its close button does.
  static Future<void> close() => _run(
    'close',
    () => _conversation
        ? _channel.invokeMethod<void>('close')
        : WindowManipulator.performClose(),
  );

  static Future<void> orderFront() =>
      _run('order front', WindowManipulator.orderFront);

  static Future<void> _run(String what, Future<void> Function() call) async {
    if (!enabled) return;
    try {
      await call();
    } on Object catch (error) {
      debugPrint('Mac window $what failed: ${error.runtimeType}');
    }
  }

  static Future<void> startDrag() =>
      _run('drag', () => _channel.invokeMethod<void>('startDrag'));

  /// Does what the system does when a title bar is double-clicked, as System
  /// Settings > Desktop & Dock sets it: fill, zoom, minimize or nothing.
  static Future<void> titlebarDoubleClick() => _run(
    'title bar double-click',
    () => _channel.invokeMethod<void>('titlebarDoubleClick'),
  );
}

/// Wraps the app so that, on macOS, its screens clear the title bar and the
/// window's materials follow the app's theme.
class MacWindowChrome extends StatefulWidget {
  const MacWindowChrome({super.key, required this.child});

  final Widget child;

  @override
  State<MacWindowChrome> createState() => _MacWindowChromeState();
}

class _MacWindowChromeState extends State<MacWindowChrome> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MacWindow.follow(Theme.of(context).brightness);
  }

  @override
  Widget build(BuildContext context) {
    if (!MacWindow.enabled) return widget.child;
    final media = MediaQuery.of(context);
    final top = MacWindow.titlebarHeight;
    return MediaQuery(
      data: media.copyWith(
        padding: media.padding.copyWith(top: top),
        viewPadding: media.viewPadding.copyWith(top: top),
      ),
      child: widget.child,
    );
  }
}

/// Lets the window be dragged by the area it covers, as a title bar does, and
/// answers a double-click on its empty room the way the system's title bar
/// setting says.
///
/// The Flutter view covers the native title bar, so AppKit never gets that
/// click; the runner performs the action on this area's behalf. The
/// double-click is counted with the system's own [MacWindow.doubleClickInterval]
/// rather than Flutter's fixed one, and it sits on a layer behind [child], not
/// around it: a gesture ancestor would hold every control's tap for the
/// double-click window and make the toolbar feel slow.
class MacWindowDragArea extends StatefulWidget {
  const MacWindowDragArea({super.key, required this.child});

  final Widget child;

  @override
  State<MacWindowDragArea> createState() => _MacWindowDragAreaState();
}

class _MacWindowDragAreaState extends State<MacWindowDragArea> {
  /// How near the second press must be to the first, as a title bar counts it.
  static const _slop = 8.0;

  DateTime? _pressedAt;
  Offset? _pressedAtPosition;

  void _pressed(PointerDownEvent event) {
    if (event.buttons != kPrimaryButton) {
      _forget();
      return;
    }
    final first = _pressedAt;
    final at = _pressedAtPosition;
    final now = clock.now();
    if (first != null &&
        at != null &&
        now.difference(first) <= MacWindow.doubleClickInterval &&
        (event.position - at).distance < _slop) {
      _forget();
      MacWindow.titlebarDoubleClick();
      return;
    }
    _pressedAt = now;
    _pressedAtPosition = event.position;
  }

  void _forget() {
    _pressedAt = null;
    _pressedAtPosition = null;
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onPanStart: (_) => MacWindow.startDrag(),
    child: Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            // A click that a tap wins here keeps the window from starting a
            // drag: with the pan as the arena's only member, the sweep would
            // hand it the pointer on release.
            onTap: () {},
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _pressed,
            ),
          ),
        ),
        widget.child,
      ],
    ),
  );
}
