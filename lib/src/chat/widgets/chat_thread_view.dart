import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_chat_core/flutter_chat_core.dart'
    show InMemoryChatController, User;
import 'package:flutter_chat_ui/flutter_chat_ui.dart'
    show Chat, ComposerHeightNotifier;
import 'package:provider/provider.dart';

import '../../bot_mode/bot_chat_context.dart';
import '../../bot_mode/widgets/bot_chat_banner.dart';
import '../../share/shared_item.dart';
import '../../theme/platform_chrome.dart';
import '../attachments/attachment_source.dart';
import '../attachments/attachment_surface.dart';
import '../chat_message_kinds.dart';
import '../chat_branch_family.dart';
import '../chat_models.dart';
import '../chat_theme.dart';
import '../queued_prompt.dart';
import '../slash_command.dart';
import '../starter_prompts.dart';
import '../../memory/memory_decisions.dart';
import 'chat_builders.dart';
import 'memory_tool_body.dart';
import '../../voice/dictation_controller.dart';
import '../../voice/voice_message_recording.dart';
import '../activity/widgets/needs_you_dock.dart'
    show NeedsYouDockBuilder, needsYouCompactFor;
import 'chat_composer_builder.dart';
import 'transcript_jump.dart';
import 'chat_earlier_messages_failed_row.dart';
import 'chat_history_state.dart';
import 'message_actions.dart' show TurnActionStatus;
import 'quote_selection.dart';
import '../parts/chat_data_part.dart' show ChatPartSend;
import '../parts/chat_part_receipts.dart';
import '../tool_value_budget.dart';
import 'link_tool_bodies.dart' show launchPage;
import 'tool_call_expansion.dart';
import '../tool_progress.dart';
import '../reactions/reaction_state.dart';

/// The id of [thread]'s last message once it is a finished reply, the one
/// that can be asked again; null otherwise.
String? latestFinishedReplyId(ChatThread? thread) {
  final last = thread?.messages.lastOrNull;
  return last != null && last.role == ChatRole.assistant && !last.isPending
      ? last.id
      : null;
}

/// Whether [thread] is a chat that does not exist yet: the welcome view's.
bool _isNewChat(ChatThread thread) =>
    !thread.remote &&
    (thread.messages.isEmpty || thread.workspaceChoice != null);

/// The open thread's messages and composer, in a column capped at
/// [kChatColumnMaxWidth]: the content of the main window's chat and of a
/// conversation window.
class ChatThreadView extends StatelessWidget {
  const ChatThreadView({
    super.key,
    required this.thread,
    this.botContext,
    required this.chatController,
    required this.composerController,
    required this.composerFocus,
    this.dictation,
    this.voiceRecording,
    required this.attachments,
    required this.attachmentSource,
    required this.onAddAttachments,
    required this.onRemoveAttachment,
    this.onOpenPromptLibrary,
    required this.onSend,
    this.slashCommands = const [],
    this.commandRunning = false,
    this.queueView,
    this.sendTarget,
    this.starterPrompts,
    this.welcomeCard,
    this.onCheckProviders,
    required this.onPickStarter,
    required this.latestReplyId,
    this.turnActionStatus,
    this.modelPill,
    this.header,
    this.findBar,
    this.jumps,
    this.activityLine,
    this.dock,
    this.reactionsFor,
    this.onReactionDetails,
    this.memoryDecisions,
    this.onRetry,
    this.onEdit,
    this.promptEditPlan,
    this.onEditPrompt,
    this.onBranch,
    this.onLoadOlder,
    this.onAnswerApproval,
    this.onAnswerClarify,
    this.onSkipUnsupported,
    this.onAnswerVault,
    this.onStop,
    this.queued = const [],
    this.onRemoveQueued,
    this.onSendQueued,
    this.greetingName,
    this.welcome = true,
    this.showSources = true,
    this.screenPreview,
    this.sendHeld = false,
    this.draftHandedBack = false,
    this.onShowAgentDetails,
    this.toolCallExpansion,
    this.toolProgress,
    this.onPartChoose,
    this.onOpenLink,
    this.partReceipts,
    this.toolValueBudget,
    this.workingDirectoryRow,
    this.branchNotice,
    this.workspaceNotice,
    this.historyStatus,
    this.onRetryHistory,
    this.earlierMessages,
  });

