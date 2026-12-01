import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart' show DioException;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_otel/flutter_otel.dart';
import 'package:flutter_chat_core/flutter_chat_core.dart'
    show InMemoryChatController, Message;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../../l10n/l10n.dart' show l10nForPlatformLocale;
import '../background/running_replies.dart';
import '../core/safe_notifier.dart';
import '../bot_mode/bot_chat_context.dart';
import '../bot_mode/bot_mode_chat_repository.dart';
import '../memory/memory_decisions.dart';
import '../models/hermes_models_repository.dart';
import '../models/model_provider_option.dart';
import '../models/model_options_state.dart';
import '../live_activities/live_activities.dart';
import '../notifications/attention_notifier.dart';
import '../notifications/notification_service.dart';
import '../profiles/profile_resolver.dart';
import '../profiles/hermes_profiles_repository.dart';
import '../share/shared_item.dart';
import '../surfaces/chat_hints.dart';
import '../surfaces/surface_snapshot.dart'
    show
        PendingKind,
        PendingRequest,
        SurfaceSnapshot,
        kDefaultProfile,
        kMaxRecentChats;
import '../telemetry/breadcrumbs.dart';
import '../telemetry/telemetry.dart';
import '../watch/watch_complication.dart';
import '../workspaces/hermes_workspaces_repository.dart';
import '../workspaces/workspace_catalog_loader.dart';
import '../workspaces/workspace_models.dart';
import '../workspaces/workspace_paths.dart';
import '../workspaces/workspace_telemetry.dart' show WorkspaceMoveOutcome;
import 'chat_workspace_state.dart';
import 'checkpoints/action_telemetry.dart';
import 'checkpoints/chat_action_bridge.dart';
import 'checkpoints/checkpoints_controller.dart';
import 'checkpoints/checkpoints_transport.dart';
import 'checkpoints/transcript_outcome.dart';
import 'context/context_controller.dart';
import 'chat_controller_sync.dart';
import 'chat_message_kinds.dart' show kMetaSources;
import 'chat_message_mapper.dart';
import 'chat_branch_family.dart';
import 'chat_models.dart';
import 'chat_reply.dart';
import 'reply_diagnostics.dart';
import 'chat_transport.dart';
import 'tool_progress.dart';
import 'chat_warning_state.dart';
import 'chat_session_state.dart';
import 'owned_session_transport.dart';
import 'activity/working_summary.dart' show WorkingSummary;
import 'activity/working_summary_source.dart';
import 'report_chat_bug.dart';
import 'todo_plan/todo_plan_state.dart';
import 'moa_progress_state.dart';
import 'session_usage/session_usage_controller.dart';
import 'agent_work_transport.dart';
import 'subagents/chat_roster_environment.dart';
import 'subagents/subagent_repository.dart';
import 'subagents/subagent_roster.dart';
import 'side_results/side_result_state.dart';
import 'connector_operation_controller.dart';
import 'connector_operation_state.dart';
import 'connector_operation_transport.dart';
import 'gateway_connection_transport.dart';
import 'billing_verification_controller.dart';
import 'billing_verification_transport.dart';
import '../app_lock/app_lock_controller.dart';
import 'process_output_state.dart';
import 'reactions/reaction_state.dart';
import 'gateway/gateway_rpc_client.dart'
    show
        GatewayRpcException,
        GatewayConnectionClosed,
        GatewayReplyLost,
        GatewaySessionGone;
import 'hermes_chat_repository.dart';
import 'mock_chat_data.dart';
import 'queued_prompt.dart';
import 'queue_storage/queue_record.dart';
import 'queue_storage/durable_queue_store.dart';
import 'slash_command.dart';
import 'thread_housekeeping.dart';
import 'thread_search.dart';
import 'thread_sections.dart' show sessionFolderPath;
import 'widgets/message_actions.dart'
    show TurnAction, TurnActionProblem, TurnActionStatus, TurnProblemKind;
import '../telemetry/report_bug.dart';

part 'chat_controller_billing.dart';
part 'chat_controller_checkpoints.dart';
part 'chat_controller_subagents.dart';
part 'chat_controller_commands.dart';
part 'chat_controller_connectors.dart';
part 'chat_controller_history.dart';
part 'chat_controller_progress.dart';
part 'chat_controller_queues.dart';
part 'chat_controller_reactions.dart';
part 'chat_controller_requests.dart';
part 'chat_controller_sending.dart';
part 'chat_controller_session_binding.dart';
part 'chat_controller_session_state.dart';
part 'chat_controller_streaming.dart';
part 'chat_controller_surfaces.dart';
part 'chat_controller_voice.dart';
part 'chat_controller_workspace.dart';
part 'chat_controller_working.dart';

const couldNotOpenChat = 'Could not open that chat.';

/// The `session.active_list` statuses of a session that still runs a turn.
const _runningStatuses = {
  'starting',
  'waiting',
  'working',
  'streaming',
  'resuming',
};
const _couldNotStop = 'Could not stop the reply. Try again.';

/// The title of a chat that has no prompt yet.
const _newChatTitle = 'New chat';

/// Where the row under a branched chat's header stands.
enum BranchParentStatus {
  /// A tap opens the original.
  resting,

  /// A tap is reading where the original is; further taps are ignored.
  opening,

  /// Hermes said the original is gone; nothing more is sent for it.
  deleted,

  /// The last read got no usable answer; a tap asks again.
  unreachable,
}

/// How a pull to refresh of the chat list ended.
enum ThreadListRefreshResult {
  /// The first page was read and merged in.
  refreshed,

  /// The read failed or did not finish in time.
  failed,

  /// Nothing to refresh, or the list changed owner while it was waiting.
  skipped,
}

/// An external open interrupted by suspension, for owner-controlled recovery.
class InterruptedChatOpening {
  const InterruptedChatOpening({
    required this.target,
    required this.fetchMissing,
    this.prompt,
  });

  final NotificationTarget target;
  final bool fetchMissing;
  final String? prompt;
}

/// The chat's state without its screen: the threads of the active profile,
/// their messages, the replies streaming into them and the agent's input
/// requests.
///
/// Threads and messages are read through [repository]; without one it holds
/// mock data (see `mock_chat_data.dart`). Messages go out through [transport];
/// without one the reply is a canned placeholder.
///
/// Owns shared state and lifecycle. Feature implementations live in private
/// `chat_controller_*.dart` parts, behind the same public instance API.
/// Implementation names differ from public methods so internal calls still
/// dispatch through instance overrides.
class ChatController extends ChangeNotifier with SafeNotifier {
  ChatController({
    this.repository,
    this.profiles,
    ProfileResolver? profileResolver,
    this.models,
    this.transport,
    this.activity,
    this.appLock,
    this.billingBrowser,
    this.billingCopyCode,
    this.botChats,
    this.workspaces,
    this.queueStore,
    this.queueScope,
    this.queueChanges,
    this.canShowQueues,
    this.draftDelete,
    required this._attention,
    this.liveActivities,
    this.watchStatus,
    this.runningReplies,
    required this.report,
    this.onShowChat,
    this.onOpenJob,
    this.onOpenNewChat,
    this.onLaunchNotification,
    this.onOpened,
    this.onPrefill,
    this.onSurfaceChange,
    this.readSnapshot,
    this.onDraft,
    this.onHandBack,
    this.onSendNotice,
    this.breadcrumbs = Breadcrumbs.none,
    this.events = noopAppEventLogger,
    this.connectorBrowser,
    this.usageTelemetry = const ConnectionTelemetry(),
    this.replayGrace = const Duration(seconds: 20),
    this.reconnectRetry = const Duration(seconds: 15),
    this.lostAdoptWindow = const Duration(seconds: 45),
    DateTime Function()? now,
  }) : _clock = now ?? DateTime.now,
       // ignore: prefer_initializing_formals
       _profileResolver = profileResolver,
       _watchSource = watchStatus?.source() {
    final repository = this.repository;
    if (repository == null) {
      _threads = buildMockThreads();
      _selectedId = _threads.isNotEmpty ? _threads.first.id : null;
    } else {
      _threads = [];
      housekeeping = ThreadHousekeeping(
        repository: repository,
        threads: () => _threads,
        profile: () => _profile,
        changed: notifyListeners,
        report: report,
        reportBusy: onSendNotice == null
            ? null
            : () => onSendNotice?.call(ChatSendNotice.threadBusy),
        removed: _threadRemoved,
        prepareDelete: _prepareDeletion,
        history: _history,
        canWork: () => active,
        branch: transport == null ? null : branch,
        branchSupported: () => transport?.branchSupported != false,
      );
      search = ThreadSearch(
        (query) => repository.searchThreads(query, profile: _profile),
        searchAll: profiles == null ? null : _searchAllProfiles,
        recentStore: SharedPreferencesAsync(),
        canWork: () => active,
      );
      // The palette searches on its own: sharing the sidebar's object would
      // put the palette's query in the sidebar's field and replace its rows.
      paletteSearch = ThreadSearch(
        (query) => repository.searchThreads(query, profile: _profile),
        searchAll: profiles == null ? null : _searchAllProfiles,
        canWork: () => active,
      );
    }
    queueChanges?.addListener(_queueIdentityChanged);
    _activeActivity = activity?.value ?? true;
    activity?.addListener(_activityChanged);
    appLock?.addListener(_billingLockChanged);
    appLock?.addListener(_workspaceLockChanged);
    appLock?.addListener(_actionsLockChanged);
    _listenOwnedSessions();
    search?.setActivity(_activeActivity);
    paletteSearch?.setActivity(_activeActivity);
    housekeeping?.setActivity(_activeActivity);
    if (!_activeActivity) return;
    // Whatever an earlier run left is old news now that the app is in front.
    forgetRunningReplies();
    unawaited(runningReplies?.clearAnnounced());
  }

  /// The verified session owner closes this gate before transport suspension.
  final ValueListenable<bool>? activity;
  bool _activeActivity = true;
  int _activityEpoch = 0;

  /// Whether protected work can start or publish into this controller.
  bool get active => !disposed && _activeActivity && (activity?.value ?? true);
  bool _currentActivity(int epoch) => active && epoch == _activityEpoch;

  void _activityChanged() {
    if (disposed) return;
    final epoch = ++_activityEpoch;
    final next = activity!.value;
    _activeActivity = false;
    _suspendActivity();
    if (!next || disposed || epoch != _activityEpoch) return;
    _activeActivity = true;
    _listenOwnedSessions();
    housekeeping?.setActivity(true);
    search?.setActivity(true);
    paletteSearch?.setActivity(true);
    if (!_currentActivity(epoch)) return;
    unawaited(
      Future<void>.microtask(() {
        if (_currentActivity(epoch)) return _resumeActivity();
      }),
    );
  }

  void _suspendActivity() {
    _branchParent.clear();
    _ChatControllerSubagents(this)._clearSubagents();
    _stopHandBacks.clear();
    search?.setActivity(false);
    paletteSearch?.setActivity(false);
    housekeeping?.setActivity(false);
    _loadGeneration++;
    _forgetQuietModelRead();
    _openGeneration++;
    _activeRefresh++;
    _pauses++;
    _historyRetrying.clear();
    _loadingThreads = false;
    // A read that is cut short leaves its chat unloaded, so the transcript
    // keeps showing it as loading rather than as a new chat.
    _unloaded.addAll(_loadingMessages.keys);
    _loadingMessages.clear();
    _interruptedOpening = _requestedOpening ?? _interruptedOpening;
    _requestedOpening = null;
    _pendingTap = null;
    _pendingFetch = false;
    _pendingTapPrompt = null;
    _opening = Future<void>.value();
    for (final thread in _generations.keys.toList()) {
      _generations[thread] = ++_generationSeq;
    }
    _queueEpoch++;
    _queueRestoring.clear();
    _cancelQueueBindings();
    _loadedQueues.clear();
    _restoredQueues.addAll(
      _queues.keys.where(
        (thread) => _queues[thread]!.any((prompt) => prompt.durable != null),
      ),
    );
    _suspendedQueues.addAll(_queues.keys);
    _undoing.clear();
    _unconfirmedBranches.clear();
    _retrying.clear();
    _regenerating.clear();
    _interrupts.clear();
    _holds.clear();
    for (final subscription in _replies) {
      unawaited(subscription.cancel());
    }
    _replies.clear();
    _sendEnds.clear();
    _stopFollowing();
    _sending.clear();
    _cancelSettleWaits();
    _ChatControllerStreaming(this)._cancelReconnects();
    _replayEnds?.cancel();
    _ChatControllerCheckpoints(this)._actionsSuspended();
    notifyListeners();
  }

