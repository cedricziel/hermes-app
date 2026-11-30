import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;

import '../../l10n/l10n.dart';
import 'context/compress_entry.dart';
import 'context/pages/compress_flow.dart';

import 'context/context_controller.dart';

import '../voice/calls/active_call.dart';
import '../voice/calls/call_tones.dart';
import '../voice/calls/call_audio_decoder.dart';
import '../voice/calls/call_agent.dart';
import '../voice/calls/call_tts_lease.dart';
import '../voice/calls/voice_call.dart';
import '../voice/calls/voice_model_route.dart';
import '../voice/calls/call_microphone.dart';
import '../voice/calls/call_bridge.dart';
import '../voice/calls/portable_call_audio.dart';
import '../voice/calls/portable_call_settings.dart';
import '../voice/call_presentation.dart';
import '../voice/calls/call_readiness_checker.dart';
import '../voice/calls/call_speech_probe.dart';
import '../voice/voice_call_screen.dart';
import '../voice/dictation_dialog.dart';

import 'package:hermes_app/src/theme/breakpoints.dart';

import 'package:clock/clock.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:dio/dio.dart' show DioException;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_otel/flutter_otel.dart'
    show AppEventLogger, noopAppEventLogger;
import 'package:provider/provider.dart';
import 'package:stream_channel/stream_channel.dart' show StreamChannel;

import '../agent_messages/agent_message_watcher.dart' show AgentMessageFinds;
import '../api/hermes_repositories.dart';

import '../auth/auth_controller.dart';
import 'report_chat_bug.dart';
import 'drafts/draft_autosave.dart';
import 'drafts/draft_persistence.dart';
import 'drafts/draft_scope.dart';
import 'subagents/activity_selection.dart';
import '../auth/session_activity.dart';
import '../background/running_replies.dart';
import '../bot_screen/bot_screen_controller.dart';
import '../bot_screen/bot_screen_repository.dart';
import '../bot_screen/bot_screen_viewer_ids.dart';
import '../bot_screen/install/bot_screen_installs.dart';
import '../bot_screen/rfb/display_socket.dart';
import '../bot_screen/takeover_setting.dart';
import '../bot_screen/viewer/bot_screen_viewer_controller.dart';
import '../bot_screen/viewer/bot_screen_viewer_presenter.dart';
import '../handoff/handoff_controller.dart';
import '../handoff/handoff_activity.dart';
import '../messaging/messaging_screen.dart';
import '../messaging/hermes_messaging_repository.dart';
import '../mcp/hermes_mcp_repository.dart';
import '../files/files_telemetry.dart' show FilesOpenedFrom;
import '../files/open_files.dart';
import '../workspaces/hermes_workspaces_repository.dart';
import '../workspaces/ui/bound_working_directory.dart';
import '../workspaces/ui/workspace_flows.dart';
import '../workspaces/widgets/working_directory_line.dart'
    show workingDirectoryLineBelowBar;
import '../workspaces/workspace_telemetry.dart';
import '../mcp/mcp_servers_screen.dart';
import '../tools/hermes_tools_repository.dart';
import '../tools/tools_availability.dart';
import '../tools/tools_screen.dart';
import '../memory/memory_destination.dart';
import '../memory/memory_proposal_session.dart';
import '../memory/memory_proposals_repository.dart';
import '../memory/memory_waiting_count.dart';
import '../models/hermes_models_repository.dart';
import '../models/model_options_state.dart';
import '../models/widgets/model_setup_dialog.dart';
import '../live_activities/live_activities.dart';
import '../app_lock/app_lock_controller.dart';
import '../network/poll_backoff.dart';
import '../notifications/attention_notifier.dart';
import '../notifications/notification_service.dart';
import '../notifications/notification_settings.dart';
import '../notifications/request_notifications.dart' show accountHashFor;
import '../plugins/hermes_plugin_manager_repository.dart';
import '../plugins/plugins_screen.dart';
import '../profiles/profile_resolver.dart';
import '../profiles/chat_profiles.dart';
import 'gateway_connection_transport.dart';
import 'invalidation/change_invalidation_binding.dart';
import 'invalidation/change_signal.dart';
import '../profiles/hermes_profiles_repository.dart';
import '../profiles/profiles_screen.dart';
import '../profiles/soul/open_soul.dart';
import '../profiles/soul/soul_telemetry.dart' show SoulOpenedFrom;
import '../providers/providers_repository.dart';
import '../providers/providers_screen.dart';
import '../providers/widgets/connect_model_card.dart';
import '../providers/widgets/provider_form_models.dart' show ConnectCardKind;
import 'first_run_card.dart';
import '../settings/helper_models_screen.dart';
import '../screens/home_screen.dart';
import '../share/share_controller.dart';
import '../share/shared_item.dart';
import '../macos/dock/dock_menu_controller.dart';
import '../macos/mac_app.dart';
import '../macos/mac_commands.dart';
import '../navigation/keyboard_shortcuts.dart';
import '../macos/mac_sidebar.dart';
import '../macos/mac_toolbar.dart' show MacToolbarButton;
import '../macos/menu_bar_extra/menu_bar_extra_link.dart';
import '../server_care/replies_in_progress.dart';
import '../shell/shell_navigation.dart';
import '../skills/hermes_skills_repository.dart';
import '../skills/skills_screen.dart';
import '../surfaces/surface_snapshot_store.dart';
import '../surfaces/surface_snapshots.dart';
import '../telemetry/breadcrumbs.dart';
import '../telemetry/telemetry.dart';
import '../desktop_bridges/desktop_bridges.dart';
import '../settings/theme_controller.dart';
import '../theme/platform_chrome.dart';
import '../theme/app_icons.dart';
import '../widgets/named_icon_button.dart';
import '../widgets/adaptive_sheet.dart';
import '../profiles/profile_avatar_repository.dart';
import '../profiles/widgets/profile_avatar.dart';
import '../profiles/widgets/recipient_picker.dart';
import '../windows/conversation_window_args.dart';
import '../windows/conversation_windows.dart';
import 'attachments/attachment_source.dart';
import 'attachments/plugin_attachment_source.dart';
import '../telemetry/report_bug.dart';
import 'bound_branch_notice.dart';
import '../command_palette/chat_palette_source.dart';
import '../command_palette/palette_sources.dart';
import 'chat_controller.dart';
import 'queue_storage/queue_persistence.dart';
import 'chat_models.dart';
import 'chat_thread_bindings.dart';
import 'chat_open_requests.dart';
import 'chat_transport.dart';
import 'gateway/gateway_connection.dart';
import 'gateway/hermes_gateway_transport.dart';
import 'gateway/gateway_rpc_client.dart';
import '../api/session_source.dart';
import 'hermes_chat_repository.dart';
import 'reasoning_settings.dart';
import '../voice/composer_dictation.dart';
import '../voice/read_aloud.dart';
import '../voice/voice_support.dart';
import 'media/media_store.dart';
import 'prompt_library/prompt_insertion.dart';
import 'prompt_library/prompt_library_scope.dart';
import 'prompt_library/prompt_library_sheet.dart';
import 'prompt_library/prompt_library_store.dart';
import 'session_export_controller.dart';
import 'session_export_flow.dart';
import 'session_export_telemetry.dart';
import '../voice/voice_message_recording.dart';
import '../voice/voice_recording_view.dart';
import '../voice/dictation_settings.dart';
import '../voice/on_device_speech.dart';
import '../voice/voice_recorder.dart';
import '../watch/watch_complication.dart';
import 'slash_command.dart';
import '../bot_mode/bot_mode_chat_repository.dart';
import 'starter_context_loader.dart';
import 'starter_prompts.dart';
import 'activity/bound_activity_line.dart';
import 'activity/bound_activity_panel.dart';
import 'activity/bound_needs_you_dock.dart';
import 'activity/needs_you_queue.dart';
import 'activity/widgets/activity_panel.dart';
import 'widgets/chat_app_bar.dart';
import 'widgets/chat_header.dart';
import 'widgets/mac_chat_toolbar.dart';
import 'widgets/thread_actions_menu.dart';
import 'widgets/prompt_edit_confirmation.dart';
import 'widgets/branch_family_sheet.dart';
import 'chat_branch_family.dart';
import 'widgets/thread_sidebar.dart';
import 'widgets/new_chat_fab.dart';
import 'tool_value_budget.dart';
import 'parts/chat_part_receipts.dart';
import 'widgets/tool_call_expansion.dart';
import '../kanban/widgets/task_panel/kanban_task_sheet.dart';
import '../widgets/inspector_layout.dart';
import 'find/widgets/conversation_find_panel.dart';
import 'widgets/transcript_jump.dart';