  /// Set while a stored chat has no messages on screen because they are
  /// loading or failed to load: the transcript then shows that instead of the
  /// welcome view. Null for a chat that shows its messages or a new one.
  final ChatHistoryStatus? historyStatus;

  /// Reads the messages of a chat whose [historyStatus] is failed again.
  final VoidCallback? onRetryHistory;

  /// Set when the chat shows messages but its older ones failed to load: a
  /// row with Retry then leads the transcript ([onRetryHistory] reads again).
  final ChatEarlierMessagesStatus? earlierMessages;

  final ChatThread? thread;

  /// Where a new chat's first message will run, directly above the composer
  /// of the welcome view. Null where the chat shows none (the quick panel, a
  /// conversation window, an older server).
  final Widget? workingDirectoryRow;

  /// The row that names the chat this one was branched from, between the
  /// header and the transcript, above [workspaceNotice]. Null where the chat
  /// shows none (the quick panel, a conversation window).
  final Widget? branchNotice;

  /// The notice that Hermes started this chat in another folder than the one
  /// picked, between the header and the transcript.
  final Widget? workspaceNotice;

  /// The activity line, drawn under the header (and its divider) above a Bot
  /// Chat banner; it is a plain widget that folds away by itself. Null draws
  /// none.
  final Widget? activityLine;

  /// The Needs-you dock, built inside the composer's box so it sits directly
  /// above the composer, moves with it and is part of the height the
  /// transcript clears. Null shows none.
  final NeedsYouDockBuilder? dock;
  final List<ReportedReaction>? Function(DurableReactionRow row)? reactionsFor;
  final VoidCallback? onReactionDetails;

  /// Approves and rejects the staged memory writes the chat's cards show.
  final MemoryDecisions? memoryDecisions;
  final BotChatContext? botContext;
  final InMemoryChatController chatController;
  final TextEditingController composerController;
  final FocusNode composerFocus;

  /// Dictation into the composer; none in a conversation window.
  final DictationController? dictation;
  final VoiceMessageRecording? voiceRecording;
  final List<SharedFile> attachments;
  final AttachmentSource attachmentSource;
  final ValueChanged<List<SharedFile>> onAddAttachments;
  final ValueChanged<SharedFile> onRemoveAttachment;

  /// Opens the prompt library from the composer; the main window passes it.
  final VoidCallback? onOpenPromptLibrary;
  final ValueChanged<String> onSend;
  final List<SlashCommand> slashCommands;
  final bool commandRunning;
  final Widget? queueView;

  /// The chat a send goes to; a send held back for a dictation is dropped
  /// when this changed meanwhile.
  final Object? Function()? sendTarget;
  final List<StarterPrompt>? starterPrompts;

  /// Takes the place of the starter prompts while the profile has no usable
  /// model.
  final Widget? welcomeCard;

  /// A reply that failed with the model provider's error offers a way to
  /// Model providers; none where the chat has no such screen.
  final VoidCallback? onCheckProviders;
  final ValueChanged<StarterPrompt> onPickStarter;
  final ValueListenable<String?> latestReplyId;
  final ValueListenable<TurnActionStatus>? turnActionStatus;
  final VoidCallback? onRetry;
  final VoidCallback? onEdit;

  /// Takes the prompt with the given flyer message id back into the composer;
  /// null leaves every prompt without an Edit action.
  final void Function(String messageId, PromptEditPlan plan)? onEditPrompt;

  /// The plan for taking a prompt back, or null when it cannot be done now.
  /// The prompt's Edit is shown only where this answers.
  final PromptEditPlan? Function(String messageId)? promptEditPlan;

  /// Copies the chat up to the reply of the given message id into a new one.
  final ValueChanged<String>? onBranch;
  final Widget? modelPill;

  /// Shown above the thread in a wide layout.
  final Widget? header;

  /// Find in Conversation over this chat's loaded messages, drawn under the
  /// header. Null draws none.
  final Widget? findBar;

