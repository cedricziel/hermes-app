import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../chat/activity/bound_activity_line.dart';
import '../chat/activity/bound_activity_panel.dart';
import '../chat/subagents/activity_selection.dart';
import '../chat/activity/bound_needs_you_dock.dart';
import '../chat/activity/needs_you_queue.dart';
import '../chat/attachments/attachment_source.dart';
import '../chat/attachments/plugin_attachment_source.dart';
import '../chat/chat_controller.dart';
import '../chat/tool_image_loader.dart';
import '../workspaces/ui/bound_working_directory.dart';
import '../chat/queue_storage/queue_broker.dart';
import '../chat/queue_storage/queue_record.dart';
import '../chat/chat_models.dart';
import '../chat/parts/chat_part_receipts.dart';
import '../api/hermes_api_client.dart';
import '../chat/chat_thread_bindings.dart';
import '../chat/session_export_controller.dart';
import '../chat/session_export_flow.dart';
import '../chat/chat_transport.dart';
import '../chat/hermes_chat_repository.dart';
import '../chat/widgets/thread_actions_menu.dart';
import '../models/hermes_models_repository.dart';
import '../notifications/attention_notifier.dart';
import '../notifications/notification_service.dart';
import '../share/shared_item.dart';
import '../telemetry/breadcrumbs.dart';
import '../widgets/inspector_layout.dart';
import 'conversation_window_args.dart';
import '../chat/tool_value_budget.dart';
import '../chat/widgets/tool_call_expansion.dart';
import '../chat/widgets/transcript_jump.dart';
import '../chat/find/widgets/conversation_find_panel.dart';
import 'conversation_windows.dart'
    show kFindWindowCommand, kInspectorWindowCommand;
import 'desktop_conversation_windows.dart';
import 'widgets/conversation_window_toolbar.dart';

/// A conversation window's content on macOS: one chat, on the profile it was
/// opened from, with no sidebar.
class ConversationWindowScreen extends StatefulWidget {
  const ConversationWindowScreen({
    super.key,
    required this.args,
    this.draft,
    required this.link,
    required this.chat,
    this.models,
    this.transport,
    this.attachmentSource,
    this.api,
  });

  final ConversationWindowArgs args;

  /// What the main window's composer held for this chat when it handed the
  /// chat over.
  final ConversationDraft? draft;
  final ConversationWindowLink link;
  final HermesChatRepository chat;
  final HermesModelsRepository? models;
  final ChatTransport? transport;

  /// The platform's plugins unless a test supplies its own.
  final AttachmentSource? attachmentSource;

  /// The window's API client, for "Export chat as JSON"; without it the row
  /// is left out.
  final HermesApiClient? api;

  @override
  State<ConversationWindowScreen> createState() =>
      _ConversationWindowScreenState();
}

class _ConversationWindowScreenState extends State<ConversationWindowScreen> {
  late final AttentionNotifier _attention;
  late final ChatController _chat;
  late final NeedsYouQueue _needsYou;

  /// The tool calls the reader opened. A window holds one chat, so it is never
  /// cleared; it goes with the window.
  final _toolCallExpansion = ToolCallExpansionStore();
  final _toolValueBudget = ToolValueBudget();

  /// What the user chose from this window's structured results. Memory only.
  /// A window shows one chat for its whole life, so this outlives rebuilt rows
  /// and goes with the window; `follow` is called for symmetry with the other
  /// surfaces but cannot see another chat id here.
  final _partReceipts = ChatPartReceipts();
  BrokerQueueStore? _protectedQueue;
  late final AttachmentSource _attachmentSource;
  late final _composerController = TextEditingController(
    text: widget.draft?.text,
  );
  final _composerFocus = FocusNode();
  late final _attachments = <SharedFile>[...?widget.draft?.files];
  final _latestReply = LatestReply();
  bool _queueSending = false;
  final _subscriptions = <StreamSubscription<Object?>>[];

  /// This window's own export, for the chat it shows. It has no App Lock or
  /// session of its own: the main window's lock reaches it as the queue's
  /// visibility, and a sign-out closes the window.
  SessionExportController? _export;

  /// Whether the chat was shown; once it is, losing it (deleted or archived)
  /// closes the window.
  bool _opened = false;