  Future<void> _resumeActivity() async {
    final epoch = _activityEpoch;
    final generation = _loadGeneration;
    if (repository == null) return;
    var profile = _profile;
    if (profile != null && profiles != null) {
      try {
        final known = await profiles!.list();
        if (!_currentActivity(epoch) || generation != _loadGeneration) return;
        if (!known.any((p) => p.name == profile)) {
          _threadsFailed = true;
          notifyListeners();
          return;
        }
      } on Object catch (error, stack) {
        reportChatBug(error, stack, 'the thread reload on resume');
        if (!_currentActivity(epoch) || generation != _loadGeneration) return;
        _threadsFailed = true;
        notifyListeners();
        return;
      }
    }
    if (!_currentActivity(epoch)) return;
    if (generation != _loadGeneration) return;
    await _loadThreads(profile, preserveSelection: true);
  }

  final HermesChatRepository? repository;
  final HermesProfilesRepository? profiles;

  /// Where a chat with no profile works; the profiles' own unless given.
  late final ProfileResolver? profileResolver =
      _profileResolver ?? profiles?.resolver;
  final ProfileResolver? _profileResolver;
  final HermesModelsRepository? models;
  final ChatTransport? transport;
  final AppLockController? appLock;
  final Future<bool> Function(Uri)? billingBrowser;
  final Future<void> Function(String)? billingCopyCode;
  final _billing = <(String?, String), BillingVerificationController>{};
  final _billingBindings = <(String?, String), OwnedSessionBinding>{};

  BillingVerificationController? billingVerificationIn(ChatThread thread) =>
      _ChatControllerBilling(this)._billingVerificationInImpl(thread);

  final BotModeChatRepository? botChats;

  /// Reads the server's projects and folders and moves a chat. Without one
  /// no folder is offered and nothing is moved.
  final HermesWorkspacesRepository? workspaces;
  final _workspace = _WorkspaceData();

  /// The folder picked for the selected new chat, or for the next one when
  /// none is selected. Never stored.
  WorkspaceChoice? get workspaceChoice =>
      _ChatControllerWorkspace(this)._workspaceChoiceImpl;

  /// Picks, or with null clears, the folder of the selected new chat. False
  /// for a chat that exists already: its folder changes by
  /// [moveWorkspace].
  bool chooseWorkspace(WorkspaceChoice? choice) =>
      _ChatControllerWorkspace(this)._chooseWorkspaceImpl(choice);

  /// The profile's projects and git roots, read once and kept while the
  /// welcome view shows; null without a repository. [profile] is the new
  /// chat's recipient, the current profile when null.
  WorkspaceCatalogLoader? workspaceCatalog({String? profile}) =>
      _ChatControllerWorkspace(this)._catalogFor(profile);

  /// The folder a new chat (not sent yet) runs in, as the catalog already
  /// read says: the folder picked for it, else the profile's
  /// `default_cwd`. Null for any other chat or when neither is known. Reads nothing: a catalog not
  /// read yet answers null.
  String? get draftWorkingDirectory =>
      _ChatControllerWorkspace(this)._draftWorkingDirectoryImpl;

  /// What the row above a new chat's composer shows.
  NewChatWorkspace newChatWorkspace({String? profile}) =>
      _ChatControllerWorkspace(this)._newChatWorkspaceImpl(profile);

  /// The server's project for [thread], from `info.project` of its creation.
  WorkspaceProjectRef? workspaceProjectOf(ChatThread thread) =>
      _workspace.projects[thread];

  /// The one-time notice that Hermes started [thread] elsewhere than picked.
  WorkspaceMismatch? workspaceMismatchOf(ChatThread thread) =>
      _workspace.mismatches[thread];

  void dismissWorkspaceMismatch(ChatThread thread) {
    if (_workspace.mismatches.remove(thread) != null) notifyListeners();
  }

  /// Whether the server offers moving a chat's folder; false once it said
  /// "unknown method" on this connection.
  bool get workspaceMoveSupported =>
      workspaces != null && !_workspace.moveUnsupported;

  /// Why [thread]'s folder cannot be changed now, or null when it can.
  WorkspaceMoveBlock? workspaceMoveBlock(ChatThread thread) =>
      _ChatControllerWorkspace(this)._moveBlockImpl(thread);

  WorkspaceMoveState workspaceMoveOf(ChatThread thread) =>
      _ChatControllerWorkspace(this)._moveStateImpl(thread);

  /// Moves the stored chat [thread] to [path] once, on the user's say-so.
  /// Returns why nothing was sent, or null when the move was sent: its
  /// outcome is [workspaceMoveOf]. The request is bound to [thread], not to
  /// whatever is selected when the answer comes, and is never sent again.
  Future<WorkspaceMoveBlock?> moveWorkspace(ChatThread thread, String path) =>
      _ChatControllerWorkspace(this)._moveWorkspaceImpl(thread, path);

  /// Reads [thread]'s row again after a move that could not be confirmed.
  /// Sends nothing else.
  Future<void> recheckWorkspaceMove(ChatThread thread) =>
      _ChatControllerWorkspace(this)._recheckWorkspaceMoveImpl(thread);

  final _branchParent = _BranchParentData();

  /// Where the row under [thread]'s header stands, or null when [thread] is
  /// not a branch.
  BranchParentStatus? branchParentStatusOf(ChatThread thread) =>
      _ChatControllerBranchParent(this)._branchParentStatusImpl(thread);

  /// The title of the chat [thread] was branched from, when the loaded list
  /// holds it and it has one.
  String? branchParentTitleOf(ChatThread thread) =>
      _ChatControllerBranchParent(this)._branchParentTitleImpl(thread);

  /// Whether a tap on [thread]'s original does anything now: it is the chat in
  /// front, App Lock is not covering it (unless [ignoringLock], for a menu item
  /// that is built while locked and must not wait for a rebuild when it lifts;
  /// the tap itself still checks) and no read is running or has found the
  /// original gone, and no list read is out (a read of another profile's list
  /// would take the open with it).
  bool canOpenBranchParent(ChatThread thread, {bool ignoringLock = false}) =>
      active &&
      (ignoringLock || !(appLock?.locked ?? false)) &&
      !_loadingThreads &&
      selectedId == thread.id &&
      switch (branchParentStatusOf(thread)) {
        BranchParentStatus.resting || BranchParentStatus.unreachable => true,
        _ => false,
      };

  /// Opens the chat [thread] was branched from: one read of where its
  /// compression chain ends, then the open by id. Sent once per tap, never
  /// resent, and the original is not changed.
  Future<void> openBranchParent(ChatThread thread) =>
      _ChatControllerBranchParent(this)._openBranchParentImpl(thread);

  /// Drops the picks, the catalogs and the notices: sign-out and Change
  /// Server, after which nothing of the folders is left for the next account.
  void clearWorkspaceState() {
    _ChatControllerWorkspace(this)._clearWorkspaceStateImpl();
    _branchParent.clear();
    notifyListeners();
  }

  /// The server's home folder, when the profile's catalog was read.
  String? get workspaceHome => _ChatControllerWorkspace(this)._homeImpl;

  /// Whether Change folder is offered for [thread]: see the details sheet, the
  /// Mac command and the thread menu.
  bool workspaceChangeOffered(ChatThread thread) =>
      _ChatControllerWorkspace(this)._changeOfferedImpl(thread);

  /// Whether the profile's folders were last asked for with no answer from
  /// the server. Never starts a read.
  bool get workspaceOffline => _ChatControllerWorkspace(this)._offlineImpl;

  /// The project that holds the folder [path] of [thread], when known.
  String? workspaceProjectNameOf(ChatThread thread, String path) =>
      _ChatControllerWorkspace(this)._projectNameOfImpl(thread, path);

  /// Bumped whenever the folders are dropped (sign-out, Change Server, App
  /// Lock): an open picker or confirmation closes when it changes.
  int get workspaceEpoch => _workspace.epoch;

  var _wasLocked = false;

  /// App Lock engaged: the draft pick, the catalogs and the notices go, and
  /// an open picker or confirmation closes. A move that is still being
  /// settled stays, so its outcome is not lost.
  void _workspaceLockChanged() {
    final locked = appLock?.locked ?? false;
    final engaged = locked && !_wasLocked;
    _wasLocked = locked;
    if (!engaged || disposed) return;
    _ChatControllerWorkspace(this)._workspaceLocked();
    _branchParent.dropReads();
    // The reports are server text (a path, a command); a covered chat keeps
    // none of it, as the billing and checkpoint state already do.
    toolProgress.clear();
    notifyListeners();
  }

  final Future<PromptQueueStore> Function()? queueStore;
  final QueueScope? Function(ChatThread thread, String? profile)? queueScope;
  final Listenable? queueChanges;
  final bool Function()? canShowQueues;

  /// Deletes a chat's stored composer draft when the chat itself is deleted.
  final Future<void> Function(ChatThread thread, String? profile)? draftDelete;

  bool get queuesVisible => _ChatControllerQueues(this)._queuesVisibleImpl;
  var _queueEpoch = 0;
  final _protectedSends = Expando<_ProtectedQueuedSend>();
  final _restoredQueues = <ChatThread>{};
  final _loadedQueues = <ChatThread>{};
  final _queuePreparing = <ChatThread>{};
  final _queueRemoving = <ChatThread>{};
  final _queueDispatching = <ChatThread>{};
  static const _queueMissingTarget =
      'This conversation is unavailable. Its queued prompts were kept in their original scope.';
  final _queueErrors = <ChatThread, String>{};
  final _queueUnavailable = <ChatThread>{};
  final _queueRestoring = <ChatThread, Future<bool>>{};
  final _hiddenQueueOrder = <ChatThread, List<(QueueScope, String)>>{};
  final _knownQueueAcceptance = <(String, String)>{};
  bool queueNeedsReview(ChatThread thread) =>
      _ChatControllerQueues(this)._queueNeedsReviewImpl(thread);
  bool queueBusy(ChatThread thread) =>
      _ChatControllerQueues(this)._queueBusyImpl(thread);
  String? queueErrorIn(ChatThread thread) =>
      _ChatControllerQueues(this)._queueErrorInImpl(thread);
  bool queueAvailable(ChatThread thread) =>
      _ChatControllerQueues(this)._queueAvailableImpl(thread);
  void queueReviewed(QueuedPrompt prompt) =>
      _ChatControllerQueues(this)._queueReviewedImpl(prompt);
  void inspectQueued(ChatThread thread) =>
      _ChatControllerQueues(this)._inspectQueuedImpl(thread);

  final _queueBindings = <ChatThread, Completer<bool>>{};
  final _bindingScopes = <ChatThread, QueueScope>{};

  Future<PromptQueueStore>? _openedQueueStore;
  final _enqueueing = <ChatThread>{};

  int _openGeneration = 0;

  /// Counts the chat opens so far; an open that was started earlier has been
  /// overtaken once this has moved on.
  int get openGeneration => _openGeneration;
  final AttentionNotifier _attention;

  /// Shows replies sent here as Live Activities; null where there are none.
  final LiveActivities? liveActivities;

  /// Tells the watch's complications what a reply sent here is doing; null
  /// where there is no watch.
  final WatchComplicationStatus? watchStatus;
  final WatchComplicationSource? _watchSource;

  /// The chats whose reply was running when the app left, for a background
  /// run to announce; null where there are no background runs.
  final RunningReplies? runningReplies;

  /// How long after the app returns the ending of a reply a background run
  /// announced may still arrive as a replay. Later than that, an ending is a
  /// new one.
  final Duration replayGrace;