  /// Brings a message into view when Find in Conversation picks it.
  final TranscriptJump? jumps;
  final Future<void> Function()? onLoadOlder;
  final Future<void> Function(String requestId, String choice)?
  onAnswerApproval;
  final Future<void> Function(
    String requestId,
    Map<String, List<String>> answers,
  )?
  onAnswerClarify;
  final Future<void> Function(String requestId, UnsupportedKind kind)?
  onSkipUnsupported;
  final Future<void> Function(
    String requestId,
    VaultKind kind, {
    String identifier,
    String password,
    String code,
  })?
  onAnswerVault;
  final Future<void> Function()? onStop;
  final List<QueuedPrompt> queued;
  final ValueChanged<QueuedPrompt>? onRemoveQueued;
  final VoidCallback? onSendQueued;

  /// The signed-in user's name for the welcome view's greeting.
  final String? greetingName;

  /// Whether an empty chat shows the welcome view; the quick panel shows
  /// just the composer instead.
  final bool welcome;

  /// Whether a finished reply shows the row of the pages it drew on; the quick
  /// panel's does not.
  final bool showSources;

  /// The Bot screen's preview under a running `computer_use` call; none in a
  /// window that holds no screen.
  final ScreenPreviewBuilder? screenPreview;

  /// A full restore of this chat is settling: Send is off until it ends.
  final bool sendHeld;

  /// A restore just put the last message back into the composer.
  final bool draftHandedBack;

  /// Opens an agent's details in the Activity panel from the reply's agent
  /// card; none where the chat has no panel (the quick panel).
  final ValueChanged<String>? onShowAgentDetails;

  /// Keeps the tool calls the reader opened beyond the rows that show them;
  /// each row keeps its own when null.
  final ToolCallExpansionStore? toolCallExpansion;

  /// Where the chat's running calls report their progress; each card listens
  /// for its own call. Null draws none.
  final ToolProgressStore? toolProgress;

  /// Sends a choice of a structured result through the chat's normal send
  /// path; null leaves the choices read-only.
  final ChatPartSend? onPartChoose;

  /// Opens a safe web address a structured result named. Null falls back to
  /// the system browser.
  final ValueChanged<Uri>? onOpenLink;

  /// What was already chosen from the chat's structured results.
  final ChatPartReceipts? partReceipts;

  /// What the open tool cards of this chat may colour in all.
  final ToolValueBudget? toolValueBudget;

