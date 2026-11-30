import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../l10n/l10n.dart';
import '../api/hermes_repositories.dart';
import '../chat/gateway/gateway_connection.dart';
import '../chat/gateway/hermes_gateway_transport.dart';
import '../chat/media/media_source.dart';
import '../chat/media/media_store.dart';
import '../chat/media/quick_look.dart';
import '../chat/reasoning_settings.dart';
import '../macos/mac_window.dart';
import '../quick_panel/quick_panel_app.dart';
import '../settings/theme_controller.dart';
import '../theme/hermes_theme.dart';
import '../theme/material_ui_bridge.dart';
import 'conversation_window_args.dart';
import 'conversation_window_screen.dart';
import 'desktop_conversation_windows.dart';
import 'window_api_client.dart';
import 'window_tool_image_loader.dart';

/// The conversation window [main] was started for: desktop_multi_window
/// starts each window's engine at `main(["multi_window", id, arguments])`.
/// Only macOS has conversation windows; null starts the app as usual.
({String windowId, String arguments})? conversationWindowLaunch(
  List<String> args, {
  bool? macOS,
}) {
  if (!(macOS ?? (!kIsWeb && Platform.isMacOS))) return null;
  return switch (args) {
    ['multi_window', final windowId, final arguments, ...] => (
      windowId: windowId,
      arguments: arguments,
    ),
    _ => null,
  };
}

/// Runs the engine of conversation window [windowId], which
/// desktop_multi_window started with [arguments]. Unlike the main engine it
/// starts no telemetry, notifications, app lock or share inbox, and holds no
/// session: every request gets its auth headers from the main window.
Future<void> runConversationWindow(String windowId, String arguments) async {
  if (QuickPanelLaunch.decode(arguments) case final panel?) {
    return runQuickPanel(windowId, panel);
  }
  final link = DesktopConversationWindowLink(windowId);
  final launch = ConversationWindowLaunch.decode(arguments);
  if (launch == null) return link.close();
  final args = launch.args;
  await MacWindow.initializeConversationWindow();

  final api = windowApiClient(args.baseUrl, link.headers);
  final repositories = HermesRepositories(api);
  final reasoning = ReasoningSettings();
  unawaited(reasoning.load());
  final transport = HermesGatewayTransport(
    connect: hermesGatewayConnect(
      baseUrl: args.baseUrl,
      authRequired: args.authRequired,
      api: api,
    ),
    showReasoning: () => reasoning.enabled,
  );

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeController()..load()),
        ChangeNotifierProvider.value(value: reasoning),
        Provider<MediaStore?>(
          lazy: false,
          create: (_) => MediaStore(
            source: HermesMediaSource(() => api),
            cacheDirectory: getApplicationCacheDirectory,
            quickLook: platformQuickLook(),
          ),
          dispose: (_, store) => store?.dispose(),
        ),
        // The window clears it when the main window locks (see
        // `ConversationWindowScreen`); its end frees the rest.
        windowToolImageLoaderProvider(),
      ],
      child: Builder(
        builder: (context) => MaterialApp(
          title: args.title,
          debugShowCheckedModeBanner: false,
          localizationsDelegates: [
            ...AppLocalizations.localizationsDelegates,
            ...kMaterialUiLocalizationsDelegates,
          ],
          supportedLocales: kReleasedLocales,
          theme: buildHermesLightTheme(),
          darkTheme: buildHermesDarkTheme(),
          themeMode: context.select<ThemeController, ThemeMode>((t) => t.mode),
          builder: (context, child) =>
              AppThemeScopes(child: MacWindowChrome(child: child!)),
          home: ConversationWindowScreen(
            args: args,
            draft: launch.draft,
            link: link,
            chat: repositories.chat,
            models: repositories.models,
            transport: transport,
            api: api,
          ),
        ),
      ),
    ),
  );
}