  /// How long a reply that lost its connection waits before the next try at
  /// picking its turn up again, for as long as the chat stays in front. The
  /// app coming to the front, the chat being opened and a stop that reached the
  /// server try at once.
  final Duration reconnectRetry;

  /// How long after a reply was settled as lost the pick-up that follows may
  /// still hand it the turn it stood for (a reconnect answers within the
  /// transport's 20 s). A turn that starts later is another one and gets its
  /// own bubble.
  final Duration lostAdoptWindow;
  final DateTime Function() _clock;
  Timer? _replayEnds;

  /// Whether [runningReplies] holds what [rememberRunningReplies] wrote, so a
  /// reply that ends meanwhile is taken off it.
  var _replyListWritten = false;

  /// Counts the pauses, so that a return that is still asking the server does
  /// not wipe the list a later pause wrote.
  var _pauses = 0;

  /// The replies of chats that left the screen (another profile was opened, or
  /// this one loaded again) and have not ended: the threads on screen no longer
  /// show them, but the list for a background run must.
  final _carried = <(String?, String)>{};

  /// When each reply in the list was first remembered, so that pausing again
  /// does not make an old reply young; kept until its turn ends.
  final _rememberedSince = <(String?, String), DateTime>{};

  /// Tells the user something went wrong.
  final ValueChanged<String> report;

  /// Asks the host to bring the chat to the front.
  final VoidCallback? onShowChat;

  /// Delegates launch delivery before the controller applies its target.
  final ValueChanged<NotificationTarget>? onLaunchNotification;

  /// Called for a notification about a scheduled task.
  final void Function(NotificationTarget target)? onOpenJob;

  /// Called for a notification about a question that never reached Hermes.
  final void Function(NotificationTarget target)? onOpenNewChat;

  /// Called after a chat asked for from outside was selected.
  final VoidCallback? onOpened;

  /// Restores a draft returned by a command such as `/undo`.
  final ValueChanged<String>? onPrefill;

  /// Told when the chat list loaded, a reply ended or an input request
  /// opened, closed or expired, with what the system surfaces show of it.
  final void Function(SurfaceTrigger trigger, ChatHints hints)? onSurfaceChange;

  /// The snapshot the system surfaces show, which knows the open requests of
  /// every profile, as far as the last look at the server.
  final Future<SurfaceSnapshot?> Function()? readSnapshot;

  /// Adds text from a link to the composer, under what is typed there. It is
  /// never sent.
  final ValueChanged<String>? onDraft;

  /// Puts a prompt a full restore removed back into the composer, so the
  /// screen can say so; [onDraft] does it when this is not set.
  final ValueChanged<String>? onHandBack;

  /// Told what became of a prompt the user sent when it left no trace in the
  /// chat, so the screen says so in the user's language.
  final ValueChanged<ChatSendNotice>? onSendNotice;

  /// Notes what the user did, for a crash report. It is never given text,
  /// titles, profile names or ids.
  final Breadcrumbs breadcrumbs;

  /// What a reply that is lost, failed or waiting is diagnosed with.
  late final ReplyDiagnostics _diag = ReplyDiagnostics(
    events: events,
    now: _clock,
  );

  /// The app moved to [state]: logged while a reply runs, with how long the
  /// app was away on the return (see [ReplyDiagnostics.lifecycle]).
  void appLifecycleChanged(AppLifecycleState state) => _diag.lifecycle(
    state,
    replyRunning: _sending.isNotEmpty || _threads.any((t) => t.isReplying),
  );
  final AppEventLogger events;
  final ConnectionTelemetry usageTelemetry;
  final Future<bool> Function(Uri)? connectorBrowser;
  final _usage = <ChatThread, SessionUsageController>{};
  final _ownedBindings = <ChatThread, OwnedSessionBinding>{};
  StreamSubscription<OwnedSessionChange>? _ownedSubscription;

  final _subagents = <String, SubagentRoster>{};
  ChatRosterEnvironment? _subagentEnvironment;

  /// The agents the chat's replies delegated to, merged from their frames and
  /// `subagent.list`; null for a chat that is not stored on the server or
  /// when the controller is not active. It lives with the thread.
  SubagentRoster? subagentsIn(ChatThread thread) =>
      _ChatControllerSubagents(this)._subagentsInImpl(thread);

  final _moaStates = <ChatThread, MoaProgressState>{};
  final _moaBindings = <ChatThread, OwnedSessionBinding>{};
  final _moaForeground = <ChatThread, ChatMessage>{};
  final _moaUnavailable = <ChatThread>{};

  List<MoaProgress> moaIn(ChatThread thread) =>
      _ChatControllerProgress(this)._moaInImpl(thread);

  void moaDetailsOpened() =>
      _ChatControllerProgress(this)._moaDetailsOpenedImpl();

  final _todoPlans = <(String?, String), TodoPlanState>{};
  final _todoBindings = <(String?, String), OwnedSessionBinding>{};
  final _todoLive = <(String?, String), int>{};
  final _todoResumes =
      <(String?, String), (OwnedSessionBinding, Object, int)>{};

  TodoPlanState? todoPlanIn(ChatThread thread) =>
      _ChatControllerProgress(this)._todoPlanInImpl(thread);

  SessionUsageController? usageIn(ChatThread thread) =>
      _ChatControllerSessionBinding(this)._usageInImpl(thread);

  final _threadActions = <String, _ThreadActions>{};

  /// The File checkpoints of [thread], one controller per chat; null when the
  /// controller is not active, the transport has no checkpoints, or the chat
  /// is not stored on the server yet.
  CheckpointsController? checkpointsIn(ChatThread thread) =>
      _ChatControllerCheckpoints(this)._checkpointsInImpl(thread);

  /// The Context row of [thread], with the same rules as [checkpointsIn].
  ContextController? contextIn(ChatThread thread) =>
      _ChatControllerCheckpoints(this)._contextInImpl(thread);

  /// Whether Send is held for [thread]: from the confirmation of a full
  /// restore until it settles. A prompt submitted meanwhile is queued.
  bool sendHeldIn(ChatThread thread) =>
      _ChatControllerCheckpoints(this)._sendHeldInImpl(thread);

  /// The compress and restore outcome lines of [thread], oldest first.
  List<TranscriptOutcome> outcomeLinesIn(ChatThread thread) =>
      _ChatControllerCheckpoints(this)._outcomeLinesInImpl(thread);

  final _reactions = <ChatThread, ReactionState>{};

  /// The latest progress of the chat's running tool calls, by `tool_id`. The
  /// cards listen to it, so a `tool.progress` frame redraws one card's line
  /// and never touches a reply or rebuilds the transcript.
  final toolProgress = ToolProgressStore();

  /// Drops the progress of every call of [reply] that is no longer running: a
  /// settled call keeps no line, and the report does not outlive its call.
  void _forgetSettledProgress(ChatMessage reply) {
    for (final call in reply.toolCalls) {
      if (call.status != ToolCallStatus.running) {
        toolProgress.clearFor(call.id, runtimeId: call.runtimeId);
      }
    }
  }

  final _sideResults = <ChatThread, SideResultState>{};
  SideResultState? sideResultsIn(ChatThread thread) =>
      _ChatControllerSessionBinding(this)._sideResultsInImpl(thread);

  final _memoryDecisions = <ChatThread, MemoryDecisions>{};

  /// The staged memory writes of [thread], approved or rejected through its
  /// session. They are dropped with the thread.
  MemoryDecisions memoryDecisionsIn(ChatThread thread) =>
      _memoryDecisions.putIfAbsent(
        thread,
        () => MemoryDecisions(
          available: () => active && thread.remote && transport != null,
          run: (command) async => (await transport!.runSlashCommand(
            threadId: thread.id,
            profile: _profile,
            command: command,
          )).output,
          telemetry: usageTelemetry,
          breadcrumbs: breadcrumbs,
        ),
      );

  final _processOutputs = <ChatThread, ProcessOutputState>{};
  ProcessOutputState? processOutputsIn(ChatThread thread) =>
      _ChatControllerSessionBinding(this)._processOutputsInImpl(thread);

  final _connectorOperations =
      <(String?, String), ConnectorOperationController>{};
  final _connectorBindings = <(String?, String), OwnedSessionBinding>{};
  ConnectorOperationController? _connectionOperations;
  Object? _connectorConnection;
  StreamSubscription<GatewayConnectionEvent>? _connectorActivitySubscription;
  int _connectorActivityGeneration = 0;

  ConnectorOperationController? connectorOperationsIn(ChatThread thread) =>
      _ChatControllerConnectors(this)._connectorOperationsInImpl(thread);

  ConnectorOperationController? get connectionOperations =>
      _ChatControllerConnectors(this)._connectionOperationsImpl;

  /// The time the chat's deadlines are read against.
  DateTime get clockNow => _clock();

  void processOutputDetailsOpened() =>
      _ChatControllerSessionBinding(this)._processOutputDetailsOpenedImpl();

  final _warnings = <ChatThread, ChatWarningState>{};
  final _warningGenerations = <ChatThread, int>{};
  int _nextWarningGeneration = 0;

  final _sessionStates = <ChatThread, ChatSessionState>{};
  final _sessionActionGenerations = <ChatThread, int>{};
  int _nextSessionActionGeneration = 0;

  final _reclaimedQueueReview = <ChatThread>{};

  ChatSessionState? sessionStateIn(ChatThread thread) =>
      _ChatControllerSessionState(this)._sessionStateInImpl(thread);

  final _workingSource = WorkingSummarySource();

  /// What [thread] is doing now, for the activity line and the Mac toolbar's
  /// subtitle; null when nothing is working.
  WorkingSummary? workingSummaryIn(ChatThread thread) =>
      _workingSource.read(thread, workingInputsOf(this, thread));

  /// Whether the status [kind] of [thread] belongs to the turn running now.
  bool workingWaitIsCurrent(ChatThread thread, String kind) =>
      _ChatControllerWorking(this)._waitIsCurrentImpl(thread, kind);

  void sessionDetailsOpened() =>
      _ChatControllerSessionState(this)._sessionDetailsOpenedImpl();

  void reopenSession(ChatThread thread) =>
      _ChatControllerSessionState(this)._reopenSessionImpl(thread);

  List<AgentNotice> noticesIn(ChatThread thread) =>
      _ChatControllerSessionState(this)._noticesInImpl(thread);

  void dismissNotice(ChatThread thread, AgentNotice notice) =>
      _ChatControllerSessionState(this)._dismissNoticeImpl(thread, notice);

  void warningDetailsOpened() =>
      _ChatControllerSessionState(this)._warningDetailsOpenedImpl();

  ThreadHousekeeping? housekeeping;

  /// Whether the last chat asked for from outside could not be opened.
  bool get openFailed => _openFailed;
  bool _openFailed = false;

  void _failOpen() {
    _openFailed = true;
    breadcrumbs('chat.open.failed');
    report(couldNotOpenChat);
    notifyListeners();
  }

  /// The sidebar's session search; null without a repository.
  ThreadSearch? search;

  /// The command palette's session search; null without a repository. Its own
  /// object, with no saved searches, so the sidebar's stays as it was.
  ThreadSearch? paletteSearch;

  late List<ChatThread> _threads;
  List<ChatThread> get threads => _threads;

  bool _loadingThreads = false;
  bool get loadingThreads => _loadingThreads;
  bool _threadsFailed = false;
  bool get threadsFailed => _threadsFailed;

  /// The profile whose sessions are listed; null leaves it to the dashboard.
  String? _profile;
  String? get profile => _profile;
  int _loadGeneration = 0;

  ModelOptions? _modelOptions;
  ModelOptions? get modelOptions => _modelOptions;
  ModelOptionsState _modelOptionsState = ModelOptionsState.loading;
  int _modelOptionsGeneration = 0;

  ModelOptionsState get modelOptionsState =>
      models == null ? ModelOptionsState.unsupported : _modelOptionsState;

  /// The last state that was not a read in progress, which the welcome card
  /// keeps showing while its options are read again.
  ModelOptionsState _settledModelOptionsState = ModelOptionsState.loading;
  ModelOptionsState get settledModelOptionsState => models == null
      ? ModelOptionsState.unsupported
      : _settledModelOptionsState;

