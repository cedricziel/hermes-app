import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';

/// One window as the OS lists it: metadata only, never pixels.
class WindowInfo {
  const WindowInfo({
    required this.app,
    required this.title,
    required this.bounds,
    required this.id,
    required this.pid,
  });

  /// The owning application's display name (`kCGWindowOwnerName` on macOS).
  final String app;

  /// The window title. Empty when the OS withholds it.
  final String title;

  final WindowBounds bounds;

  /// The OS window number.
  final int id;

  /// The owning process.
  final int pid;

  Map<String, Object?> toJson() => {
    'app': app,
    'title': title,
    'bounds': bounds.toJson(),
    'id': id,
    'pid': pid,
  };
}

class WindowBounds {
  const WindowBounds({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  final double x;
  final double y;
  final double width;
  final double height;

  Map<String, Object?> toJson() => {
    'x': x,
    'y': y,
    'width': width,
    'height': height,
  };

  bool overlaps(WindowBounds other) =>
      x < other.x + other.width &&
      other.x < x + width &&
      y < other.y + other.height &&
      other.y < y + height;
}

/// What one enumeration attempt produced: the on-screen windows front to back,
/// this app's process, and an optional note about withheld titles; or why the
/// OS could not list them.
sealed class WindowEnumeration {
  const WindowEnumeration({required this.platform});

  final String platform;
}

class WindowsEnumerated extends WindowEnumeration {
  const WindowsEnumerated({
    required super.platform,
    required this.selfPid,
    required this.windows,
    required this.selfWindowId,
    this.note,
  });

  /// Every on-screen window this app owns shares this process id.
  final int selfPid;

  /// The main window's OS id. Other windows of this process (conversation
  /// windows) may sit above it, so the process id alone is not enough.
  final int selfWindowId;

  /// Front to back, as the OS returned them.
  final List<WindowInfo> windows;

  /// Why titles are missing, when the OS withholds them.
  final String? note;
}

class WindowsUnavailable extends WindowEnumeration {
  const WindowsUnavailable({
    required super.platform,
    required this.error,
    this.code,
  });

  final String error;

  /// The native side's stable marker, when it sent one; a reworded [error]
  /// never changes what the app does.
  final String? code;
}

/// The window directly underneath [selfBounds], and the frontmost window of
/// another process. Mirrors Hermes Desktop's `pickWindowBelow`: walk past every
/// window this process owns, then take the first other-process window whose
/// bounds overlap ours. `frontmost` is the first other-process window whether
/// or not it overlaps.
(WindowInfo?, WindowInfo?) pickWindowBelow({
  required List<WindowInfo> windows,
  required int selfPid,
  required WindowBounds selfBounds,
  int? selfWindowId,
}) {
  final others = windows.where((window) => window.pid != selfPid).toList();
  final frontmost = others.isEmpty ? null : others.first;
  final selfIndex = selfWindowId == null
      ? windows.indexWhere((window) => window.pid == selfPid)
      : windows.indexWhere((window) => window.id == selfWindowId);
  final behind = selfIndex == -1
      ? others
      : windows
            .skip(selfIndex + 1)
            .where((window) => window.pid != selfPid)
            .toList();

  WindowInfo? below;
  for (final window in behind) {
    if (window.bounds.overlaps(selfBounds)) {
      below = window;
      break;
    }
  }
  return (below, frontmost);
}

/// The answer when the main window is not on screen: a decline, so another
/// attached desktop can answer, not a result error.
const kMainWindowNotOnScreen = 'The Pocketwing main window is not on screen.';

/// The stable code the native side sends with [kMainWindowNotOnScreen], so a
/// reworded message never turns a decline into a result error.
const kMainWindowNotOnScreenCode = 'main_window_not_on_screen';

/// The JSON the `window.read` bridge answers with.
Map<String, Object?> windowReadAnswer(WindowEnumeration enumeration) {
  switch (enumeration) {
    case WindowsUnavailable(:final error, :final platform, :final code):
      return {'error': error, 'platform': platform, 'code': ?code};
    case WindowsEnumerated(
      :final platform,
      :final selfPid,
      :final selfWindowId,
      :final windows,
      :final note,
    ):
      final own = windows.where((window) => window.id == selfWindowId);
      final main = own.isEmpty ? null : own.first;
      if (main == null) {
        return {
          'error': kMainWindowNotOnScreen,
          'code': kMainWindowNotOnScreenCode,
          'platform': platform,
        };
      }
      final (below, frontmost) = pickWindowBelow(
        windows: windows,
        selfPid: selfPid,
        selfBounds: main.bounds,
        selfWindowId: selfWindowId,
      );
      return {
        'window': below?.toJson(),
        'frontmost': frontmost == null
            ? null
            : {'app': frontmost.app, 'title': frontmost.title},
        'platform': platform,
        'note': ?note,
      };
  }
}

/// Reads the on-screen window list from the host. macOS implements the channel;
/// every other platform answers that it cannot enumerate.
class WindowBelowChannel {
  WindowBelowChannel({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('hermes_app/window_below');

  final MethodChannel _channel;

  /// Whether the app's main window is on screen. A missing channel (Windows,
  /// Linux, tests) counts as visible; macOS answers from the main window.
  Future<bool> mainWindowVisible() async {
    try {
      return await _channel.invokeMethod<bool>('visible') ?? true;
    } on MissingPluginException {
      return defaultTargetPlatform != TargetPlatform.macOS;
    } on PlatformException {
      return defaultTargetPlatform != TargetPlatform.macOS;
    }
  }

  Future<WindowEnumeration> read() async {
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>('read');
      return _decode(raw);
    } on MissingPluginException {
      return WindowsUnavailable(
        platform: _platformName(),
        error: 'Window enumeration is not available on this platform.',
      );
    } on PlatformException catch (error) {
      return WindowsUnavailable(
        platform: _platformName(),
        error: error.message ?? 'Window enumeration failed.',
      );
    }
  }

  WindowEnumeration _decode(Map<String, Object?>? raw) {
    if (raw == null) {
      return WindowsUnavailable(
        platform: _platformName(),
        error: 'Window enumeration returned nothing.',
      );
    }
    final platform = raw['platform'] is String
        ? raw['platform']! as String
        : _platformName();
    final error = raw['error'];
    if (error is String && error.isNotEmpty) {
      final code = raw['code'];
      return WindowsUnavailable(
        platform: platform,
        error: error,
        code: code is String && code.isNotEmpty ? code : null,
      );
    }
    final selfPid = raw['selfPid'];
    final rows = raw['windows'];
    if (selfPid is! int || rows is! List) {
      return WindowsUnavailable(
        platform: platform,
        error: 'Window enumeration returned an unreadable answer.',
      );
    }
    final note = raw['note'];
    final selfWindowId = raw['selfWindowId'];
    if (selfWindowId is! int) {
      return WindowsUnavailable(
        platform: platform,
        error: 'Window enumeration did not name the main window.',
      );
    }
    final windows = <WindowInfo>[];
    for (final row in rows) {
      if (row is! Map) continue;
      final window = _window(row);
      if (window != null) windows.add(window);
    }
    return WindowsEnumerated(
      platform: platform,
      selfPid: selfPid,
      windows: windows,
      selfWindowId: selfWindowId,
      note: note is String && note.isNotEmpty ? note : null,
    );
  }

  WindowInfo? _window(Map<Object?, Object?> row) {
    final app = row['app'];
    final id = row['id'];
    final pid = row['pid'];
    final bounds = row['bounds'];
    if (app is! String || id is! int || pid is! int || bounds is! Map) {
      return null;
    }
    final x = bounds['x'];
    final y = bounds['y'];
    final width = bounds['width'];
    final height = bounds['height'];
    if (x is! num || y is! num || width is! num || height is! num) return null;
    final title = row['title'];
    return WindowInfo(
      app: app,
      title: title is String ? title : '',
      bounds: WindowBounds(
        x: x.toDouble(),
        y: y.toDouble(),
        width: width.toDouble(),
        height: height.toDouble(),
      ),
      id: id,
      pid: pid,
    );
  }

  String _platformName() {
    final name = defaultTargetPlatform.name;
    return name == TargetPlatform.macOS.name ? 'macos' : name.toLowerCase();
  }
}