part 'chat_screen_windows.dart';
part 'chat_screen_external_openings.dart';
part 'chat_screen_sharing.dart';
part 'chat_screen_recipients.dart';
part 'chat_screen_navigation.dart';
part 'chat_screen_composer.dart';
part 'chat_screen_drafts.dart';
part 'chat_screen_layout.dart';
part 'chat_screen_calls.dart';
part 'chat_screen_bot_screen.dart';
part 'chat_screen_read_aloud.dart';
part 'chat_screen_checkpoints.dart';
part 'chat_screen_export.dart';

/// The chat screen — Hermes's main destination once connected and signed
/// in: an assistant-ui-style thread UI with a persistent thread rail beside a
/// centered message column.
///
/// Threads and messages are read from the dashboard through [repository]
/// (defaulting to the signed-in [AuthController.api]). Messages go out
/// through [transport] and its reply streams into the thread; without one
/// the reply is a canned placeholder. Without any repository the screen shows
/// mock data (see `mock_chat_data.dart`).
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    this.repository,
    this.transport,
    this.profiles,
    this.models,
    this.providers,
    this.messaging,
    this.skills,
    this.plugins,
    this.mcp,
    this.tools,
    this.toolsAvailability,
    this.profileResolver,
    this.onShowChat,
    this.onExternalNavigation,
    this.onShareEntry,
    this.attachmentSource,
    this.openRequests,
    this.onOpenJob,
    this.navigation,
    this.starterContext,
    this.visible = true,
    this.shareEntry = 0,
    this.chatProfiles,
    this.voiceRecorder,
    this.callBridge,
    this.voiceMessageRecorder,
    this.displaySocketOpener,
    this.takeoverSetting,
    this.workspaces,
    this.onCompressConversation,
    this.promptLibrary,
  });

  final HermesChatRepository? repository;

  /// Reads the server's projects and folders and moves a chat to another
  /// folder; the connected dashboard's unless a test supplies its own.
  final HermesWorkspacesRepository? workspaces;
  final ChatTransport? transport;
  final HermesProfilesRepository? profiles;
  final HermesModelsRepository? models;

  /// Reads and changes the model providers of the chat's profile; the Model
  /// providers entries are absent without it.
  final ProvidersRepository? providers;
  final HermesMessagingRepository? messaging;
  final HermesSkillsRepository? skills;
  final HermesPluginManagerRepository? plugins;
  final HermesMcpRepository? mcp;

  /// The tools routes; the connected dashboard's when null. The Tools entry
  /// shows only while [toolsAvailability] says the server offers them.
  final HermesToolsRoot? tools;

  /// Whether the server offers Tools; the shell's when null. Without either
  /// there is no Tools entry.
  final ToolsAvailability? toolsAvailability;

  /// Where a chat with no profile works; the profiles' own unless given
  /// (tests do).
  final ProfileResolver? profileResolver;

  /// Reads what the welcome view's starter prompts are built from; the
  /// connected dashboard's when null.
  final StarterContextLoader? starterContext;

  /// Asks the host to bring the chat to the front, for a notification tap or
  /// shared content that arrives while something else is shown.
  final VoidCallback? onShowChat;

  /// Lets the host defer notification and share work until it can safely return to its root.
  final void Function(VoidCallback action, bool isLaunch)? onExternalNavigation;

  /// Recovers pending shares only if this explicit Chat entry is still current.
  final void Function(VoidCallback action, int entry)? onShareEntry;

  /// Where the attach control, drops and paste get their files; the platform's
  /// plugins unless a test supplies its own.
  final AttachmentSource? attachmentSource;

  /// Where another destination asks the chat to open a session.
  final ChatOpenRequests? openRequests;

  /// Called for a tapped notification that is about a scheduled task, which
  /// the chat cannot show.
  final void Function(NotificationTarget target)? onOpenJob;

  /// The shell's destinations, shown at the top of the thread sidebar: next to
  /// the chat on a wide layout, in the drawer on a narrow one.
  final Widget? navigation;

  /// Whether the shell currently shows this chat destination.
  final bool visible;

  /// Changes when the user explicitly enters Chat, including reselecting it.
  final int shareEntry;

  /// The profiles the window's sidebar switches between. The chat reports
  /// the profile it shows and follows a switch made there.
  final ChatProfiles? chatProfiles;

  /// The microphone for dictation; the platform's unless a test supplies its
  /// own.
  final VoiceRecorder? voiceRecorder;

  /// Makes the call's audio when a call starts; the platform's unless a test
  /// supplies its own.
  final CallBridge Function()? callBridge;

  /// Optional microphone override for draft audio attachments.
  final VoiceRecorder? voiceMessageRecorder;

  /// Opens the Bot Screen's display stream; the connected dashboard's unless
  /// a test supplies its own.
  final DisplaySocketOpener? displaySocketOpener;

  /// Whether to ask before taking over the Bot Screen; the signed-in
  /// account's own unless a test supplies one.
  final TakeoverSetting? takeoverSetting;

  /// Opens the compress confirmation for Chat > Compress Conversation…; the
  /// item stays off without it.
  final CompressConversationEntry? onCompressConversation;

  /// The prompts the user saved; the device's own store unless a test
  /// supplies one.
  final PromptLibraryStore? promptLibrary;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