  /// Whether the current model can be used without guessing configuration.
  bool get modelSendAllowed {
    final state = modelOptionsState;
    if (state == ModelOptionsState.unsupported) return true;
    if (state == ModelOptionsState.incomplete) return false;
    final choice = modelChoice ?? _modelOptions?.current;
    if (choice == null) return false;
    if (_modelOptions?.model(choice) != null) return true;
    return state != ModelOptionsState.ready &&
        selectedThread?.remote == true &&
        choice.providerId.isNotEmpty &&
        choice.modelId.isNotEmpty;
  }

  /// Refreshes only the current profile's model discovery, preserving drafts.
  Future<void> refreshModelOptions() =>
      _loadModelOptions(_profile, _loadGeneration);

  Future<void>? _quietModelRefresh;

  /// Reads the current profile's model options again without leaving the
  /// ready state: the pill keeps showing what it has until the answer
  /// arrives, and a failed read changes nothing. One read at a time. Used
  /// when a new chat starts, the app comes back and the picker opens, so the
  /// pill follows a default model changed on the server. A pick the user made
  /// is untouched.
  Future<void> refreshModelOptionsQuietly() {
    if (!active || models == null) return Future.value();
    if (_modelOptionsState == ModelOptionsState.loading) return Future.value();
    final epoch = _quietReadEpoch;
    return _quietModelRefresh ??=
        _loadModelOptions(_profile, _loadGeneration, quiet: true).whenComplete(
          () {
            _quietModelRefresh = null;
            if (epoch == _quietReadEpoch) _lastQuietModelRead = _clock();
          },
        );
  }

  DateTime? _lastQuietModelRead;
  int _quietReadEpoch = 0;

  /// Forgets the last quiet read, so the next resume reads at once. A read
  /// still out for the old profile or owner does not stamp afterwards.
  void _forgetQuietModelRead() {
    _quietReadEpoch++;
    _lastQuietModelRead = null;
  }

  /// How soon after the last finished quiet read a foreground resume reads
  /// again, so a brief inactive-to-resumed flap (Control Centre, a system
  /// dialog, the App Lock prompt) does not fetch.
  static const modelResumeInterval = Duration(seconds: 30);

  /// [refreshModelOptionsQuietly] for a return to the foreground: skipped
  /// within [modelResumeInterval] of the last finished quiet read.
  Future<void> refreshModelOptionsOnResume() {
    final last = _lastQuietModelRead;
    if (last != null && _clock().difference(last) < modelResumeInterval) {
      return Future.value();
    }
    return refreshModelOptionsQuietly();
  }

  bool _warmingUnchanged = false;

  /// A "Check again" on the loading card found the options still warming:
  /// the card gives up waiting and asks to connect. Cleared by any answer
  /// that is not warming and by a profile switch.
  bool get warmingUnchanged => _warmingUnchanged;

  /// The loading card's "Check again": reads the options again and notes
  /// whether they are still warming.
  Future<void> checkModelOptionsAgain() async {
    final wasWarming = _modelOptions?.warming == true;
    await refreshModelOptions();
    if (wasWarming && _modelOptions?.warming == true) {
      _warmingUnchanged = true;
      notifyListeners();
    }
  }

  /// The model picked before there is a thread to hold it.
  ModelChoice? _newChatModel;

  /// The model picked for the selected thread, or for a new one.
  ModelChoice? get modelChoice {
    final selected = selectedThread;
    return selected == null ? _newChatModel : selected.modelChoice;
  }

  void chooseModel(ModelChoice choice) {
    if (!active || (models != null && _modelOptions?.model(choice) == null)) {
      return;
    }
    final selected = selectedThread;
    if (selected == null) {
      _newChatModel = choice;
    } else {
      selected.modelChoice = choice;
    }
    notifyListeners();
  }

  final _unloaded = <String>{};

  /// Threads whose first page of messages could not be read, until it is read
  /// again; the transcript shows the failure with a Retry instead of nothing.
  final _historyFailed = <String>{};

  /// Chats whose Retry for the earlier messages is reading right now, while
  /// the newest ones are on screen.
  final _historyRetrying = <String>{};

  /// How many first-page reads of a chat were started: a read that finds a
  /// newer one has been replaced.
  final _pageReadToken = <String, int>{};

  /// Never reused, so a token that was pruned cannot match a later read.
  var _pageReadSeq = 0;

  /// [id]'s first page was put on screen (by a read, a refresh or a handoff):
  /// no failure or retry stands for it any more, and a read that was still
  /// out for it is replaced, so its late end changes nothing.
  void _firstPageLanded(String id) {
    _historyFailed.remove(id);
    _historyRetrying.remove(id);
    _pageReadToken[id] = ++_pageReadSeq;
  }

  /// Threads with older rows on the server, by how many rows were read so far.
  final _olderRows = <String, int>{};

  /// Threads the dashboard knows by their [ChatThread.id]; a thread created
  /// here is not one until the transport reports its id.
  final _bound = <ChatThread>{};
  var _sentMessages = 0;
  final _replies = <StreamSubscription<ChatEvent>>{};

  /// Ends each send of a thread that is still streaming, as if its stream had
  /// failed with the error given: the send is cancelled and its own end runs.
  /// A settle the controller decides on itself (a stop that found the turn gone)
  /// uses it, so no send is left attached to a reply that is over.
  final _sendEnds = <ChatThread, List<void Function(Object)>>{};

  /// The follow-up stream of each thread by id, to cancel one at a settle.
  final _followByThread = <String, StreamSubscription<ChatEvent>>{};

  /// The listeners for turns Hermes chains after a reply, which outlive it.
  final _following = <StreamSubscription<ChatEvent>>{};

  /// The prompts sent while a thread was replying, oldest first.
  final _queueTurnReady = <ChatThread>{};
  final _queueSettled = <ChatThread>{};
  final _queues = <ChatThread, List<QueuedPrompt>>{};
  final _suspendedQueues = <ChatThread>{};

  /// The threads whose queue waits for the session to settle, each with the
  /// fallback timer that sends it when no settle report comes.
  final _settleTimers = <ChatThread, Timer>{};

  /// The next try at picking up a reply that lost its connection, by thread.
  final _reconnectTimers = <ChatThread, Timer>{};
  final _reconnectTries = <ChatThread, int>{};

  /// The threads that changed on the server in a way the stream cannot carry,
  /// to read again once their reply is over.
  final _refetch = <ChatThread>{};
  String? _selectedId;
  String? get selectedId => _selectedId;
  final _emptyController = InMemoryChatController();
  final _chatControllers = <String, InMemoryChatController>{};
  NotificationTarget? _pendingTap;

  /// Whether the held tap came from another destination, which may fetch a
  /// session the loaded threads do not hold, unlike a notification tap.
  bool _pendingFetch = false;

  /// The text a link brought with the held tap, for its composer once the
  /// chat is open.
  String? _pendingTapPrompt;
  InterruptedChatOpening? _requestedOpening;
  InterruptedChatOpening? _interruptedOpening;

  /// Takes the interrupted intent once activity is verified again. The owner
  /// must arbitrate newer intents and dismissal before opening it or its draft.
  InterruptedChatOpening? takeInterruptedOpening() {
    if (!active) return null;
    final opening = _interruptedOpening;
    _interruptedOpening = null;
    return opening;
  }

  void _finishOpening(InterruptedChatOpening? opening) {
    if (identical(opening, _requestedOpening)) _requestedOpening = null;
  }

  ChatThread? get selectedThread {
    for (final thread in _threads) {
      if (thread.id == _selectedId) return thread;
    }
    return null;
  }

  /// Whether [id] has older messages on the server than those loaded.
  bool hasOlder(String id) => _olderRows.containsKey(id);

  int get threadListGeneration => _loadGeneration;
  bool get threadListInvalidationBlocked =>
      _loadingThreads || (housekeeping?.hasPendingChanges ?? false);
  bool threadListAvailable(ChatThread thread) =>
      !_queueUnavailable.contains(thread);

  /// Applies list availability without dispatching or deleting queued work.
  void setThreadListAvailability(ChatThread thread, {required bool available}) {
    if (available) {
      _queueUnavailable.remove(thread);
      if (_queueErrors[thread] == _queueMissingTarget) {
        _queueErrors.remove(thread);
      }
    } else {
      _queueUnavailable.add(thread);
      if (queueStore != null && queueBusy(thread)) _restoredQueues.add(thread);
      if (_queues[thread]?.isNotEmpty ?? false) {
        _queueErrors.putIfAbsent(thread, () => _queueMissingTarget);
        if (_queues[thread]!.any((prompt) => prompt.durable != null)) {
          _restoredQueues.add(thread);
        }
      }
    }
  }

  void threadListInvalidationFailed({
    required String profile,
    required int generation,
  }) {
    if (!active || _profile != profile || _loadGeneration != generation) return;
    _threadsFailed = true;
    notifyListeners();
  }

  /// Reads the first page of [profile]'s chats, at least as many as the list
  /// holds, so that a change merges into everything the user can see.
  Future<ThreadPage> readThreadListPage(String profile) {
    final count = _threads.where((thread) => thread.remote).length;
    return repository!.loadThreadPage(
      limit: count > 50 ? count : 50,
      profile: profile,
    );
  }

  /// Whether a [refreshThreadList] was asked for while the list could not
  /// take it, and waits for the list to settle.
  bool _listRefreshPending = false;

  /// Reads the shown profile's chats again, for a chat that appeared on the
  /// server, and merges them in without touching the open chat or any reply
  /// in flight. While the list is loading or has pending changes it waits
  /// and reads when they are done; a failed read leaves the list as it is.
  Future<void> refreshThreadList() async {
    final profile = _profile;
    if (!active || repository == null || profile == null) return;
    if (threadListInvalidationBlocked) {
      _listRefreshPending = true;
      return;
    }
    final generation = _loadGeneration;
    try {
      final page = await readThreadListPage(profile);
      final applied = applyInvalidatedThreads(
        page,
        profile: profile,
        generation: generation,
      );
      if (applied && _listRefreshFailed) {
        _listRefreshFailed = false;
        notifyListeners();
      }
      // A change that started during the read: wait for it and read again.
      if (!applied &&
          active &&
          _profile == profile &&
          generation == _loadGeneration &&
          threadListInvalidationBlocked) {
        _listRefreshPending = true;
      }
    } on Object catch (e, stack) {
      reportBug(e, stack, 'the chat list refresh');
      // The next find, or opening the screen again, reads the list.
    }
  }

  /// How long a pull to refresh waits for the list to settle and be read
  /// before it ends as a failure.
  Duration threadListRefreshTimeout = const Duration(seconds: 30);

  bool _listRefreshFailed = false;

  /// Whether the last pull to refresh of the list failed; the list shows its
  /// notice until the next read of the list succeeds.
  bool get threadListRefreshFailed => _listRefreshFailed;

  /// A pull to refresh of the chat list: reads its first page again and
  /// merges it in. While the list cannot take it (it is loading, or has
  /// pending changes) it waits for the list to settle, then reads; it never
  /// throws and ends in [ThreadListRefreshResult.failed] when the wait or the
  /// read fails or takes longer than [threadListRefreshTimeout].
  Future<ThreadListRefreshResult> pullRefreshThreadList() =>
      _ChatControllerHistory(this)._pullRefreshThreadList();

  @override
  void notifyListeners() {
    if (!disposed) _ChatControllerWorking(this)._refreshImpl();
    super.notifyListeners();
    if (_listRefreshPending && !threadListInvalidationBlocked) {
      _listRefreshPending = false;
      unawaited(refreshThreadList());
    }
  }

