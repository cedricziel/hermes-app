import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/api/hermes_api_client.dart';
import 'package:hermes_app/src/auth/auth_controller.dart';
import 'package:hermes_app/src/bot_screen/takeover_setting.dart';
import 'package:hermes_app/src/bot_screen/viewer/bot_screen_viewer_controller.dart'
    show DisplaySocketOpener;
import 'package:hermes_app/src/chat/attachments/attachment_source.dart';
import 'package:hermes_app/src/chat/chat_screen.dart';
import 'package:hermes_app/src/chat/chat_transport.dart';
import 'package:hermes_app/src/chat/context/compress_entry.dart';
import 'package:hermes_app/src/chat/hermes_chat_repository.dart';
import 'package:hermes_app/src/chat/prompt_library/prompt_library_store.dart';
import 'package:hermes_app/src/chat/starter_context_loader.dart';
import 'package:hermes_app/src/chat/widgets/chat_composer.dart';
import 'package:hermes_app/src/chat/widgets/thread_sidebar.dart';
import 'package:hermes_app/src/macos/mac_commands.dart';
import 'package:hermes_app/src/models/hermes_models_repository.dart';
import 'package:hermes_app/src/profiles/profile_resolver.dart';
import 'package:hermes_app/src/profiles/chat_profiles.dart';
import 'package:hermes_app/src/providers/providers_repository.dart';
import 'package:hermes_app/src/profiles/hermes_profiles_repository.dart';
import 'package:hermes_app/src/share/share_controller.dart';
import 'package:hermes_app/src/theme/app_icons.dart';
import 'package:hermes_app/src/workspaces/hermes_workspaces_repository.dart';
import 'package:hermes_app/src/skills/hermes_skills_repository.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';
import 'package:hermes_app/src/voice/calls/call_bridge.dart';
import 'package:hermes_app/src/voice/voice_recorder.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'fake_hermes_server.dart';
import 'find_app_icon.dart';
import 'fake_share_inbox.dart';
import 'mac_commands_builder.dart';
import 'test_localizations.dart';

/// The composer's editable text; the sidebar's search field is another one.
final composerField = find.descendant(
  of: find.byKey(chatComposerFieldKey),
  matching: find.byType(EditableText),
);

/// Mounts the chat screen at desktop width. Without a [server] the screen
/// falls back to its mock data. With [commands], the screen offers its menu
/// bar commands there.
Future<void> pumpChatScreen(
  WidgetTester tester, {
  FakeHermesServer? server,
  HermesApiClient? api,
  bool withProfiles = false,
  // Where a chat with no profile works. Left out, a chat on a screen without
  // `withProfiles` resolves to `default`; pass one to test another launch
  // profile, or none known. The chat's own first list still asks the
  // repositories' resolver, so a chat stays profile-less when that read 404s.
  ProfileResolver? profileResolver,
  bool withSkills = false,
  HermesModelsRepository? models,
  ProvidersRepository? providersRepository,
  ChatTransport? transport,
  List<SingleChildWidget> providers = const [],
  bool settle = true,
  VoidCallback? onShowChat,
  void Function(VoidCallback, bool)? onExternalNavigation,
  AttachmentSource? attachmentSource,
  StarterContextLoader? starterContext,
  TargetPlatform? platform,
  MacCommandRegistry? commands,
  bool desktopKeys = false,
  VoiceRecorder? voiceRecorder,
  CallBridge Function()? callBridge,
  VoiceRecorder? voiceMessageRecorder,
  DisplaySocketOpener? displaySocketOpener,
  TakeoverSetting? takeoverSetting,
  ChatProfiles? chatProfiles,
  Widget Function(Widget app)? wrap,
  ThemeData? theme,
  Size size = const Size(1400, 900),
  ValueListenable<bool>? visible,
  HermesWorkspacesRepository? workspaces,
  CompressConversationEntry? onCompressConversation,
  PromptLibraryStore? promptLibrary,
}) async {
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.empty();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  // The chat's requests go through [api] when a test instruments its own.
  final client = api ?? server?.client();
  final app = MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthController>(create: (_) => AuthController()),
      ChangeNotifierProvider<ShareController>(
        create: (_) => ShareController(FakeShareInbox()),
      ),
      ...providers,
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      localizationsDelegates: kTestLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: theme ?? buildHermesLightTheme(platform: platform),
      builder: (context, child) {
        final scoped = AppThemeScopes(child: child!);
        return commands == null
            ? scoped
            : macCommandsBuilder(commands, desktopKeys: desktopKeys)!(
                context,
                scoped,
              );
      },
      home: _Visible(
        visible: visible,
        builder: (shown) => ChatScreen(
          visible: shown,
          repository: client == null ? null : HermesChatRepository(client.raw),
          profiles: withProfiles ? HermesProfilesRepository(client!.raw) : null,
          profileResolver:
              profileResolver ??
              (withProfiles ? null : ProfileResolver.known('default')),
          skills: withSkills ? HermesSkillsRepository(client!.raw) : null,
          models: models,
          providers: providersRepository,
          transport: transport,
          onShowChat: onShowChat,
          onExternalNavigation: onExternalNavigation,
          attachmentSource: attachmentSource,
          starterContext: starterContext,
          voiceRecorder: voiceRecorder,
          callBridge: callBridge,
          voiceMessageRecorder: voiceMessageRecorder,
          displaySocketOpener: displaySocketOpener,
          takeoverSetting: takeoverSetting,
          chatProfiles: chatProfiles,
          workspaces: workspaces,
          onCompressConversation: onCompressConversation,
          promptLibrary: promptLibrary,
        ),
      ),
    ),
  );
  await tester.pumpWidget(wrap == null ? app : wrap(app));
  if (settle) await tester.pumpAndSettle();
}

/// Builds [builder] with the latest value of [visible], or with true when
/// there is none.
class _Visible extends StatelessWidget {
  const _Visible({required this.visible, required this.builder});

  final ValueListenable<bool>? visible;
  final Widget Function(bool shown) builder;

  @override
  Widget build(BuildContext context) {
    final visible = this.visible;
    return visible == null
        ? builder(true)
        : ValueListenableBuilder<bool>(
            valueListenable: visible,
            builder: (_, shown, _) => builder(shown),
          );
  }
}

/// Opens the sidebar row titled [title]; the screen starts on the welcome
/// view, not on a thread.
Future<void> openThread(
  WidgetTester tester,
  String title, {
  bool settle = true,
}) async {
  await tester.tap(
    find.descendant(of: find.byType(ThreadSidebar), matching: find.text(title)),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Unfolds the sidebar's "More" section, which holds Profiles, Skills, Bots,
/// Plugins and MCP servers. Does nothing when it is already open.
Future<void> openSidebarMore(WidgetTester tester) async {
  final closed = find.descendant(
    of: find.byType(ThreadSidebar),
    matching: findAppIcon(AppIcons.chevronRight),
  );
  if (closed.evaluate().isEmpty) return;
  await tester.tap(closed);
  await tester.pumpAndSettle();
}