/// Owns resources and lifecycle; private parts group feature behavior and layout.
class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  late final ChatController _chat;

  /// The palette's chat rows, registered while this screen is mounted. Made
  /// once: it holds the palette's own search.
  ChatPaletteSource? _paletteChatSource;

  /// The tool calls the reader opened in the open chat. Held here, above the
  /// list, so a row scrolled away and back or a list mounted anew keeps them;
  /// dropped when another chat or profile opens (`follow`) and with this
  /// screen, so on sign-out.
  final _toolCallExpansion = ToolCallExpansionStore();
  final _toolValueBudget = ToolValueBudget();

  /// What the user chose from the open chat's structured results, so a row
  /// rebuilt after scrolling away stays a receipt. Memory only; cleared when
  /// another chat or profile opens.
  final _partReceipts = ChatPartReceipts();

  /// Tells the update question how many replies this chat has running.
  RepliesInProgress? _repliesCount;
  int _runningReplies() => _chat.threads
      .where((thread) => thread.remote && thread.isReplying)
      .length;

  /// The requests that wait on the user in the open chat, which dock above
  /// the composer and mark the Activity button.
  late final NeedsYouQueue _needsYou;

  /// How many staged memory changes wait in the chat's profile, for the
  /// Memory entry; null without a dashboard connection.
  MemoryWaitingCount? _memoryWaiting;
  var _wasLoadingThreads = false;
  HandoffController? _handoff;
  HandoffRestore? _handoffRestore;
  DockMenuController? _dock;
  HermesProfilesRepository? _profiles;
  ProfileAvatarRepository? _avatars;
  AuthController? _avatarAuth;
  int? _avatarOwner;
  int? _bridgeOwner;
  List<HermesProfile> _recipients = const [];
  bool _profilesUnsupported = false;
  bool _recipientsLoading = false;
  bool _recipientsFailed = false;
  int _recipientRead = 0;
  int _recipientIntent = 0;
  (String?, String?) _composerOwner = (null, null);
  ChatThread? _composerThread;
  final _draftOwners = <ChatThread, (String?, String?)>{};
  final _drafts = <(String?, String?), TextEditingValue>{};
  final _draftFiles = <(String?, String?), List<SharedFile>>{};

  /// The stored drafts of the connected account, and the composer's way into
  /// them. Null where no provider offers them (a conversation window).
  DraftPersistence? _draftPersistence;
  DraftAutosave? _draftAutosave;

  /// Owners whose stored draft this screen has already asked for, so a
  /// controller change does not read again.
  final _draftRestored = <(String?, String?)>{};

  /// Bumps on each user edit, so a draft read that lands later cannot undo
  /// what was typed meanwhile.
  var _draftEdit = 0;

  /// Set while the screen itself sets the composer (a chat swap, a restore),
  /// whose text is not an edit to save.
  var _applyingDraft = false;
  HermesMessagingRepository? _messaging;
  HermesSkillsRepository? _skills;
  HermesPluginManagerRepository? _plugins;
  HermesMcpRepository? _mcp;
  HermesToolsRoot? _tools;
  ToolsAvailability? _toolsAvailability;
  HermesModelsRepository? _models;
  ProvidersRepository? _providers;
  HermesGatewayTransport? _ownedTransport;

  /// The Bot Screen of the chat's profile, and what it was made for.
  BotScreenController? _screen;
  BotScreenRepository? _screenRepository;
  ResolvedProfile? _screenProfile;

  /// The viewer ids the server minted for this app in this run, which tell a
  /// lease that is this device's from someone else's.
  final _viewerIds = BotScreenViewerIds();

  /// The live viewer while it is open, how to close it, and why it is being
  /// closed (the reason its hand back is logged with).
  BotScreenViewerController? _viewer;
  BotScreenViewerHandle? _viewerHandle;
  var _viewerCloseReason = 'close';
  AuthController? _screenAuth;
  ({GatewayRequester requests, GatewayConnectionTransport events})?
  _screenGateway;
  AppLockController? _screenLock;
  PromptLibraryStore? _promptLibrary;
  PromptLibraryScope? _promptLibraryScope;
  AuthController? _promptLibraryAuth;
  StreamSubscription<void>? _promptLibrarySignedOut;
  var _promptLibraryEvents = noopAppEventLogger;
  var _ownsPromptLibrary = false;

  /// App Lock, for the choices of a structured result: a covered screen has no
  /// send path, so the part reads as unavailable until it lifts.
  AppLockController? _appLock;
  StreamSubscription<bool>? _windowlessChanges;
  bool _windowless = false;
  SessionActivity? _sessionActivity;
  final _composerController = TextEditingController();
  VoiceCall? _voiceCall;
  PortableCallSettings? _callSettings;

  /// Where [_voiceCall] was announced, so this screen lets go of it on dispose.
  ActiveCallRegistry? _callRegistry;
  bool _callRouteOpen = false;
  bool _callHasEnded = true;
  ComposerDictation? _dictation;
  ReadAloud? _readAloud;
  ({String? profile})? _readAloudAsked;
  int _readAloudEpoch = 0;
  VoiceMessageRecording? _voiceRecording;
  (String?, String?)? _recordingOwner;
  List<SlashCommand> _slashCommands = const [];
  String? _slashContext;
  int _slashFetchGeneration = 0;
  bool _slashSending = false;
  bool _queueSending = false;
  final _composerFocus = FocusNode();
  final List<SharedFile> _attachments = [];
  late final AttachmentSource _attachmentSource;
  late final ShareController _share;

  /// A quote that waits for the threads to load.
  ({SharedQuote quote, bool held})? _pendingQuote;
  ({bool held, int link, int? owner})? _pendingShare;
  late final AttentionNotifier _attention;
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _chatsScaffoldKey = GlobalKey<ScaffoldState>();
  final _searchFocus = FocusNode();
  Timer? _activeRefreshTimer;
  MenuBarExtraLink? _menuBar;
  bool _activeRefreshInFlight = false;

  /// Skips 5-second ticks while the server cannot say which chats run, at
  /// most for a minute.
  final _activeRefreshBackoff = PollBackoff(maxSkipped: 11);
  bool _foreground = true;
  bool _routeVisible = true;
  ChangeInvalidationBinding? _listChanges;
  AgentMessageFinds? _finds;

  /// Whether the window is a Mac one, as of the last build.
  bool _mac = false;

  /// Whether the layout is wide (the inspector) or a phone (the sheet).
  bool _wide = false;

  /// Whether the Activity inspector is open; it stays open across chats.
  bool _activityOpen = false;

  /// Whether Find in Conversation is open over the chat.
  bool _findOpen = false;

  /// Whether the composer held the focus when Find opened, so closing it
  /// gives the caret back where the reader left it.
  bool _composerHadFocusBeforeFind = false;
  final _findJump = TranscriptJump();

  /// The profile and chat Find was opened on; another chat closes it.
  (String?, String?) _findOwner = (null, null);

  /// The agent whose detail the Activity panel shows; cleared when the chat
  /// or the profile changes and when the panel closes.
  final _agentSelection = ActivitySelection();

  /// The sheet of the Activity panel on a phone, while it is open.
  DraggableScrollableController? _activitySheet;
  bool _detailOpen = false;
  final _conversationNavigator = GlobalKey<NavigatorState>();

  /// The reply of the open thread that can be asked again: its last message,
  /// once that is a finished reply.
  final _latestReply = LatestReply();

  /// The composer text and owner right after a restore put the last prompt
  /// back, while the line saying so shows.
  ({(String?, String?) owner, String text})? _handedBack;

  /// The selected chat's context controller, listened to so Chat > Compress
  /// Conversation… follows it.
  ContextController? _menuContext;

  StarterContextLoader? _starterLoader;

  /// The "Export chat as JSON" controller, null while there is no API client,
  /// and what ends one early: App Lock, a sign-out, a new owner or server.
  SessionExportController? _export;
  AppLockController? _exportLock;
  AuthController? _exportAuth;
  StreamSubscription<void>? _exportSignedOut;
  var _exportWasLocked = false;
  int? _exportOwner;
  String? _exportServer;
  String? _exportProfile;

  /// Conversation windows (macOS); null elsewhere.
  ConversationWindows? _windows;
  StreamSubscription<void>? _mainFocused;

  /// The quick panel and this window never record at once: whichever starts
  /// last stops the other.
  StreamSubscription<void>? _panelTookVoice;
  var _recording = false;

  /// The last thread picked in the sidebar and when, to tell a double-click.
  ({String id, DateTime at})? _lastPick;

  /// The starter context of the profile last asked for, null until it has
  /// loaded.
  StarterContext? _starter;
  ({String? profile, DateTime at})? _starterRequest;

  /// Answers the desktop bridges for the chat this window shows.
  DesktopBridges? _desktopBridges;
  void Function()? _releaseDesktopBridges;

  @override
  void initState() {
    super.initState();
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    widget.openRequests?.addListener(_onOpenRequest);
    _finds = _maybeRead<AgentMessageFinds>()?..addListener(_onAgentMessages);
    _callSettings = _maybeRead<PortableCallSettings>()
      ?..addListener(_callSettingsChanged);
    final liveActivities = _maybeRead<LiveActivities?>();
    final appLock = _maybeRead<AppLockController>()
      ?..addListener(_appLockChanged);
    _appLock = appLock;
    final auth = _maybeRead<AuthController>();
    _attention = AttentionNotifier(
      service: _maybeRead<NotificationService>(),
      settings: _maybeRead<NotificationSettings>(),
      onOpen: _openFromNotification,
      activities: liveActivities,
      appLock: () => appLockHidesRequests(appLock),
      accountKey: () => signedInAccountKey(auth),
    );
    final repositories = HermesRepositories.maybeOf(context);
    final api = repositories?.api;
    _profiles = widget.profiles ?? repositories?.profiles;
    _messaging = widget.messaging ?? repositories?.messaging;
    _skills = widget.skills ?? repositories?.skills;
    _plugins = widget.plugins ?? repositories?.pluginManager;
    _mcp = widget.mcp ?? repositories?.mcp;
    _tools = widget.tools ?? repositories?.tools;
    _toolsAvailability =
        widget.toolsAvailability ?? _maybeRead<ToolsAvailability>();
    _toolsAvailability?.addListener(_toolsAvailabilityChanged);
    _models = widget.models ?? repositories?.models;
    _providers = widget.providers ?? repositories?.providers;
    _starterLoader =
        widget.starterContext ??
        (repositories == null ? null : StarterContextLoader(repositories));
    var transport = widget.transport;
    if (transport == null && api != null) {
      final auth = context.read<AuthController>();
      final telemetry = repositories?.telemetry.gateway();
      final reasoning = _maybeRead<ReasoningSettings>();
      transport = _ownedTransport = HermesGatewayTransport(
        connect: hermesGatewayConnect(
          baseUrl: auth.baseUrl!,
          authRequired: auth.status?.authRequired ?? true,
          api: api,
          telemetry: telemetry,
        ),
        telemetry: telemetry,
        events: repositories?.telemetry.events ?? noopAppEventLogger,
        showReasoning: reasoning?.streamChoice,
      );
    }
    if (transport is HermesGatewayTransport && auth?.baseUrl != null) {
      _avatars = ProfileAvatarRepository(
        transport.request,
        serverId: auth!.baseUrl!,
        accountId: auth.identity?.userId ?? '',
      );
    }
    _avatarAuth = auth;
    _avatarOwner = auth?.ownerGeneration;
    auth?.addListener(_checkAvatarOwner);
    if (_profiles != null) unawaited(_loadRecipients());
    if (auth?.verifiedOwner != null) {
      _sessionActivity = SessionActivity(auth!);
    }
    final queues = _maybeRead<QueuePersistence>();
    final drafts = _maybeRead<DraftPersistence>();
    _draftPersistence = drafts;
    _draftAutosave = drafts == null
        ? null
        : DraftAutosave(write: drafts.write, forget: drafts.delete);
    final breadcrumbs = _maybeRead<Breadcrumbs>() ?? Breadcrumbs.none;
    _initPromptLibrary(auth, repositories?.telemetry.events);
    // Only the main window reads folders: the repository needs the gateway
    // this screen owns.
    final workspaces =
        widget.workspaces ??
        (api != null && transport is HermesGatewayTransport
            ? HermesWorkspacesRepository(
                api.raw,
                transport.requestKeepingConnection,
                telemetry: WorkspaceTelemetry(
                  repositories!.telemetry,
                  breadcrumbs,
                ),
              )
            : null);
    _chat = ChatController(
      workspaces: workspaces,
      activity: _sessionActivity,
      queueStore: queues?.open,
      queueScope: queues == null
          ? null
          : (thread, profile) => queues.scopeFor(thread.id, profile),
      queueChanges: queues,
      canShowQueues: queues == null ? null : () => queues.visible,
      draftDelete: drafts == null
          ? null
          : (thread, profile) =>
                _ChatScreenDrafts(this)._deleteChatDraft(thread.id, profile),
      events: repositories?.telemetry.events ?? noopAppEventLogger,
      usageTelemetry: repositories?.telemetry ?? const ConnectionTelemetry(),
      repository: widget.repository ?? repositories?.chat,
      profiles: _profiles,
      profileResolver: widget.profileResolver,
      models: _models,
      transport: transport,
      appLock: appLock,
      botChats: transport is HermesGatewayTransport
          ? BotModeChatRepository(transport.request)
          : null,
      attention: _attention,
      liveActivities: liveActivities,
      onSurfaceChange: _maybeRead<SurfaceSnapshots?>()?.chatChanged,
      readSnapshot: _maybeRead<SurfaceSnapshotStore?>()?.read,
      watchStatus: _maybeRead<WatchComplicationStatus?>(),
      runningReplies: _maybeRead<RunningReplies?>(),
      report: _showMessage,
      onShowChat: () => widget.onShowChat?.call(),
      onOpenJob: (target) => widget.onOpenJob?.call(target),
      onOpenNewChat: _openNewChatFromNotification,
      onLaunchNotification: _openLaunchNotification,
      onOpened: _showDetail,
      breadcrumbs: _maybeRead<Breadcrumbs>() ?? Breadcrumbs.none,
      onPrefill: (draft) => _composerController.value = TextEditingValue(
        text: draft,
        selection: TextSelection.collapsed(offset: draft.length),
      ),
      onDraft: _draftFromLink,
      onHandBack: _handBackFromRestore,
      onSendNotice: _showSendNotice,
    )..addListener(_changed);
    _registerDesktopBridges(repositories);
    _initExport(repositories);
    _repliesCount = _maybeRead<RepliesInProgress>()?..attach(_runningReplies);
    _needsYou = needsYouQueueFor(
      _chat,
      breadcrumbs: _maybeRead<Breadcrumbs>() ?? Breadcrumbs.none,
      onArrived: (entry) {
        if (mounted) announceNeedsYou(context, entry.kind);
      },
    );
    if (transport != null && _skills != null) {
      _memoryWaiting = MemoryWaitingCount(
        MemoryProposalsRepository(
          MemoryProposalSession(transport),
          telemetry: repositories?.telemetry ?? const ConnectionTelemetry(),
        ),
      )..addListener(_memoryWaitingChanged);
      // A launch profile read that failed leaves no count; count when a later
      // read succeeds.
      _chat.profileResolver?.addListener(_launchProfileKnown);
    }
    if (auth != null &&
        transport is GatewayConnectionTransport &&
        _chat.repository != null) {
      final changes = _listChanges = ChangeInvalidationBinding(
        source: transport as GatewayConnectionTransport,
        auth: auth,
        resource: InvalidationResource.sessions,
        profile: () => _chat.profile,
        events: repositories?.telemetry.events ?? noopAppEventLogger,
      );
      var requestedGeneration = _chat.threadListGeneration;
      String? requestedProfile;
      changes.controller
          .register<({int generation, String profile, ThreadPage page})>(
            InvalidationResource.sessions,
            readSnapshot: (scope) async {
              final generation = requestedGeneration =
                  _chat.threadListGeneration;
              final profile = requestedProfile = scope.profile!;
              final page = await _chat.readThreadListPage(profile);
              return (generation: generation, profile: profile, page: page);
            },
            snapshotIsCurrent: (snapshot) =>
                _chat.active &&
                snapshot.generation == _chat.threadListGeneration &&
                snapshot.profile == _chat.profile &&
                !_chat.threadListInvalidationBlocked,
            applySnapshot: (snapshot) => _chat.applyInvalidatedThreads(
              snapshot.page,
              profile: snapshot.profile,
              generation: snapshot.generation,
            ),
            onFailure: (_) {
              final profile = requestedProfile;
              if (profile != null) {
                _chat.threadListInvalidationFailed(
                  profile: profile,
                  generation: requestedGeneration,
                );
              }
            },
          );
      changes.controller.addListener(_invalidationsChanged);
      _syncListChanges();
    }
    if (_chat.repository case final repository?) {
      final auth = _maybeRead<AuthController>();
      final baseUrl = auth?.baseUrl;
      _dictation = ComposerDictation(
        repository: repository,
        connect: api == null || baseUrl == null
            ? ([_ = const {}]) => Future.error(StateError('No dashboard'))
            : hermesMixedSocketConnect(
                baseUrl: baseUrl,
                authRequired: auth?.status?.authRequired ?? true,
                api: api,
                path: '/api/audio/transcribe-stream',
                telemetry: repositories?.telemetry.gateway(),
              ),
        recorder: widget.voiceRecorder ?? RecordVoiceRecorder(),
        field: _composerController,
        activity: _sessionActivity,
        profile: () => _chat.profile,
        settings: _maybeRead<DictationSettings>(),
        onDevice: _maybeRead<OnDeviceSpeech>(),
        breadcrumbs: _maybeRead<Breadcrumbs>() ?? Breadcrumbs.none,
      );
      _voiceRecording = VoiceMessageRecording(
        recorder: widget.voiceMessageRecorder ?? RecordVoiceRecorder(),
        activity: _sessionActivity,
        canRecord: () =>
            mounted &&
            _foreground &&
            widget.visible &&
            _routeVisible &&
            _chat.active &&
            _voiceCall?.ended != false &&
            _dictation?.controller.busy != true &&
            !_slashSending &&
            !_queueSending,
        onAttach: (file) {
          if (mounted && _recordingOwner == (_chat.profile, _chat.selectedId)) {
            _rebuild(() => _attachments.add(file));
          }
        },
        onError: _showMessage,
      );
      _voiceRecording!.addListener(_recordingChanged);
      unawaited(_dictation!.refresh());
      _refreshReadAloud();
    }
    _handoff = _maybeRead<HandoffController>();
    final restore = _handoffRestore = (activity, valid) async {
      final shown = await _showChat(activity.threadId, activity.profile, valid);
      return shown.opened;
    };
    _handoff?.bind(restore);
    _dock = _maybeRead<DockMenuController?>()
      ?..bind(this, open: _openFromDock, newChat: _newChatFromDock)
      ..addListener(_syncDock);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onOpenRequest(initial: true);
    });
    _composerController.addListener(_onComposerText);
    _composerController.addListener(_onDraftTextChanged);
    if (_chat.repository != null) {
      unawaited(
        _chat.loadThreads().then(
          (_) => WidgetsBinding.instance.addPostFrameCallback(
            (_) => _focusComposerOnLaunch(),
          ),
        ),
      );
      widget.chatProfiles?.attach(_chat.loadThreads);
    }
    _attachmentSource =
        widget.attachmentSource ?? PluginAttachmentSource.of(context);
    _share = context.read<ShareController>()..addListener(_onShared);
    if (widget.onExternalNavigation == null) {
      _absorbShared(held: true);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _queueShared(held: true, isLaunch: true);
      });
    }
    _windows = _maybeRead<ConversationWindows?>()?..addListener(_advertise);
    _menuBar = _maybeRead<MenuBarExtraLink?>()
      ?..connect(
        chat: _chat,
        openChat: _openFromMenuBar,
        newChat: _newFromMenuBar,
      );
    _mainFocused = _windows?.mainFocused.listen((_) => _refreshFromWindows());
    _panelTookVoice = _windows?.panelTookVoice.listen((_) {
      _dictation?.controller.cancel();
      unawaited(_voiceRecording?.cancel());
    });
    _dictation?.controller.addListener(_takeVoice);
    _initBotScreen(transport);
  }

  void _recordingChanged() {
    if (_voiceRecording?.phase == VoiceRecordingPhase.preparing) {
      _recordingOwner = (_chat.profile, _chat.selectedId);
      unawaited(_windows?.stopPanelDictation());
    }
  }

  void _takeVoice() {
    final recording = _dictation!.controller.busy;
    if (recording && !_recording) {
      unawaited(_voiceRecording?.cancel());
      unawaited(_windows?.stopPanelDictation());
    }
    _recording = recording;
  }

  void _invalidationsChanged() {
    if (mounted) setState(() {});
  }

  void _syncListChanges() => _listChanges?.sync(
    active: _foreground && widget.visible && _routeVisible,
    blocked: _chat.threadListInvalidationBlocked,
  );

  /// Counts the changes waiting in the chat's profile, or the launch profile
  /// when the chat has none of its own. With neither known (the shell reads
  /// the launch profile at connect) nothing is asked and no count shows.
  Future<void> _refreshMemoryWaiting({
    bool ifStale = false,
    bool supersede = false,
  }) async {
    final waiting = _memoryWaiting;
    if (waiting == null) return;
    final profile = _chat.profileResolver?.resolve(_chat.profile);
    await (ifStale
        ? waiting.refreshIfStale(profile)
        : waiting.refresh(profile, supersede: supersede));
  }

  void _launchProfileKnown() => unawaited(_refreshMemoryWaiting());

  void _memoryWaitingChanged() {
    if (mounted) setState(() {});
  }

  void _toolsAvailabilityChanged() {
    if (mounted) setState(() {});
  }

  void _changed() {
    if (!mounted) return;
    _syncListChanges();
    _syncBotScreen();
    _syncExport();
    final loading = _chat.loadingThreads;
    if (_wasLoadingThreads && !loading) {
      unawaited(_refreshMemoryWaiting());
    }
    _wasLoadingThreads = loading;
    final thread = _chat.selectedThread;
    final owner = (_chat.profile, _chat.selectedId);
    final picked = _agentSelection.key;
    if (picked != null &&
        (picked.threadId != _chat.selectedId ||
            picked.profile != _chat.profile)) {
      _agentSelection.clear();
    }
    final savedOwner = _draftOwners[thread];
    if (savedOwner != null &&
        savedOwner != owner &&
        savedOwner.$1 == owner.$1) {
      final draft = _drafts.remove(savedOwner);
      final files = _draftFiles.remove(savedOwner);
      if (draft != null) _drafts[owner] = draft;
      if (files != null) _draftFiles[owner] = files;
    }
    if (_findOpen && _findOwner != owner) {
      _findOpen = false;
      _findOwner = (null, null);
      _composerHadFocusBeforeFind = false;
    }
    if (_composerOwner != owner) {
      unawaited(_voiceRecording?.cancel());
      final adoptedSessionId =
          thread != null &&
          identical(_composerThread, thread) &&
          _composerOwner.$1 == owner.$1;
      final leaving = _composerOwner;
      if (adoptedSessionId) {
        _drafts.remove(leaving);
        _draftFiles.remove(leaving);
        // The chat kept its words under the id the server gave it; the row it
        // left goes, so nothing is restored into the next chat that has it.
        _ChatScreenDrafts(this)._forgetStoredDraft(leaving);
      } else {
        // What the composer held belongs to the chat being left.
        _ChatScreenDrafts(this)._flushDraft();
        _drafts[leaving] = _composerController.value;
        _draftFiles[leaving] = List.of(_attachments);
        _ChatScreenDrafts(this)
            ._setComposerQuietly(_drafts[owner] ?? TextEditingValue.empty);
        _attachments
          ..clear()
          ..addAll(_draftFiles[owner] ?? const []);
      }
      _composerOwner = owner;
      if (adoptedSessionId && _composerController.text.isNotEmpty) {
        // A send that keeps its words saves them under the new id.
        _ChatScreenDrafts(this)._draftTextChanged();
      }
    }
    _composerThread = thread;
    _ChatScreenDrafts(this)._restoreDraftFor(owner);
    if (thread != null) _draftOwners[thread] = owner;
    _dictation?.followProfile();
    _followReadAloudProfile();
    if (!_chat.loadingThreads) widget.chatProfiles?.showing(_chat.profile);
    _syncDock();
    setState(() {});
    if (!_chat.loadingThreads && !_chat.threadsFailed) {
      final pending = _pendingShare;
      if (pending != null) {
        _pendingShare = null;
        if (pending.link == _linkSeq &&
            pending.owner == _avatarAuth?.ownerGeneration) {
          _absorbShared(held: pending.held);
        }
      }
    }
    if (_pendingQuote != null && !_chat.loadingThreads) _deliverQuote();
    if (_whenLoaded != null && !_chat.loadingThreads) _runWhenLoaded();
    WidgetsBinding.instance.addPostFrameCallback((_) => _advertise());
    _onComposerText();
    if (!_chat.loadingThreads && _showsWelcome) _refreshStarter();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateActivePolling();
    WidgetsBinding.instance.addPostFrameCallback((_) => _advertise());
  }

  @override
  void didUpdateWidget(ChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shareEntry != oldWidget.shareEntry) {
      final entry = widget.shareEntry;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _queueShared(held: true, entry: entry);
      });
    }
    if (widget.visible != oldWidget.visible) {
      // The viewer is a route above the whole shell: it does not follow a
      // tab switch.
      if (!widget.visible) _closeViewer('close');
      _syncBotScreenGates();
      _updateActivePolling();
      WidgetsBinding.instance.addPostFrameCallback((_) => _advertise());
    }
  }

  void _updateActivePolling() {
    _routeVisible = ModalRoute.of(context)?.isCurrent != false;
    _syncListChanges();
    if (!_foreground || !widget.visible || !_routeVisible) {
      unawaited(_voiceRecording?.cancel());
    }
    final wasPolling = _activeRefreshTimer?.isActive ?? false;
    _activeRefreshTimer?.cancel();
    _activeRefreshTimer = null;
    if (!_foreground ||
        !widget.visible ||
        _chat.transport == null ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    // Polling again after a pause (back in front, the chat shown again)
    // tries at once rather than waiting out the failures before it.
    if (!wasPolling) _activeRefreshBackoff.reset();
    _activeRefreshTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
      if (_activeRefreshInFlight || !_activeRefreshBackoff.tick()) return;
      _activeRefreshInFlight = true;
      try {
        if (await _chat.refreshActive()) {
          _activeRefreshBackoff.succeeded();
        } else {
          _activeRefreshBackoff.failed();
        }
      } on Object catch (e, stack) {
        // refreshActive answers false on a failure, so this is a bug.
        reportBug(e, stack, 'the running chats refresh');
        _activeRefreshBackoff.failed();
      } finally {
        _activeRefreshInFlight = false;
      }
    });
  }

  T? _maybeRead<T>() {
    try {
      return context.read<T>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  void _registerDesktopBridges(HermesRepositories? repositories) {
    final transport = _chat.transport;
    if (transport is! HermesGatewayTransport) return;
    // Only a desktop build answers these. A phone that resumes a desktop
    // session is a bystander and must decline, not win the answer.
    if (gatewaySessionSourceFor() != desktopGatewaySessionSource) return;
    _bridgeOwner = _avatarAuth?.ownerGeneration;
    _desktopBridges = DesktopBridges(
      theme: _maybeRead<ThemeController>(),
      telemetry: repositories?.telemetry ?? const ConnectionTelemetry(),
    );
    final releases = [
      for (final method in desktopBridgeMethods)
        transport.registerServerRequestHandler(
          method,
          _answerDesktopBridge,
          stamp: () => _avatarAuth?.sessionExpiryGeneration,
          stillApplies: (request, stamp) =>
              mounted &&
              _showsSession(
                request.sessionId,
                expiry: stamp is int ? stamp : null,
              ),
        ),
    ];
    _releaseDesktopBridges = () {
      for (final release in releases) {
        release();
      }
    };
  }

  Future<Map<String, Object?>> _answerDesktopBridge(
    GatewayServerRequest request,
    Object connection,
  ) {
    final bridges = _desktopBridges;
    final transport = _chat.transport;
    if (bridges == null || transport is! HermesGatewayTransport) {
      throw const GatewayRpcException(
        kDesktopBridgeNotShownCode,
        kDesktopBridgeNotShownMessage,
      );
    }
    final expiry = _avatarAuth?.sessionExpiryGeneration;
    return bridges.answer(
      request,
      stillShown: () =>
          mounted &&
          transport.ownsGatewayConnection(connection) &&
          _showsSession(request.sessionId, expiry: expiry),
    );
  }

  /// Whether this window is showing [sessionId] with nothing covering it.
  bool _showsSession(String sessionId, {int? expiry}) {
    final thread = _chat.selectedThread;
    final transport = _chat.transport;
    final runtime = thread == null || transport is! HermesGatewayTransport
        ? null
        : transport.runtimeSessionOf(thread.id, profile: _chat.profile);
    final auth = _avatarAuth;
    return showsDesktopBridgeSession(
      requestSession: sessionId,
      runtimeSession: runtime,
      foreground: _foreground,
      visible: widget.visible,
      routeVisible: _routeVisible,
      detailVisible: _wide || _mac || _detailOpen,
      detailReady:
          _chat.active &&
          !_chat.loadingThreads &&
          !_chat.threadsFailed &&
          _chat.selectedThread != null,
      covered: _appLock?.covered ?? false,
      authorized:
          auth == null ||
          (auth.protectedRequestsAllowed &&
              auth.ownerGeneration == _bridgeOwner &&
              auth.sessionExpiryGeneration == expiry),
    );
  }

  var _notificationTapReceived = false;

  /// Counts the requests taken, so work for an earlier one can tell it was
  /// overtaken.
  var _linkSeq = 0;

  /// Work a link asked for on the thread list. Loading replaces that list and
  /// would drop a new chat made meanwhile, so it waits for the load to end.
  Future<void> Function()? _whenLoaded;

  void _showSendNotice(ChatSendNotice notice) {
    if (!mounted) return;
    _showMessage(switch (notice) {
      ChatSendNotice.stopCommand => context.l10n.chatNoticeStopCommand,
      ChatSendNotice.stopCommandElsewhere =>
        context.l10n.chatNoticeStopCommandElsewhere,
      ChatSendNotice.threadBusy => context.l10n.chatNoticeThreadBusy,
    });
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _chat.appLifecycleChanged(state);
    _foreground = state == AppLifecycleState.resumed;
    _voiceCall?.lifecycleChanged(state);
    _syncBotScreenGates();
    _updateActivePolling();
    if (state case AppLifecycleState.paused || AppLifecycleState.hidden) {
      _dictation?.controller.cancel();
      _ChatScreenDrafts(this)._flushDraft();
    }
    if (state == AppLifecycleState.paused) _chat.rememberRunningReplies();
    if (!_foreground) return;
    _chat.forgetRunningReplies();
    unawaited(_dictation?.refresh());
    _refreshReadAloud();
    _chat.checkConnection();
    unawaited(_chat.refreshModelOptionsOnResume());
    unawaited(_refreshMemoryWaiting(ifStale: true));
    if (!_chat.loadingThreads && _showsWelcome) _refreshStarter();
  }

  @override
  void dispose() {
    _releaseDesktopBridges?.call();
    _agentSelection.dispose();
    _disposeBotScreen();
    _windowlessChanges?.cancel();
    _appLock?.removeListener(_appLockChanged);
    _listChanges?.controller.removeListener(_invalidationsChanged);
    _listChanges?.dispose();
    _menuBar?.disconnect(_chat);
    // A replacement screen is built before this one is disposed.
    if (_handoffRestore case final restore?) _handoff?.unbind(restore);
    _handoff?.withdraw(this);
    _dock
      ?..removeListener(_syncDock)
      ..release(this);
    _activeRefreshTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.chatProfiles?.attach(null);
    widget.openRequests?.removeListener(_onOpenRequest);
    _finds?.removeListener(_onAgentMessages);
    _share.removeListener(_onShared);
    _mainFocused?.cancel();
    _panelTookVoice?.cancel();
    _windows?.removeListener(_advertise);
    _attention.dispose();
    _sessionActivity?.removeListener(_callOwnerChanged);
    _callSettings?.removeListener(_callSettingsChanged);
    _voiceCall?.removeListener(_callChanged);
    // A disposed call tells nobody that it ended; the registry ends it first
    // and keeps what the shell's strip still has to say. It acts only on the
    // call this screen attached, never on a newer screen's.
    if (_voiceCall case final call? when _callRegistry != null) {
      unawaited(_callRegistry!.release(call));
    }
    _voiceCall?.dispose();
    _menuContext?.removeListener(_menuContextChanged);
    _needsYou.dispose();
    _repliesCount?.detach(_runningReplies);
    _chat
      ..removeListener(_changed)
      ..dispose();
    _exportSignedOut?.cancel();
    _disposeExport();
    _avatarAuth?.removeListener(_checkAvatarOwner);
    _avatars?.dispose();
    _toolsAvailability?.removeListener(_toolsAvailabilityChanged);
    _chat.profileResolver?.removeListener(_launchProfileKnown);
    _memoryWaiting
      ?..removeListener(_memoryWaitingChanged)
      ..dispose();
    _ownedTransport?.close();
    _voiceRecording?.dispose();
    _dictation?.dispose();
    _readAloud?.cancel();
    _sessionActivity?.dispose();
    _composerController.removeListener(_onComposerText);
    _composerController.removeListener(_onDraftTextChanged);
    _draftAutosave?.flush();
    _draftAutosave?.close();
    _composerController.dispose();
    _composerFocus.dispose();
    _latestReply.dispose();
    _findJump.dispose();
    _searchFocus.dispose();
    _promptLibraryAuth?.removeListener(_onPromptLibraryScope);
    unawaited(_promptLibrarySignedOut?.cancel());
    final promptLibrary = _promptLibrary;
    final ownedPromptLibrary = _ownsPromptLibrary;
    _promptLibrary = null;
    _ownsPromptLibrary = false;
    if (ownedPromptLibrary) promptLibrary?.dispose();
    super.dispose();
  }

  // Keep registered callbacks as instance methods: extension tear-offs do not
  // retain callback identity across addListener/removeListener calls.
  void _onPromptLibraryScope() =>
      _ChatScreenComposer(this)._applyPromptLibraryScope();
  void _checkAvatarOwner() => _ChatScreenRecipients(this)._checkAvatarOwner();
  void _onComposerText() => _ChatScreenComposer(this)._onComposerText();
  void _onDraftTextChanged() => _ChatScreenDrafts(this)._draftTextChanged();
  void _handBackFromRestore(String text) =>
      _ChatScreenCheckpoints(this)._handBackFromRestore(text);
  void _menuContextChanged() =>
      _ChatScreenCheckpoints(this)._menuContextChanged();
  void _onOpenRequest({bool initial = false}) =>
      _ChatScreenExternalOpenings(this)._onOpenRequest(initial: initial);
  void _onShared() => _ChatScreenSharing(this)._onShared();
  void _onBotScreenGates() => _ChatScreenBotScreen(this)._syncBotScreenGates();

  void _onAgentMessages() {
    if (_finds!.profiles.contains(_chat.profile)) {
      unawaited(_chat.refreshThreadList());
    }
  }

  void _syncDock() => _ChatScreenWindows(this)._syncDock();
  void _advertise() => _ChatScreenWindows(this)._advertise();

  // State updates stay on the State instance, including those requested by parts.
  void _rebuild(VoidCallback update) => setState(update);

  void _appLockChanged() {
    if (mounted) {
      // A draft read refused while covered is tried once the app is back.
      _ChatScreenDrafts(this)._restoreDraftFor(_composerOwner);
      setState(() {});
    }
  }

  void _refreshReadAloud() =>
      unawaited(_ChatScreenReadAloud(this)._refreshReadAloud());
  void _followReadAloudProfile() {
    if (_readAloudAsked?.profile != _chat.profile) _refreshReadAloud();
  }

  @override
  Widget build(BuildContext context) {
    final source = _paletteSource();
    final screen = _buildScreen(context);
    return MacCommandScope(
      commands: _menuCommands(
        ios: platformChromeOf(context) == PlatformChrome.ios,
        files: filesShown(context),
      ),
      child: source == null
          ? screen
          : ProvidesPaletteSource(source: source, child: screen),
    );
  }

  ChatPaletteSource? _paletteSource() {
    final search = _chat.paletteSearch;
    if (search == null) return null;
    return _paletteChatSource ??= ChatPaletteSource(
      threadSearch: search,
      open: (hit) => _openHit(hit, remember: false),
    );
  }
}
