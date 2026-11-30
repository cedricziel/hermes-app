import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;

/// The label this app has always used for its own chats. Hermes has no
/// terminal prompt for it, so files and rendering are described by the
/// platform hint under [gatewaySessionSource] (see `platform_hint/`).
const gatewaySessionSource = 'hermes_app';

/// The label Hermes gives its desktop renderer. It is the only source whose
/// session offers the `desktop_ui` toolset and the server-to-client window
/// bridges, and it resolves the built-in `platform_hints.desktop` entry.
const desktopGatewaySessionSource = 'desktop';

/// The source a chat session this app creates carries, per platform.
///
/// Desktop builds are windowed clients that can answer the window bridge, so
/// they use Hermes' desktop surface. The phone builds have no windows to
/// enumerate and keep the app's own label.
String gatewaySessionSourceFor([TargetPlatform? platform]) {
  final target = platform ?? defaultTargetPlatform;
  return switch (target) {
    TargetPlatform.macOS ||
    TargetPlatform.windows ||
    TargetPlatform.linux => desktopGatewaySessionSource,
    _ => gatewaySessionSource,
  };
}