  /// Whether the Activity inspector is open.
  bool _activityOpen = false;

  /// Whether Find in Conversation is open over this window's chat.
  bool _findOpen = false;
  final _findJump = TranscriptJump();

  /// Whether the composer held the focus when Find opened.
  bool _composerHadFocusBeforeFind = false;

  /// The agent whose detail the window's Activity panel shows. A window holds
  /// no session, so the detail only describes the agent: nothing is read from
  /// the session and nothing can be stopped or sent from here.
  final _agentSelection = ActivitySelection();

  void _toggleActivity() {
    setState(() => _activityOpen = !_activityOpen);
    if (!_activityOpen) _agentSelection.clear();
  }

  void _toggleFind() {
    if (!_findOpen) _composerHadFocusBeforeFind = _composerFocus.hasFocus;
    setState(() => _findOpen = !_findOpen);
    if (!_findOpen) _restoreComposerFocusAfterFind();
  }

  void _closeFind() {
    if (!_findOpen) return;
    setState(() => _findOpen = false);
    _restoreComposerFocusAfterFind();
  }

  /// Gives the caret back to the composer when Find took it from there.
  void _restoreComposerFocusAfterFind() {
    final had = _composerHadFocusBeforeFind;
    _composerHadFocusBeforeFind = false;
    if (had && _composerFocus.canRequestFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_findOpen) _composerFocus.requestFocus();
      });
    }
  }

  void _showAgentDetails(String agentId) {
    final thread = _thread;
    final roster = thread == null ? null : _chat.subagentsIn(thread);
    if (roster == null) return;
    _agentSelection.select(agentKeyOf(roster, agentId), source: 'transcript');
    if (!_activityOpen) _toggleActivity();
  }

  ({String title, bool pinned})? _reported;

  ConversationWindowArgs get _args => widget.args;
  ConversationWindowLink get _link => widget.link;

  @override
  void initState() {
    super.initState();
    _attention = AttentionNotifier(
      service: null,
      settings: null,
      onOpen: (_) {},
    );
    final link = widget.link;
    if (link is QueueWindowLink && _args.ownerKey != null) {
      _protectedQueue = BrokerQueueStore(
        (link as QueueWindowLink).queueOperation,
        visibility: (link as QueueWindowLink).queueVisibility,
      );
    }
    _chat = ChatController(
      queueStore: _protectedQueue == null ? null : () async => _protectedQueue!,
      queueScope: _protectedQueue == null
          ? null
          : (thread, profile) =>
                _protectedQueue!.visible && thread.id == _args.threadId
                ? QueueScope(
                    serverKey: _args.baseUrl,
                    accountKey: _args.ownerKey!,
                    profile: profile,
                    conversationId: thread.id,
                  )
                : null,
      queueChanges: _protectedQueue,
      canShowQueues: _protectedQueue == null
          ? null
          : () => _protectedQueue!.visible,
      repository: widget.chat,
      models: widget.models,
      transport: widget.transport,
      attention: _attention,
      report: _showMessage,
    )..addListener(_changed);
    _needsYou = needsYouQueueFor(
      _chat,
      breadcrumbs: context.read<Breadcrumbs?>() ?? Breadcrumbs.none,
      onArrived: (entry) {
        if (mounted) announceNeedsYou(context, entry.kind);
      },
    );
    _attachmentSource =
        widget.attachmentSource ?? PluginAttachmentSource.of(context);
    unawaited(_chat.loadThreads(_args.profile));
    _chat.open(
      NotificationTarget(threadId: _args.threadId, profile: _args.profile),
      fetchMissing: true,
    );
    final api = widget.api;
    if (api != null) {
      _export = newSessionExportController(context, api: api)
        ..addListener(_exportChanged);
    }
    _subscriptions
      ..add(_link.commands.listen(_onCommand))
      ..add(_link.keyChanges.listen(_onKeyChanged));
    if (link is QueueWindowLink) {
      final images = context.read<ToolImageLoader?>();
      _subscriptions.add(
        (link as QueueWindowLink).queueVisibility.listen((visible) {
          if (visible) return;
          _export?.locked();
          // Images from other hosts are in memory only, and go with the lock.
          if (images != null) unawaited(images.clear());
        }),
      );
    }
    unawaited(_link.present(frameName: _args.frameName, title: _args.title));
  }

  bool _exportBusyReported = false;

  void _exportChanged() {
    if (!mounted) return;
    final busy = _export?.busy ?? false;
    if (busy != _exportBusyReported) {
      _exportBusyReported = busy;
      if (_link case final ExportBusyWindowLink link) {
        link.reportExportBusy(busy);
      }
    }
    setState(() {});
  }

  /// "Export Chat as JSON…" for [thread]: absent without a profile, disabled
  /// while this window's export runs.
  ExportJsonOffer? _exportOffer(ChatThread thread) {
    final export = _export;
    final profile = _args.profile;
    if (export == null || profile == null || !thread.remote) return null;
    return ExportJsonOffer(
      enabled: !export.busy,
      onSelected: () => unawaited(
        showSessionExport(
          context,
          export,
          sessionId: thread.id,
          profile: profile,
          title: thread.title,
        ),
      ),
    );
  }

  ChatThread? get _thread {
    final selected = _chat.selectedThread;
    return selected?.id == _args.threadId ? selected : null;
  }

  void _changed() {
    if (!mounted) return;
    final thread = _thread;
    if (thread != null) {
      _opened = true;
      final state = (title: thread.title, pinned: thread.pinned);
      if (state != _reported) {
        _reported = state;
        _link.reportThread(thread.title, pinned: thread.pinned);
      }
    } else if (_opened && !_chat.loadingThreads) {
      unawaited(_link.close());
    }
    setState(() {});
  }

  /// A [ThreadAction], by name, from the main window's menu bar while this
  /// window is key. The main window closes windows natively.
  void _onCommand(String command) {
    if (command == kInspectorWindowCommand) {
      if (mounted && _thread != null) _toggleActivity();
      return;
    }
    if (command == kFindWindowCommand) {
      if (mounted && _thread != null) _toggleFind();
      return;
    }
    final action = ThreadAction.values.asNameMap()[command];
    final thread = _thread;
    if (action == null || thread == null || !mounted) return;
    if (action == ThreadAction.pin) return _togglePin();
    unawaited(
      runThreadAction(
        context,
        action,
        thread: thread,
        housekeeping: _chat.housekeeping,
        exportJson: _exportOffer(thread),
      ),
    );
  }

  void _onKeyChanged(bool key) {
    _link.reportFocus(key);
    if (!key) return;
    _chat.checkConnection();
    if (_thread != null) unawaited(_chat.refreshThread(_args.threadId));
  }

  void _togglePin() {
    final thread = _thread;
    final housekeeping = _chat.housekeeping;
    if (thread == null || housekeeping == null) return;
    unawaited(housekeeping.setPinned(thread, !thread.pinned));
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// Sends a prompt and reports whether the chat accepted it. A structured
  /// result's choice passes [includeAttachments] false so it never takes the
  /// composer's draft attachments.
  Future<bool> _send(
    String text, {
    bool includeAttachments = true,
    bool clearDraft = true,
  }) async {
    if (_queueSending) return false;
    final typed = text.trim();
    final files = includeAttachments
        ? List.of(_attachments)
        : const <SharedFile>[];
    if (typed.isEmpty && files.isEmpty) return false;
    setState(() => _queueSending = true);
    final target = _chat.selectedThread;
    final profile = _chat.profile;
    bool accepted;
    try {
      accepted = await _chat.submit(typed, files);
    } on Object {
      _showMessage('Could not send this prompt. Your draft was kept.');
      return false;
    } finally {
      if (mounted) setState(() => _queueSending = false);
    }
    if (!mounted || !accepted) return false;
    if (clearDraft &&
        profile == _chat.profile &&
        (target == null || target == _chat.selectedThread) &&
        _composerController.text.trim() == typed &&
        _attachments.length == files.length &&
        files.every(_attachments.contains)) {
      setState(() {
        _composerController.clear();
        _attachments.clear();
      });
    }
    return true;
  }

  Future<bool> _sendPartChoice(String label) {
    if (label.trimLeft().startsWith('/')) return Future.value(false);
    return _send(label, includeAttachments: false, clearDraft: false);
  }

  @override
  void dispose() {
    _agentSelection.dispose();
    _protectedQueue?.dispose();
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _export
      ?..removeListener(_exportChanged)
      ..dispose();
    _needsYou.dispose();
    _chat
      ..removeListener(_changed)
      ..dispose();
    _attention.dispose();
    _composerController.dispose();
    _composerFocus.dispose();
    _latestReply.dispose();
    _findJump.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chat = _chat;
    final thread = _thread;
    _latestReply.follow(chat, thread);
    // This window's own chat decides, so another window's work never shows.
    final subtitle = workingToolbarSubtitle(
      chat,
      thread,
      profile: _args.profile,
      model: (chat.modelChoice ?? chat.modelOptions?.current)?.modelId,
    );
    final toolbar = ConversationWindowToolbar(
      title: thread?.title ?? _args.title,
      subtitle: subtitle.subtitle,
      subtitleBuilder: subtitle.subtitleBuilder,
      pinned: thread?.pinned ?? false,
      onShowInMain: () => _link.showInMain(_args.threadId, _args.profile),
      onTogglePin: thread == null ? null : _togglePin,
      onShare: thread == null
          ? null
          : (anchor) => _link.share(threadTranscript(thread.messages), anchor),
      activityOpen: _activityOpen,
      activityWaiting: _needsYou.count,
      onToggleActivity: thread == null ? null : _toggleActivity,
      folderButton: thread == null
          ? null
          : BoundFolderToolbarButton(
              chat: chat,
              thread: thread,
              conversationWindow: true,
            ),
      exportJson: thread == null ? null : _exportOffer(thread),
      onAction: thread == null
          ? null
          : (action) => runThreadAction(
              context,
              action,
              thread: thread,
              housekeeping: chat.housekeeping,
              exportJson: _exportOffer(thread),
            ),
    );
    final Widget body;
    if (thread != null) {
      _partReceipts.follow(profile: chat.profile, chatId: chat.selectedId);
      body = boundChatThreadView(
        onShowAgentDetails: _showAgentDetails,
        toolCallExpansion: _toolCallExpansion,
        toolValueBudget: _toolValueBudget,
        chat: chat,
        thread: thread,
        composerController: _composerController,
        composerFocus: _composerFocus,
        attachments: _attachments,
        attachmentSource: _attachmentSource,
        onAddAttachments: (files) {
          final added = newAttachments(_attachments, files);
          if (added.isEmpty) return;
          setState(() => _attachments.addAll(added));
        },
        onRemoveAttachment: (file) => setState(() => _attachments.remove(file)),
        onSend: _send,
        onPartChoose: _queueSending ? null : _sendPartChoice,
        partReceipts: _partReceipts,
        commandRunning: _queueSending,
        latestReply: _latestReply,
        needsYou: _needsYou,
        jumps: _findJump,
        findBar: _findOpen
            ? ConversationFindPanel(
                messages: thread.messages,
                olderMessagesNotLoaded: chat.hasOlder(thread.id),
                historyNotLoaded: chat.historyStatusOf(thread) != null,
                onJump: _findJump.to,
                onClose: _closeFind,
              )
            : null,
      );
    } else if (_opened) {
      // Gone (deleted or archived); the window is closing.
      body = const SizedBox.shrink();
    } else if (!chat.threadsFailed && !chat.openFailed) {
      body = const Center(child: CircularProgressIndicator.adaptive());
    } else {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Could not open this chat'),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _link.close,
              child: const Text('Close Window'),
            ),
          ],
        ),
      );
    }
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyW, meta: true): _link.close,
        const SingleActivator(LogicalKeyboardKey.digit0, meta: true):
            _link.showMain,
        const SingleActivator(LogicalKeyboardKey.keyP, meta: true, shift: true):
            _togglePin,
      },
      child: Scaffold(
        body: Column(
          children: [
            toolbar,
            Expanded(
              child: InspectorLayout(
                content: body,
                shown: _activityOpen && thread != null,
                inspector: BoundActivityPanel(
                  chat: chat,
                  thread: thread,
                  selection: _agentSelection,
                  readOnly: true,
                ),
                panelKey: const Key('activity-inspector'),
                onDismissOverlay: _toggleActivity,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