  bool applyInvalidatedThreads(
    ThreadPage page, {
    required String profile,
    required int generation,
  }) {
    if (!active ||
        _profile != profile ||
        generation != _loadGeneration ||
        threadListInvalidationBlocked) {
      return false;
    }
    final known = {for (final thread in _threads) thread.id: thread};
    final present = <String>{};
    final next = <ChatThread>[];
    for (final fresh in page.threads) {
      if (!present.add(fresh.id)) continue;
      final thread = known[fresh.id] ?? fresh;
      if (!identical(thread, fresh) && thread.remote) {
        thread
          ..title = fresh.title
          ..named = fresh.named
          ..pinned = fresh.pinned
          ..updatedAt = fresh.updatedAt
          ..runtimeRevision = newerRuntimeRevision(
            thread.runtimeRevision,
            fresh.runtimeRevision,
          )
          ..runtimeGeneration =
              fresh.runtimeGeneration ?? thread.runtimeGeneration;
        // The open chat was marked read when it opened; the list may be older.
        if (thread.id != _selectedId) thread.unread = fresh.unread;
      }
      if (thread.remote) {
        _bound.add(thread);
        if (!known.containsKey(thread.id)) _unloaded.add(thread.id);
        setThreadListAvailability(thread, available: true);
      }
      next.add(thread);
    }
    for (final thread in _threads) {
      if (present.contains(thread.id)) continue;
      final retained =
          !thread.remote ||
          page.hasMore ||
          thread.id == _selectedId ||
          thread.isReplying ||
          (_queues[thread]?.isNotEmpty ?? false) ||
          queueBusy(thread) ||
          _followingIds.contains(thread.id);
      if (!retained) continue;
      next.add(thread);
      if (thread.remote && !page.hasMore) {
        setThreadListAvailability(thread, available: false);
      }
    }
    _threads =
        housekeeping?.begin(
          ThreadPage(
            threads: next,
            nextOffset: page.nextOffset,
            hasMore: page.hasMore,
          ),
        ) ??
        next;
    _threadsFailed = false;
    notifyListeners();
    return true;
  }

  String? _failedListProfile;

  /// Lists [profile], retrying the failed owner when omitted after a failure.
  /// Initial loading discovers the server default without changing it.
  Future<void> loadThreads([String? profile]) =>
      _loadThreads(profile ?? (_threadsFailed ? _failedListProfile : null));

  /// The first page of a thread's messages that is being read, by thread id.
  final _loadingMessages = <String, Future<void>>{};

  Future<void> loadOlder(String id) =>
      _ChatControllerHistory(this)._loadOlderImpl(id);

  /// Reads [id] again from the dashboard after it changed elsewhere (another
  /// window): its title and pin, and its messages once they were loaded. A
  /// chat that is gone leaves the list. Nothing is read while a reply streams
  /// into it, which would replace the reply in progress.
  Future<void> refreshThread(String id) =>
      _ChatControllerHistory(this)._refreshThreadImpl(id);

  /// Whether [target] names a chat on [profile]. A thread id is only unique
  /// within a profile, so one posted under another profile is not ours. A
  /// notification from an earlier build carries no profile; it still matches
  /// on its thread id alone.
  static bool _isOnProfile(NotificationTarget? target, String? profile) =>
      target != null && (target.profile == null || target.profile == profile);

  /// Opens the chat [target] names. With [fetchMissing] one the loaded
  /// threads do not hold is fetched, on its own profile. A [prompt] goes to
  /// the composer once the chat is open, and is dropped when it cannot be.
  /// A [branchParent] is the parent of a chat that was just branched; it
  /// stands until the next list read, which brings the server's own marker,
  /// and a row that names one wins over it. A chat opened while the list is
  /// loading takes the list's marker instead.
  void open(
    NotificationTarget target, {
    required bool fetchMissing,
    String? prompt,
    String? branchParent,
  }) {
    if (!active) return;
    final epoch = _activityEpoch;
    final requested = _requestedOpening = InterruptedChatOpening(
      target: target,
      fetchMissing: fetchMissing,
      prompt: prompt,
    );
    _interruptedOpening = null;
    final generation = ++_openGeneration;
    breadcrumbs('chat.open.requested', {'fetch_missing': fetchMissing});
    onShowChat?.call();
    if (!_currentActivity(epoch)) return;
    if (_loadingThreads) {
      _pendingTap = target;
      _pendingFetch = fetchMissing;
      _pendingTapPrompt = prompt;
    } else if (_isOnProfile(target, _profile) &&
        _threads.any((t) => t.id == target.threadId)) {
      _threads.firstWhere((t) => t.id == target.threadId).branchParentId ??=
          branchParent;
      select(target.threadId);
      if (!_currentActivity(epoch)) return;
      onOpened?.call();
      if (!_currentActivity(epoch)) return;
      if (prompt != null) onDraft?.call(prompt);
      _finishOpening(requested);
    } else if (fetchMissing) {
      _opening = _openMissing(
        target,
        generation: generation,
        prompt: prompt,
        branchParent: branchParent,
      ).whenComplete(() => _finishOpening(requested));
    } else {
      _failOpen();
      _finishOpening(requested);
    }
  }

  /// Opens a chat the loaded threads do not hold: one on another profile, or
  /// older than the first page of sessions.
  Future<void> _openMissing(
    NotificationTarget target, {
    int? generation,
    String? prompt,
    String? branchParent,
  }) async {
    if (!active) return;
    final epoch = _activityEpoch;
    generation ??= _openGeneration;
    final repository = this.repository;
    final profile = target.profile ?? _profile;
    if (repository == null) return _failOpen();
    try {
      if (profile != _profile) await loadThreads(profile);
      if (!active || generation != _openGeneration) return;
      // A failed switch leaves the old profile's threads on screen.
      if (profile != _profile) return _failOpen();
      if (!_threads.any((t) => t.id == target.threadId)) {
        final thread = await repository.loadThread(
          target.threadId,
          profile: profile,
        );
        if (!active || generation != _openGeneration) return;
        // The user moved to another profile while this was read: the chat
        // belongs to the profile left, and nothing here failed.
        if (profile != _profile) return;
        if (thread == null) return _failOpen();
        thread.branchParentId ??= branchParent;
        _threads.insert(0, thread);
        _bound.add(thread);
        _unloaded.add(thread.id);
        notifyListeners();
      }
      if (!_currentActivity(epoch) || generation != _openGeneration) return;
      select(target.threadId);
      if (!_currentActivity(epoch)) return;
      onOpened?.call();
      if (!_currentActivity(epoch)) return;
      if (prompt != null) onDraft?.call(prompt);
    } on Object catch (error, stack) {
      reportChatBug(error, stack, 'opening a missing chat');
      if (active && generation == _openGeneration) _failOpen();
    }
  }

  /// [profile] if the server has it, else null (and a note), so a link never
  /// moves the chat to a profile that does not exist. The current profile and
  /// a chat with no profiles to ask are taken as they are; a profile list that
  /// cannot be read counts as not knowing the profile.
  Future<String?> knownProfile(String? profile) async {
    final epoch = _activityEpoch;
    if (!_currentActivity(epoch)) return null;
    final profiles = this.profiles;
    if (profile == null || profile == _profile || profiles == null) {
      return profile;
    }
    try {
      final known = await profiles.list();
      if (!_currentActivity(epoch)) return null;
      if (known.any((p) => p.name == profile)) return profile;
    } on Object catch (e, stack) {
      // Falls through: an unreadable list cannot vouch for the profile.
      reportBug(e, stack, 'the profile check of a link');
    }
    if (!_currentActivity(epoch)) return null;
    breadcrumbs('deeplink.ignored', {'reason': 'unknown_profile'});
    return null;
  }