  @override
  Widget build(BuildContext context) {
    final openThread = thread;
    final messages = openThread?.messages ?? const <ChatMessage>[];
    final lastPromptIndex = messages.lastIndexWhere(
      (message) => message.isPrompt,
    );
    // The row Edit is hidden only where the reply bar's own Edit exists: a
    // thread ending on a prompt with no finished reply has no bar, so its
    // prompt keeps the row Edit.
    final lastPromptHasReply =
        lastPromptIndex >= 0 &&
        messages
            .skip(lastPromptIndex + 1)
            .any(
              (message) =>
                  message.role == ChatRole.assistant && !message.isPending,
            );
    final lastPromptId = lastPromptHasReply
        ? messages[lastPromptIndex].id
        : null;
    final builders =
        buildChatBuilders(
          starterPrompts: starterPrompts,
          welcomeCard: welcomeCard,
          onCheckProviders: onCheckProviders,
          showSources: showSources,
          onPickPrompt: onPickStarter,
          greetingName: greetingName,
          assistantName: botContext?.title,
          latestReplyId: latestReplyId,
          turnActionStatus: turnActionStatus,
          lastPromptId: lastPromptId,
          onRetry: onRetry,
          onEdit: onEdit,
          promptEditPlan: promptEditPlan,
          onEditPrompt: onEditPrompt,
          onBranch: onBranch,
          onQuote: (text) => quoteIntoComposer(
            composerController,
            text,
            focusNode: composerFocus,
          ),
          transcriptController: chatController,
          onLoadOlder: onLoadOlder,
          onAnswerApproval: onAnswerApproval,
          onAnswerClarify: onAnswerClarify,
          onSkipUnsupported: onSkipUnsupported,
          onAnswerVault: onAnswerVault,
          reactionsFor: reactionsFor,
          onReactionDetails: onReactionDetails,
          screenPreview: screenPreview,
          onShowAgentDetails: onShowAgentDetails,
          topSliver: earlierMessages == null
              ? null
              : SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      kChatGutter,
                      0,
                      kChatGutter,
                      kChatTurnGap,
                    ),
                    child: ChatEarlierMessagesFailedRow(
                      status: earlierMessages!,
                      onRetry:
                          earlierMessages == ChatEarlierMessagesStatus.failed
                          ? onRetryHistory
                          : null,
                    ),
                  ),
                ),
          toolCallExpansion: toolCallExpansion,
          toolProgress: toolProgress,
          jumps: jumps,
          onPartChoose: onPartChoose,
          onOpenLink: onOpenLink ?? launchPage,
          partReceipts: partReceipts,
        ).copyWith(
          composerBuilder: buildChatComposer(
            controller: composerController,
            focusNode: composerFocus,
            dictation: dictation,
            voiceRecording: voiceRecording,
            botContext: botContext,
            attachments: attachments,
            onRemoveAttachment: onRemoveAttachment,
            onOpenPromptLibrary: onOpenPromptLibrary,
            replying: thread?.isReplying == true,
            onStop: thread?.isReplying == true ? onStop : null,
            queued: queued,
            onRemoveQueued: onRemoveQueued,
            onSendQueued: onSendQueued,
            modelPill: modelPill,
            slashCommands: slashCommands,
            commandRunning: commandRunning,
            queueView: queueView,
            sendTarget: sendTarget,
            sendHeld: sendHeld,
            draftHandedBack: draftHandedBack,
            dock: dock,
            workingDirectoryRow: openThread == null || _isNewChat(openThread)
                ? workingDirectoryRow
                : null,
          ),
        );
    // copyWith takes a null builder as "none", so only the panel's case
    // replaces the welcome view.
    final history = historyStatus;
    final shown = history != null
        ? builders.copyWith(
            emptyChatListBuilder: (context) => ChatHistoryState(
              key: ValueKey(history),
              status: history,
              onRetry: onRetryHistory,
              bottomPadding:
                  context.watch<ComposerHeightNotifier>().height +
                  MediaQuery.paddingOf(context).bottom,
            ),
          )
        : welcome
        ? builders
        : builders.copyWith(
            emptyChatListBuilder: (_) => const SizedBox.shrink(),
          );

    final transcript = Expanded(
      child: AttachmentSurface(
        source: attachmentSource,
        onAdd: onAddAttachments,
        builder: (context, openAttachMenu) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: kChatColumnMaxWidth),
            child: SizedBox.expand(
              child: MemoryDecisionsScope(
                decisions: memoryDecisions,
                child: FlyerMaterialScope(
                  child: Chat(
                    // The controller too: after a profile switch the
                    // same id names another thread.
                    key: ValueKey((thread?.id, chatController)),
                    chatController: chatController,
                    currentUserId: kUserAuthorId,
                    resolveUser: (id) async => User(id: id),
                    onMessageSend: onSend,
                    onAttachmentTap: openAttachMenu,
                    theme: buildChatTheme(Theme.of(context)),
                    builders: shown,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final column = Column(
      children: [
        if (header case final header?) ...[
          header,
          if (platformChromeOf(context) != PlatformChrome.macos)
            const Divider(height: 1),
        ],
        // The line gives way while the keyboard leaves a small phone little
        // room, as the Needs-you card collapses then.
        if (activityLine case final line?)
          ViewMetricsBuilder(
            builder: (context, media) =>
                needsYouCompactFor(media) ? const SizedBox.shrink() : line,
          ),
        ?branchNotice,
        ?workspaceNotice,
        if (botContext case final bot?) BotChatBanner(context: bot),
        // Find is bounded by the room the fixed rows above leave, not by the
        // whole column: with the keyboard up, a small phone must not be pushed
        // past its bounds by the panel, so the panel takes what is left and
        // scrolls, and the transcript keeps the rest. The slot stays in the
        // tree while Find is closed (zero high), so opening it does not rebuild
        // the transcript or lose its scroll position.
        Expanded(
          child: LayoutBuilder(
            builder: (context, limits) {
              final bar = findBar;
              return Column(
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: bar == null || !limits.maxHeight.isFinite
                          ? 0
                          : limits.maxHeight,
                    ),
                    child: bar ?? const SizedBox.shrink(),
                  ),
                  transcript,
                ],
              );
            },
          ),
        ),
      ],
    );
    final budget = toolValueBudget;
    return budget == null
        ? column
        : ToolValueBudgetScope(budget: budget, child: column);
  }
}