  /// Opens the chat of the open request in another profile that the snapshot
  /// has had longest, for when the open profile has none of its own. The
  /// snapshot can be out of date, so each request, oldest first, is checked
  /// with the server before anything changes: the first whose session still
  /// waits is opened (switching to its profile), and when none does nothing
  /// moves and this is false, which leaves the chat list showing.
  Future<bool> openOldestStoredRequest() async {
    final epoch = _activityEpoch;
    if (!_currentActivity(epoch)) return false;
    final read = readSnapshot;
    final transport = this.transport;
    if (read == null) return false;
    final SurfaceSnapshot? snapshot;
    try {
      snapshot = await read();
    } on Object catch (e, stack) {
      reportBug(e, stack, 'the stored request read');
      return false;
    }
    if (!_currentActivity(epoch)) return false;
    final current = _profile ?? kDefaultProfile;
    final waiting = [
      for (final request in snapshot?.pending ?? const <PendingRequest>[])
        if (request.profile != current) request,
    ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    for (final request in waiting) {
      if (transport != null) {
        final Map<String, String> statuses;
        try {
          statuses = await transport.activeStatuses(profile: request.profile);
        } on Object {
          if (!_currentActivity(epoch)) return false;
          rethrow;
        }
        if (!_currentActivity(epoch)) return false;
        if (statuses[request.threadId] != 'waiting') continue;
      }
      final profile = await knownProfile(request.profile);
      if (!_currentActivity(epoch)) return true;
      if (profile == null) continue;
      open(
        NotificationTarget(threadId: request.threadId, profile: profile),
        fetchMissing: true,
      );
      return true;
    }
    return false;
  }

  /// Opens the chat whose open approval, question or input request was
  /// raised first, judged by when its reply began, among the loaded chats.
  /// False when no loaded chat holds one.
  bool openOldestRequest() {
    if (!active) return false;
    final epoch = _activityEpoch;
    ChatThread? oldest;
    DateTime? since;
    for (final thread in _threads) {
      for (final message in thread.messages) {
        if (!message.awaitingInput) continue;
        if (since == null || message.createdAt.isBefore(since)) {
          oldest = thread;
          since = message.createdAt;
        }
      }
    }
    if (oldest == null) return false;
    onShowChat?.call();
    if (!_currentActivity(epoch)) return false;
    select(oldest.id);
    if (!_currentActivity(epoch)) return false;
    onOpened?.call();
    return true;
  }

  Future<bool> restoreHandoff(
    NotificationTarget target,
    bool Function() valid,
  ) async {
    final repository = this.repository;
    final profile = target.profile;
    if (!active || repository == null || profile == null || !valid()) {
      return false;
    }
    final generation = ++_openGeneration;
    bool current() => active && generation == _openGeneration && valid();
    try {
      final runningThread = _profile == profile
          ? _threads.where((t) => t.id == target.threadId).firstOrNull
          : null;
      if (runningThread?.isReplying == true) {
        _selectedId = runningThread!.id;
        _markRead(runningThread);
        notifyListeners();
        _ChatControllerVoice(this)._stopHandBackSelected();
        if (!current()) return false;
        onOpened?.call();
        return true;
      }

      if (profiles != null &&
          !(await profiles!.list()).any((p) => p.name == profile)) {
        return false;
      }
      if (!current()) return false;
      final thread = await repository.loadThread(
        target.threadId,
        profile: profile,
      );
      if (thread == null || !current()) return false;
      final page = await repository.loadMessagePage(
        target.threadId,
        profile: profile,
      );
      if (!current()) return false;
      if (_profile != profile || _loadingThreads) {
        await _loadThreads(profile, valid: current);
      }
      if (current() && _threadsFailed) {
        throw StateError('Could not load the profile');
      }
      if (!current() || _profile != profile || _threadsFailed) return false;
      final existing = _threads
          .where((t) => t.id == target.threadId)
          .firstOrNull;
      final selected = existing ?? thread;
      if (existing == null) {
        _threads.insert(0, selected);
        _bound.add(selected);
      }
      selected.messages
        ..clear()
        ..addAll(page.messages);
      _unloaded.remove(selected.id);
      _firstPageLanded(selected.id);
      if (page.hasMore) _olderRows[selected.id] = page.rows;
      if (thread.unread) selected.unread = true;
      _selectedId = selected.id;
      _markRead(selected);
      await controllerFor(selected)
          .setMessages(_ChatControllerCheckpoints(this)._flyerOf(selected));
      if (!current()) return false;
      notifyListeners();
      _ChatControllerVoice(this)._stopHandBackSelected();
      if (!current()) return false;
      _pickUp(selected);
      if (!current()) return false;
      onOpened?.call();
      return true;
    } on Object {
      if (!current()) return false;
      rethrow;
    }
  }

  Future<void> openBot(BotChatContext context) async {
    if (!active) return;
    final generation = ++_openGeneration;
    onShowChat?.call();
    final repository = this.repository;
    if (repository == null) return _failOpen();
    final profile = context.bot.name;
    try {
      if (_loadingThreads || _profile != profile) await loadThreads(profile);
      if (!active || generation != _openGeneration) return;
      if (_profile != profile) return _failOpen();
      var thread = _threads.where((t) => t.id == context.storedId).firstOrNull;
      if (thread == null) {
        thread = await repository.loadThread(
          context.storedId,
          profile: profile,
        );
        if (!active || generation != _openGeneration) return;
        if (thread == null) return _failOpen();
        _threads.insert(0, thread);
        _bound.add(thread);
        _unloaded.add(thread.id);
      }
      thread.botContext = context;
      thread
        ..title = BotModeChatRepository.title
        ..named = true;
      select(thread.id);
      onOpened?.call();
    } on Object catch (error, stack) {
      reportChatBug(error, stack, 'opening a bot chat');
      if (active && generation == _openGeneration) _failOpen();
    }
  }

  /// The chats of every profile that match [query], newest first. Each
  /// profile is asked at once; one that fails is left out, and the search
  /// fails only when all of them do.
  Future<List<ThreadSearchHit>> _searchAllProfiles(String query) async {
    if (!active) return const [];
    final epoch = _activityEpoch;
    final repository = this.repository!;
    final known = await profiles!.list();
    if (!_currentActivity(epoch)) return const [];
    final answers = await Future.wait([
      for (final profile in known)
        repository
            .searchThreads(query, profile: profile.name)
            .then<List<ThreadSearchHit>?>(
              (h) => h,
              onError: (Object _) => null,
            ),
    ]);
    if (!_currentActivity(epoch)) return const [];
    if (answers.isNotEmpty && answers.every((a) => a == null)) {
      throw StateError('No profile could be searched');
    }
    return [for (final hits in answers) ...?hits]
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  /// Opens a chat the search found, on the profile it was found in.
  void openSearchHit(ThreadSearchHit hit, {bool remember = true}) {
    if (!active) return;
    if (remember && search != null) search!.remember(search!.query);
    open(
      NotificationTarget(threadId: hit.id, profile: hit.profile ?? _profile),
      fetchMissing: true,
    );
  }

  /// Moves on to the first remaining thread when the open one is archived or
  /// deleted.
  void _threadRemoved(ChatThread thread) {
    _removeMoa(thread);
    _undoing.remove(thread);
    _turnProblems.remove(thread);
    _sessionActionGenerations.remove(thread);
    _removeTodo((_profile, thread.id));
    _removeConnector((_profile, thread.id));
    _removeBilling((_profile, thread.id));
    _ownedBindings.remove(thread);
    _usage.remove(thread)?.dispose();
    _ChatControllerCheckpoints(this)._dropActions(thread);
    _ChatControllerSubagents(this)._dropSubagents(thread.id);
    _reactions.remove(thread)?.dispose();
    _sideResults.remove(thread)?.dispose();
    _processOutputs.remove(thread)?.clear();
    _memoryDecisions.remove(thread)?.dispose();
    _sessionStates.remove(thread);
    _reclaimedQueueReview.remove(thread);
    _warnings.remove(thread)?.clear();
    _warningGenerations.remove(thread);
    final abandoned = _queues[thread]?.length ?? 0;
    if (abandoned > 0) _diag.queue(thread, 'abandoned', abandoned);
    _diag.forget(thread);
    _queues.remove(thread);
    _loadedQueues.remove(thread);
    _restoredQueues.remove(thread);
    _hiddenQueueOrder.remove(thread);
    _queueUnavailable.remove(thread);
    _finishQueueBinding(thread, false);
    _suspendedQueues.remove(thread);
    _settleTimers.remove(thread)?.cancel();
    _reconnectTimers.remove(thread)?.cancel();
    _reconnectTries.remove(thread);
    _refetch.remove(thread);
    liveActivities?.endChat(thread.id, _profile);
    _watchSource?.drop(thread);
    _announcedTurns.remove(thread);
    _carried.remove((_profile, thread.id));
    _rememberedSince.remove((_profile, thread.id));
    _touched.remove(thread);
    _stopHandBacks.remove(_ChatControllerVoice(this)._stopKey(thread.id));
    _reportSurface(SurfaceTrigger.threads);
    if (_selectedId != thread.id) return;
    _selectedId = _threads.firstOrNull?.id;
    if (_selectedId != null) _loadMessages(_selectedId!);
    _ChatControllerVoice(this)._stopHandBackSelected();
  }

  /// Asks the transport to drop a connection the OS killed during sleep, and
  /// re-checks which sessions are mid-turn afterwards.
  void checkConnection() {
    if (!active) return;
    final epoch = _activityEpoch;
    transport?.checkConnection().then((_) {
      if (!_currentActivity(epoch)) return;
      // The app is back: a reply that lost its connection tries again now.
      for (final thread in [..._threads]) {
        if (_reconnectingReply(thread) != null) _pickUp(thread);
      }
      unawaited(refreshActive());
    }, onError: (Object _) {});
  }

  // Registered callbacks retain instance tear-off identity through disposal.
  void _queueIdentityChanged() =>
      _ChatControllerQueues(this)._queueIdentityChanged();
  void _billingLockChanged() =>
      _ChatControllerBilling(this)._billingLockChanged();
  void _actionsLockChanged() =>
      _ChatControllerCheckpoints(this)._actionsLockChanged();

  void _cancelOwnedSubscription() {
    unawaited(_ownedSubscription?.cancel());
    _ownedSubscription = null;
  }

  void _cancelConnectorActivitySubscription() {
    unawaited(_connectorActivitySubscription?.cancel());
    _connectorActivitySubscription = null;
  }

  @override
  void dispose() {
    queueChanges?.removeListener(_queueIdentityChanged);
    _cancelQueueBindings();
    activity?.removeListener(_activityChanged);
    appLock?.removeListener(_billingLockChanged);
    appLock?.removeListener(_workspaceLockChanged);
    appLock?.removeListener(_actionsLockChanged);
    _activityEpoch++;
    _ChatControllerSubagents(this)._clearSubagents();
    _subagentEnvironment?.dispose();
    housekeeping?.setActivity(false);
    _replayEnds?.cancel();
    _ChatControllerStreaming(this)._cancelReconnects();
    for (final reply in _replies) {
      reply.cancel();
    }
    for (final thread in _announcedTurns) {
      _abandon(thread);
    }
    _stopFollowing();
    _cancelSettleWaits();
    search?.dispose();
    paletteSearch?.dispose();
    _emptyController.dispose();
    for (final controller in _chatControllers.values) {
      controller.dispose();
    }
    _ChatControllerWorkspace(this)._clearWorkspaceStateImpl();
    toolProgress.dispose();
    super.dispose();
    // After dispose: a restore's hold ends without sending anything.
    _ChatControllerCheckpoints(this)._clearActions();
  }

  InMemoryChatController controllerFor(ChatThread? thread) {
    if (thread == null) return _emptyController;
    return _chatControllers.putIfAbsent(
      thread.id,
      () => InMemoryChatController(
        messages: _ChatControllerCheckpoints(this)._flyerOf(thread),
      ),
    );
  }

  /// Leaves no chat selected, as when the selected one moves to a window of
  /// its own.
  void clearSelection() {
    if (!active) return;
    if (_selectedId == null) return;
    breadcrumbs('chat.thread.closed');
    _openGeneration++;
    _selectedId = null;
    notifyListeners();
  }

  /// The last open of a chat that had to be fetched. It never throws.
  Future<void> _opening = Future<void>.value();

  /// Starts a new chat once a chat that was being opened has been opened, so
  /// the new one stays in front. A new chat nothing was written in is reused
  /// instead of adding a second empty one.
  Future<void> newThreadWhenOpened({bool Function()? valid}) async {
    final epoch = _activityEpoch;
    if (!_currentActivity(epoch)) return;
    await _opening.catchError((Object _) {});
    if (!_currentActivity(epoch) || valid?.call() == false) return;
    final selected = selectedThread;
    if (selected != null && !selected.remote && selected.messages.isEmpty) {
      unawaited(refreshModelOptionsQuietly());
      return;
    }
    newThread();
  }

  void newThread() {
    if (!active) return;
    breadcrumbs('chat.thread.new');
    _openGeneration++;
    final thread = ChatThread(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      title: _newChatTitle,
      updatedAt: DateTime.now(),
      modelChoice: _newChatModel,
    );
    _threads.insert(0, thread);
    _ChatControllerWorkspace(this)._carryPendingChoice(thread);
    _selectedId = thread.id;
    notifyListeners();
    unawaited(refreshModelOptionsQuietly());
  }

  /// What the transcript of [thread] stands in for while it has no messages:
  /// its stored first page is being read ([ChatHistoryStatus.loading]) or
  /// could not be read ([ChatHistoryStatus.failed]). Null for a new chat, a
  /// chat that shows messages, and a stored chat whose page came back empty.
  ChatHistoryStatus? historyStatusOf(ChatThread thread) {
    if (!thread.remote || thread.messages.isNotEmpty) return null;
    final id = thread.id;
    if (_loadingMessages.containsKey(id)) return ChatHistoryStatus.loading;
    if (_historyFailed.contains(id)) return ChatHistoryStatus.failed;
    return _selectedId == id && _unloaded.contains(id)
        ? ChatHistoryStatus.loading
        : null;
  }

  /// What the first item of [thread]'s transcript says when its newest
  /// messages are on screen but its first stored page could not be read (a
  /// message was sent after the failure): [ChatEarlierMessagesStatus.failed],
  /// or [ChatEarlierMessagesStatus.retrying] while Retry reads again. Null
  /// otherwise; a chat with no messages shows [historyStatusOf] instead.
  ChatEarlierMessagesStatus? earlierMessagesStatusOf(ChatThread thread) {
    if (!thread.remote || thread.messages.isEmpty) return null;
    final id = thread.id;
    if (_historyFailed.contains(id)) return ChatEarlierMessagesStatus.failed;
    if (_historyRetrying.contains(id) && _loadingMessages.containsKey(id)) {
      return ChatEarlierMessagesStatus.retrying;
    }
    return null;
  }

  /// Reads [thread]'s first page again after it failed. Only a call to this
  /// reads again; nothing retries on its own.
  void retryHistory(ChatThread thread) {
    if (!active || _selectedId != thread.id) return;
    if (!_historyFailed.contains(thread.id)) return;
    breadcrumbs('chat.history.retry', {
      'withMessages': thread.messages.isNotEmpty,
    });
    final epoch = _activityEpoch;
    final profile = _profile;
    final id = thread.id;
    final load = _loadMessages(id);
    notifyListeners();
    unawaited(
      load.then((_) {
        if (_currentActivity(epoch) &&
            _profile == profile &&
            _selectedId == id &&
            _threads.contains(thread)) {
          _pickUp(thread);
        }
      }),
    );
  }

  void select(String id) {
    if (!active) return;
    final epoch = _activityEpoch;
    breadcrumbs('chat.thread.selected', {
      'remote': _threads.any((t) => t.id == id && t.remote),
    });
    _openGeneration++;
    _openFailed = false;
    _selectedId = id;
    notifyListeners();
    if (!_currentActivity(epoch)) return;
    final load = repository != null ? _loadMessages(id) : Future<void>.value();
    final thread = _threads.where((t) => t.id == id).firstOrNull;
    if (thread != null) {
      _markRead(thread);
      unawaited(_restoreQueue(thread));
      final profile = _profile;
      unawaited(
        load.then((_) {
          if (_currentActivity(epoch) &&
              _profile == profile &&
              _selectedId == id &&
              _threads.contains(thread)) {
            _pickUp(thread);
          }
        }),
      );
    }
    _ChatControllerCheckpoints(this)._actionsSelected(id);
    _ChatControllerVoice(this)._stopHandBackSelected();
    unawaited(refreshActive());
  }

  /// Tells the dashboard [thread] was read, once per opening. A failure is
  /// only logged and the chat counts as unread again, so the next opening
  /// retries.
  void _markRead(ChatThread thread) {
    final repository = this.repository;
    if (repository == null || !thread.remote || !thread.unread) return;
    thread.unread = false;
    unawaited(
      repository
          .markRead(
            thread.id,
            profile: _profile,
            revision: thread.runtimeRevision,
            generation: thread.runtimeGeneration,
          )
          .then<void>(
            (written) {
              thread
                ..runtimeRevision = written.revision ?? thread.runtimeRevision
                ..runtimeGeneration =
                    written.generation ?? thread.runtimeGeneration;
            },
            onError: (Object e) {
              thread.unread = true;
              events('chat.mark_read_failed', {
                'error_type': '${e.runtimeType}',
              });
            },
          ),
    );
  }

  /// Starts following [thread] once, so a turn running there that this client
  /// never streamed (started on the TUI or another device) streams into it
  /// and shows its replying indicator. An idle thread closes the stream
  /// without events.
  void _pickUp(ChatThread thread, {bool retry = false}) {
    if (_reconnectingReply(thread) != null) _diag.pickedUp(thread);
    if (queueStore != null) unawaited(_restoreQueue(thread));
    if (!retry) _ChatControllerStreaming(this)._restartReconnect(thread);
    final transport = this.transport;
    if (!active || transport == null || !thread.remote) return;
    // A reply that lost its connection is the one to pick up: it counts as
    // replying, and what the server still runs goes into it.
    if (thread.isReplying && _reconnectingReply(thread) == null) return;
    _followUps(transport, thread, _profile);
  }

  final _followingIds = <String>{};

  /// How many sends of a thread are streaming. A thread that is followed while
  /// its own send runs is not abandoned: the send goes on feeding it.
  final _sending = <ChatThread, int>{};

  /// The remote threads a turn is running in right now, by id — including
  /// turns started outside this client. Drives the sidebar's working
  /// indicator; a thread this client is streaming into already counts
  /// through its pending reply.
  final _active = <String>{};
  var _activeRefresh = 0;

  /// Whether [_active] was read since the thread list was last read; a list
  /// read empties it until the next answer, and a restore or compress does
  /// not go ahead on an empty guess about other clients' turns.
  var _activeKnown = true;
  Set<String> get activeThreads => Set.unmodifiable(_active);

  /// Asks the transport which sessions are mid-turn and marks their threads,
  /// dropping ones whose turn ended. False when the transport could not
  /// say, so a poll can back off.
  Future<bool> refreshActive() async {
    final transport = this.transport;
    if (transport == null || !active) return true;
    final generation = _loadGeneration;
    final refresh = ++_activeRefresh;
    try {
      final answered = await _applyActive(transport, generation, refresh);
      await _releaseHolds(transport, generation);
      return answered;
    } finally {
      // The newest read's answer, or its failure (the poll goes on), ends
      // not knowing.
      if (refresh == _activeRefresh) _activeKnown = true;
    }
  }

  /// Gives Retry and Edit back to the replies whose turn the server may still
  /// run, when the server really answers that it does not run them. An
  /// unreachable server, an error answer and an unreadable one release
  /// nothing ([ChatTransport.activeStatusesAnswered] is null then), and every
  /// status that counts as running ([_runningStatuses]: starting, streaming,
  /// resuming as well as working and waiting) keeps the hold.
  Future<void> _releaseHolds(ChatTransport transport, int generation) async {
    // What each hold stood for when the ask went out: a turn sent after that
    // is a different one, and an answer that predates it says nothing of it.
    final asked = <ChatThread, (ChatMessage, int?)>{
      for (final thread in _threads)
        if (_ChatControllerCommands(this)._lastReplyHeld(thread)
            case final held?)
          thread: (held, _generations[thread]),
    };
    if (asked.isEmpty) return;
    bool same(ChatThread thread, ChatMessage held) =>
        asked[thread]!.$1 == held && asked[thread]!.$2 == _generations[thread];
    final Map<String, String>? answered;
    try {
      answered = await transport.activeStatusesAnswered(profile: _profile);
    } on Object catch (e, stack) {
      // A poll never throws: nothing is released. An answer that failed is
      // expected; anything else is a bug.
      if (e is! Exception) reportBug(e, stack, 'the held release ask');
      return;
    }
    if (answered == null || !active || generation != _loadGeneration) return;
    for (final thread in [...asked.keys]) {
      final held = _ChatControllerCommands(this)._lastReplyHeld(thread);
      if (held == null ||
          !same(thread, held) ||
          _runningStatuses.contains(answered[thread.id])) {
        continue;
      }
      // The turn is over. What it stored is read again (read-only, nothing is
      // sent) BEFORE the hold goes, so a stored answer replaces the failed
      // bubble instead of standing beside it with Retry on; the hold stays
      // until that read has landed, and a read that fails leaves it for the
      // next poll to try again. A chat with nothing to read back (not stored
      // on the server, or its messages never loaded) has no stale bubble.
      if (repository != null &&
          thread.remote &&
          !_unloaded.contains(thread.id)) {
        // Another poll is already releasing this thread: it decides.
        if (!_releasing.add(thread)) continue;
        try {
          // Strict: the server's last change may be the one a read during the
          // hold already saw, and only the hold changed since.
          await _ChatControllerHistory(this)._refreshThreadImpl(
            thread.id,
            strict: true,
            releasing: true,
            sendGeneration: asked[thread]!.$2 ?? 0,
          );
        } on Object catch (e, stack) {
          if (e is! StateError) reportBug(e, stack, 'the held release re-read');
          continue;
        } finally {
          _releasing.remove(thread);
        }
        if (!active || generation != _loadGeneration) return;
      }
      // The re-read may have dropped the bubble; then nothing is held. A
      // send that came meanwhile keeps its own hold.
      if (_ChatControllerCommands(this)._lastReplyHeld(thread) case final h?
          when same(thread, h)) {
        _ChatControllerStreaming(this)
            ._updateReply(thread, h, () => h.serverMayRun = false);
      }
    }
  }

  /// The threads whose held reply a poll is releasing right now, so only one
  /// poll does.
  final _releasing = <ChatThread>{};

  Future<bool> _applyActive(
    ChatTransport transport,
    int generation,
    int refresh,
  ) async {
    final Map<String, String> statuses;
    try {
      statuses = await transport.activeStatuses();
    } on Object catch (error, stack) {
      reportChatBug(error, stack, 'the active statuses');
      return false;
    }
    if (!active || generation != _loadGeneration || refresh != _activeRefresh) {
      return true;
    }
    final working = <String>{
      for (final thread in _threads)
        if (statuses[thread.id] == 'working' ||
            statuses[thread.id] == 'waiting')
          thread.id,
    };
    var changed = working.length != _active.length;
    if (!changed) {
      for (final id in working) {
        if (!_active.contains(id)) {
          changed = true;
          break;
        }
      }
    }
    if (!changed) return true;
    _active
      ..clear()
      ..addAll(working);
    notifyListeners();
    return true;
  }

  /// The prompt the last send into [thread] added, wherever history read
  /// meanwhile has put it.
  ChatMessage? lastSentPrompt(ChatThread thread) => _sentPrompts[thread];
  final _sentPrompts = Expando<ChatMessage>();

  /// Loaded messages are keyed `<session>-<row id>`, so a count of the
  /// thread's messages would collide with them.
  String _newMessageId(ChatThread thread) =>
      '${thread.id}-local-${_sentMessages++}';

  Future<List<SlashCommand>> slashCommands() =>
      _ChatControllerCommands(this)._slashCommandsImpl();

  /// Runs a gateway command without putting it through prompt.submit or the
  /// reply queue. Display-only command output stays in this visit's chat.
  Future<bool> runSlashCommand(String command) async {
    final selected = selectedThread;
    // Hermes lets a live agent follow a folder move: no command (a /compress
    // rewrites the chat) goes to a chat while its move is being settled.
    if (_ChatControllerWorkspace(this)._moveHolds(selected)) return false;
    // A command that runs makes a move wait, as a reply does.
    final key = selected != null && selected.remote
        ? _ChatControllerWorkspace(this)._moveKey(selected)
        : null;
    if (key != null) {
      _workspace.slashRunning.update(key, (n) => n + 1, ifAbsent: () => 1);
      // An open details sheet or menu command shows the wait at once.
      notifyListeners();
    }
    try {
      return await _ChatControllerCommands(this)._runSlashCommandImpl(command);
    } finally {
      if (key != null) {
        final left = (_workspace.slashRunning[key] ?? 1) - 1;
        if (left <= 0) {
          _workspace.slashRunning.remove(key);
        } else {
          _workspace.slashRunning[key] = left;
        }
        if (!disposed) notifyListeners();
      }
    }
  }

  /// The text of the last prompt of [thread], or null when it had none (it
  /// was only files) or there is no prompt.
  String? lastPromptText(ChatThread thread) =>
      _ChatControllerCommands(this)._lastPromptTextImpl(thread);

  /// Whether the last prompt of [thread] can be taken back on the server:
  /// edited, or sent again in place of its turn.
  ///
  /// False while the server may still run the turn of the last reply
  /// ([turnActionsHeld]); [ignoringHold] asks whether it would otherwise be
  /// offered, so the action can be shown dimmed with the reason.
  bool canEditLastPrompt(ChatThread thread, {bool ignoringHold = false}) =>
      _ChatControllerCommands(this)
          ._canEditLastPromptImpl(thread, ignoringHold: ignoringHold);

  /// Whether the server may still be running the turn of the last reply of
  /// [thread], because it ended on a lost connection or on a server that could
  /// not say (`ChatMessage.serverMayRun`). Retry, Edit and Branch wait until
  /// the server lists the session as not running; nothing is sent meanwhile.
  bool turnActionsHeld(ChatThread thread) =>
      _ChatControllerCommands(this)._turnHeldImpl(thread);

  /// Sends the text of the last prompt again. The server drops the turn it
  /// replaces first, so the model does not see that reply again. A command, a
  /// prompt that had files (they are not sent again) and a server that cannot
  /// undo get a new turn instead.
  Future<void> retry(ChatThread thread) =>
      _ChatControllerCommands(this)._retryImpl(thread);

  /// Takes the last prompt of [thread] back on the server and puts its text
  /// in the composer. Its files are not put back.
  Future<void> editLastPrompt(ChatThread thread) =>
      _ChatControllerCommands(this)._editLastPromptImpl(thread);

  /// What editing the prompt with the flyer id [messageId] would do, or null
  /// when it cannot be done now (see [editPrompt]).
  PromptEditPlan? promptEditPlan(ChatThread thread, String messageId) =>
      _ChatControllerCommands(this)._promptEditPlanImpl(thread, messageId);

  /// Takes back every turn after the prompt with the flyer id [messageId],
  /// one `session.undo` at a time, then that prompt's own turn, and puts its
  /// text in the composer (or keeps it for that chat). Nothing is sent and its
  /// files are not put back. [confirmed] is the plan the user agreed to; when
  /// the chat changed since, nothing is undone. A refusal at any step stops
  /// there and is reported as the turn problem it is.
  Future<void> editPrompt(
    ChatThread thread,
    String messageId, {
    PromptEditPlan? confirmed,
  }) =>
      _ChatControllerCommands(this)
          ._editPromptImpl(thread, messageId, confirmed: confirmed);

  /// The branch family the loaded session rows prove for [thread], or null
  /// when neither its parent nor a loaded child is known.
  BranchFamily? branchFamilyOf(ChatThread thread) =>
      _ChatControllerCommands(this)._branchFamilyOfImpl(thread);

  /// Every loaded chat's branch family, built once from the loaded list so a
  /// sidebar or menu pass does not scan the whole list per row.
  Map<String, BranchFamily> branchFamilies() =>
      _ChatControllerCommands(this)._branchFamiliesImpl();

  /// Whether [thread] can be copied into a new chat now.
  bool canBranch(ChatThread thread) =>
      _ChatControllerCommands(this)._canBranchImpl(thread);

  /// Copies [thread] into a new chat of its profile and opens it. With
  /// [fromMessageId] (a flyer message id) the copy ends with that message's
  /// turn; without, it holds the whole chat. Hermes copies the prompts and
  /// replies, not the tool calls in between.
  Future<void> branch(ChatThread thread, {String? fromMessageId}) =>
      _ChatControllerCommands(this)
          ._branchImpl(thread, fromMessageId: fromMessageId);

  /// The retry or edit running on the last turn of [thread], or why the last
  /// one failed.
  TurnActionStatus turnActionStatus(ChatThread thread) =>
      _ChatControllerCommands(this)._turnActionStatusImpl(thread);

  /// The threads whose last turn is being dropped, and for what, so a second
  /// tap does not drop the turn before it too.
  final _undoing = <ChatThread, TurnAction>{};

  /// The branches whose answer was lost, by profile and chat, so that asking
  /// for the same branch again names it to the server with the same key. One
  /// per chat: it goes with the next request for that chat, whatever it
  /// answers, and with a change of session.
  final _unconfirmedBranches = <(String?, String), _BranchAttempt>{};

  /// Threads where a Retry runs from taking the turn back to sending the
  /// prompt again. A full restore waits for it: between the two the chat is
  /// neither undoing nor replying.
  final _retrying = <ChatThread>{};

  /// Threads whose last turn a Retry or an Edit took back, so the next reply
  /// there replaces the dropped one and is marked ([ChatMessage.regenerated]).
  final _regenerating = <ChatThread>{};

  /// Why the last retry or edit of a thread failed, until the next one or the
  /// next prompt.
  final _turnProblems = <ChatThread, TurnActionProblem>{};

  /// The prompts waiting in [thread] for its reply to end.
  List<QueuedPrompt> queuedIn(ChatThread thread) =>
      _ChatControllerQueues(this)._queuedInImpl(thread);

  /// Whether [thread] holds queued prompts that no reply will send, because
  /// the last one was stopped or failed.
  bool queuePaused(ChatThread thread) =>
      _ChatControllerQueues(this)._queuePausedImpl(thread);

  FutureOr<void> removeQueued(ChatThread thread, QueuedPrompt prompt) =>
      _ChatControllerQueues(this)._removeQueuedImpl(thread, prompt);

  /// Explicitly resumes queued work after review; unsent prompts stay queued.
  void sendQueued(ChatThread thread) =>
      _ChatControllerQueues(this)._sendQueuedImpl(thread);

  /// Sends [typed] and [files] in the selected thread, or in a new one, and
  /// streams the reply into it. While the thread replies, or holds a paused
  /// queue, the prompt joins its queue instead. Returns false when it was
  /// neither sent nor queued, after telling the user why.
  FutureOr<bool> submit(String typed, List<SharedFile> files) {
    if (!active) return false;
    if (!modelSendAllowed) {
      report('Choose a usable model before sending. Your draft was kept.');
      return false;
    }
    return _submitTo(selectedThread, typed, files);
  }

  /// Sends [text] as a turn spoken in a call, in the selected thread, or says
  /// why not (a [VoiceTurnRefusal]) after sending and queueing nothing. It
  /// never joins a queue, paused or not, and never triggers a queued send.
  /// Waits for the persisted queue to be read first.
  ///
  /// [wanted] is the call's still-wanted check (not ended, not muted, no
  /// approval waiting, consent kept). It is asked again after the restore, right
  /// before the send, and by the transport right before `prompt.submit` is
  /// written: a no there sends nothing and reports [VoiceTurnAnswer.withdrawn].
  ///
  /// [interrupted] says the user cut off the previous spoken reply. It goes
  /// out only when the thread is settled. [onSubmitting] runs once, just
  /// before `prompt.submit` is written. [onAnswer] reports what Hermes
  /// answered. Null is returned once the turn was handed to the transport.
  Future<VoiceTurnRefusal?> submitVoiceTurn(
    String text, {
    required bool Function() wanted,
    bool interrupted = false,
    void Function()? onSubmitting,
    void Function(VoiceTurnAnswer answer)? onAnswer,
  }) => _submitVoiceTurnImpl(
    text,
    wanted: wanted,
    interrupted: interrupted,
    onSubmitting: onSubmitting,
    onAnswer: onAnswer,
  );

  final _voiceStoppedListeners = <void Function(ChatThread)>[];

  /// Calls [listener] with the thread when Hermes takes a typed prompt there
  /// as the stop phrase of its voice mode, which ends a call on that thread.
  void addVoiceStoppedListener(void Function(ChatThread thread) listener) =>
      _voiceStoppedListeners.add(listener);

  void removeVoiceStoppedListener(void Function(ChatThread thread) listener) =>
      _voiceStoppedListeners.remove(listener);

  FutureOr<bool> _submitTo(
    ChatThread? selected,
    String typed,
    List<SharedFile> files, {
    String? displayText,
  }) {
    if (!active) return false;
    // A prompt sent now could land in the copy after its turns were counted.
    if (selected != null && _undoing[selected] == TurnAction.branch) {
      report('Wait for the branch to finish. Your draft was kept.');
      return false;
    }
    // Hermes lets a live agent follow a move, even mid-turn: nothing goes to
    // a chat while its move is being settled.
    if (_ChatControllerWorkspace(this)._moveHolds(selected)) return false;
    if (_queueUnavailable.contains(selected)) {
      report(_queueMissingTarget);
      return false;
    }
    final scopedProfile = _profile != null && _profile!.trim().isNotEmpty;
    if (selected != null &&
        queueStore != null &&
        !scopedProfile &&
        (selected.isReplying || _queues.containsKey(selected))) {
      report(
        "This chat's profile could not be confirmed. Your draft was kept.",
      );
      return false;
    }
    if (selected != null &&
        (_enqueueing.contains(selected) ||
            _queuePreparing.contains(selected) ||
            _queueRemoving.contains(selected))) {
      return false;
    }
    if (selected != null &&
        queueStore != null &&
        scopedProfile &&
        _bound.contains(selected) &&
        !_loadedQueues.contains(selected)) {
      return _submitAfterQueueRestore(selected, typed, files, displayText);
    }
    if (_sessionStates[selected]?.reclaimedReason != null) {
      report('Reopen this session before sending another prompt.');
      return false;
    }
    _turnProblems.remove(selected);
    // A full restore is settling: the prompt waits in the queue for it.
    final held = _ChatControllerCheckpoints(this)._actionHolds(selected);
    if (selected == null ||
        !held && !selected.isReplying && !_queues.containsKey(selected)) {
      return _send(selected, typed, files, displayText: displayText);
    }
    if (_sizesOrExplain(files) == null) return false;
    _ChatControllerCheckpoints(this)._queuedDuringHold(selected);
    if (queueStore != null) {
      return _enqueueProtected(selected, typed, files, displayText);
    }
    (_queues[selected] ??= []).add(
      QueuedPrompt(typed, files, displayText: displayText),
    );
    (selected.isReplying || _settleTimers.containsKey(selected) || held)
        ? notifyListeners()
        : _drainQueue(selected);
    return true;
  }

  /// The app is leaving the front: remembers the chats whose reply still runs,
  /// in this profile and in the ones left since, which a background run
  /// announces once they finish. What an earlier run announced is forgotten:
  /// it described the last time the app was away.
  void rememberRunningReplies() =>
      _ChatControllerSurfaces(this)._rememberRunningRepliesImpl();

  /// The app is in front: the replies are shown here, so nothing is left for
  /// a background run to announce. A reply that a run finished or whose
  /// session no longer runs has ended, and is not carried on. What a run
  /// announced stays on record only for the replay of its ending, which
  /// [replayGrace] allows for.
  void forgetRunningReplies() =>
      _ChatControllerSurfaces(this)._forgetRunningRepliesImpl();

  /// The threads the Live Activities and the watch status were told about,
  /// whatever profile is in view: a reply goes on in a profile that went out of
  /// view, and closing the chat must end it on both too.
  final _announcedTurns = <ChatThread>{};

  void _titled(ChatThread thread, String title) {
    if (thread.isCanonicalBotChat) return;
    thread
      ..title = title
      ..named = true;
  }

  /// Gives a thread created here the id the dashboard stored it under, so it
  /// stays one row and later sends continue that session.
  void _bindThread(ChatThread thread, String id) {
    if (_bound.contains(thread)) return;
    if (thread.id != id || !thread.remote) {
      _invalidateSessionActions(thread);
    }
    final controller = _chatControllers.remove(thread.id);
    if (_selectedId == thread.id) _selectedId = id;
    _ChatControllerCheckpoints(this)._rekeyActions(thread.id, id);
    _ChatControllerVoice(this)._rekeyStopHandBack(thread.id, id);
    thread.id = id;
    thread.remote = true;
    _ChatControllerWorkspace(this)._workspaceCreated(thread);
    _bound.add(thread);
    _finishQueueBinding(thread, true);
    notifyListeners();
    if (controller != null) _chatControllers[id] = controller;
  }

  void _retargetBoundThread(ChatThread thread, String id) {
    if (thread.id == id) return;
    _invalidateSessionActions(thread);
    final previousId = thread.id;
    _removeTodo((_profile, previousId));
    _removeConnector((_profile, previousId));
    _removeBilling((_profile, previousId));
    _ChatControllerVoice(this)._rekeyStopHandBack(previousId, id);
    final controller = _chatControllers.remove(previousId);
    if (_selectedId == previousId) _selectedId = id;
    _unloaded.remove(previousId);
    _historyFailed.remove(previousId);
    _historyRetrying.remove(previousId);
    _pageReadToken.remove(previousId);
    _olderRows.remove(previousId);
    if (_followingIds.remove(previousId)) _followingIds.add(id);
    if (_active.remove(previousId)) _active.add(id);
    thread.id = id;
    _ChatControllerSubagents(this)._rekeySubagents(previousId, id);
    _ChatControllerCheckpoints(this)._rekeyActions(previousId, id);
    if (controller != null) _chatControllers[id] = controller;
    _syncTodo(thread, _profile);
    notifyListeners();
  }

  /// When a reply last ended or a request last changed in a chat, which the
  /// list the server gave us does not know yet.
  final _touched = <ChatThread, DateTime>{};

  /// When each open request was first seen; Hermes sends no creation time.
  final _requestSeen = <String, DateTime>{};

  Future<void> answerApproval(
    ChatThread thread,
    String requestId,
    String choice,
  ) =>
      _ChatControllerRequests(this)
          ._answerApprovalImpl(thread, requestId, choice);

  /// Why the queue of a thread is held while a stop is in flight. A queue is
  /// otherwise paused by nothing but its absent settle wait, so the record
  /// only matters until the interrupts asked for are answered.
  final _holds = <ChatThread, _Hold>{};

  /// The interrupts sent for the current reply of a thread that have not been
  /// answered. A send of its own forgets the ones before it.
  final _interrupts = <ChatThread, int>{};

  /// Bumped when the user sends in a thread. An interrupt's answer is about
  /// the generation it was sent in, and changes no hold of a later one.
  final _generations = <ChatThread, int>{};

  /// The last reply generation handed out. A number is never handed out
  /// twice, so an answer recorded under one cannot match a later turn's.
  int _generationSeq = 0;

  /// A prompt withdrawn from a chat that was not open: its words wait for the
  /// chat to be selected, then go to the composer.
  final _stopHandBacks = <(String, String), String>{};

  Future<void> stopReply(ChatThread thread) =>
      _ChatControllerRequests(this)._stopReplyImpl(thread);

  Future<void> skipUnsupported(
    ChatThread thread,
    String requestId,
    UnsupportedKind kind,
  ) =>
      _ChatControllerRequests(this)
          ._skipUnsupportedImpl(thread, requestId, kind);

  Future<void> answerVaultRequest(
    ChatThread thread,
    String requestId,
    VaultKind kind, {
    String identifier = '',
    String password = '',
    String code = '',
  }) => _ChatControllerRequests(this)._answerVaultRequestImpl(
    thread,
    requestId,
    kind,
    identifier: identifier,
    password: password,
    code: code,
  );

  Future<void> answerClarify(
    ChatThread thread,
    String requestId,
    Map<String, List<String>> answers,
  ) =>
      _ChatControllerRequests(this)
          ._answerClarifyImpl(thread, requestId, answers);
}
