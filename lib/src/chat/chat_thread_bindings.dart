import 'dart:async';

import 'package:flutter/widgets.dart';

import '../bot_screen/bot_screen_controller.dart';
import '../bot_screen/widgets/bound_bot_screen_preview.dart';
import '../models/widgets/composer_model_pill.dart';
import '../models/widgets/model_setup_dialog.dart';
import '../share/shared_item.dart';
import '../voice/dictation_controller.dart';
import '../voice/voice_message_recording.dart';
import 'activity/bound_activity_line.dart';
import 'activity/bound_needs_you_dock.dart';
import 'activity/needs_you_queue.dart';
import 'attachments/attachment_source.dart';
import 'chat_controller.dart';
import 'chat_branch_family.dart';
import 'widgets/queued_prompts.dart';
import 'chat_models.dart';
import 'slash_command.dart';
import 'starter_prompts.dart';
import 'widgets/chat_thread_view.dart';
import 'widgets/message_actions.dart' show TurnActionStatus;
import 'parts/chat_data_part.dart' show ChatPartSend;
import 'parts/chat_part_receipts.dart';
import 'tool_value_budget.dart' show ToolValueBudget;
import 'widgets/tool_call_expansion.dart';
import 'widgets/transcript_jump.dart';

/// The current chat model, its discovery state, and recovery actions.
Widget composerModelPill(ChatController chat, {VoidCallback? onSetupModel}) =>
    Builder(
      builder: (context) {
        final profile = chat.profile;
        final thread = chat.selectedThread;
        return ComposerModelPill(
          options: chat.modelOptions,
          state: chat.modelOptionsState,
          choice: chat.modelChoice,
          onChanged: (choice) {
            if (chat.active &&
                chat.profile == profile &&
                identical(chat.selectedThread, thread)) {
              chat.chooseModel(choice);
            }
          },
          onRetry: chat.refreshModelOptions,
          onPickerOpened: () => unawaited(chat.refreshModelOptionsQuietly()),
          pickerUpdates: chat,
          pickerOptions: () => chat.modelOptions,
          pickerChoice: () => chat.modelChoice,
          onSetup:
              onSetupModel ??
              () async {
                final profile = chat.profile;
                final generation = chat.threadListGeneration;
                await showModelSetup(context, profile);
                if (!context.mounted ||
                    !chat.active ||
                    chat.profile != profile ||
                    chat.threadListGeneration != generation) {
                  return;
                }
                await chat.refreshModelOptions();
              },
        );
      },
    );

/// The files of [picked] that [attachments] does not hold yet.
List<SharedFile> newAttachments(
  List<SharedFile> attachments,
  List<SharedFile> picked,
) => [
  for (final file in picked)
    if (!attachments.contains(file)) file,
];

/// The latest finished reply of the shown chat and what its turn actions
/// may do, which the chat's message actions follow.
class LatestReply {
  final id = ValueNotifier<String?>(null);
  final status = ValueNotifier(TurnActionStatus.idle);
  var _disposed = false;

  /// Follows [thread] of [chat]; called from build, so the notifiers change
  /// after the frame.
  void follow(ChatController chat, ChatThread? thread) {
    final latest = latestFinishedReplyId(thread);
    final turn = thread == null
        ? TurnActionStatus.idle
        : chat.turnActionStatus(thread);
    if (id.value == latest && status.value == turn) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed) return;
      id.value = latest;
      status.value = turn;
    });
  }

  void dispose() {
    _disposed = true;
    id.dispose();
    status.dispose();
  }
}

Widget? protectedQueueView(ChatController chat, ChatThread? t) =>
    t == null ||
        chat.queueStore == null ||
        chat.queuedIn(t).isEmpty &&
            chat.queueErrorIn(t) == null &&
            !chat.queueBusy(t) &&
            chat.queuesVisible
    ? null
    : QueuedPrompts(
        prompts: chat.queuedIn(t),
        busy: chat.queueBusy(t),
        reviewRequired: chat.queueNeedsReview(t),
        available: chat.queueAvailable(t),
        locked: !chat.queuesVisible,
        storageError: chat.queueErrorIn(t),
        onRemove: (prompt) => chat.removeQueued(t, prompt),
        onSendNow:
            chat.queuePaused(t) && !chat.queueBusy(t) && chat.queueAvailable(t)
            ? () => chat.sendQueued(t)
            : null,
        onInspect: () => chat.inspectQueued(t),
      );

/// [ChatThreadView] for [thread] of [chat], with the chat's answers,
/// retries, paging and queue bound to [chat]. A null [thread] (a new chat)
/// has none of them. Only the main window lets the last prompt be edited
/// ([editable]), branches a chat into a new one ([branchable]) and offers
/// [starterPrompts] (or a [welcomeCard] in their place), slash commands and a
/// [header]. [onCheckProviders] is the failed reply's way to Model providers.
/// [branchNotice] is the row that names the chat a branch came from; only the
/// main window passes one, so a window or the quick panel shows none and cannot
/// navigate. A [screen] shows the Bot screen's preview under a running
/// `computer_use`
/// call, and a tap on it calls [onOpenScreen]. With a [needsYou] queue (the
/// screen owns it) the requests that wait on the user dock above the
/// composer. [onOpenActivity] draws the activity line under the header and
/// opens the Activity panel from it; without it no line is drawn (the Mac
/// toolbar and the quick panel). A [toolCallExpansion] keeps the tool calls the
/// reader opened while the list is rebuilt.
ChatThreadView boundChatThreadView({
  required ChatController chat,
  required ChatThread? thread,
  required TextEditingController composerController,
  required FocusNode composerFocus,
  DictationController? dictation,
  VoiceMessageRecording? voiceRecording,
  required List<SharedFile> attachments,
  required AttachmentSource attachmentSource,
  required ValueChanged<List<SharedFile>> onAddAttachments,
  required ValueChanged<SharedFile> onRemoveAttachment,
  VoidCallback? onOpenPromptLibrary,
  required ValueChanged<String> onSend,
  required LatestReply latestReply,
  bool welcome = true,
  bool showSources = true,
  bool editable = false,
  bool branchable = false,
  void Function(String messageId, PromptEditPlan plan)? onEditPrompt,
  String? greetingName,
  Object? Function()? sendTarget,
  List<SlashCommand> slashCommands = const [],
  bool commandRunning = false,
  List<StarterPrompt>? starterPrompts,
  Widget? welcomeCard,
  VoidCallback? onCheckProviders,
  ValueChanged<StarterPrompt>? onPickStarter,
  Widget? header,
  Widget? findBar,
  TranscriptJump? jumps,
  Widget? recipientChip,
  VoidCallback? onSetupModel,
  BotScreenController? screen,
  VoidCallback? onOpenScreen,
  bool draftHandedBack = false,
  ValueChanged<String>? onShowAgentDetails,
  NeedsYouQueue? needsYou,
  VoidCallback? onOpenActivity,
  Widget? workingDirectoryRow,
  Widget? workspaceNotice,
  Widget? branchNotice,
  ToolCallExpansionStore? toolCallExpansion,
  ToolValueBudget? toolValueBudget,
  ChatPartSend? onPartChoose,
  ValueChanged<Uri>? onOpenLink,
  ChatPartReceipts? partReceipts,
}) {
  final t = thread;
  return ChatThreadView(
    workingDirectoryRow: workingDirectoryRow,
    workspaceNotice: workspaceNotice,
    branchNotice: branchNotice,
    thread: t,
    historyStatus: t == null ? null : chat.historyStatusOf(t),
    onRetryHistory: t == null ? null : () => chat.retryHistory(t),
    earlierMessages: t == null ? null : chat.earlierMessagesStatusOf(t),
    sendHeld: t != null && chat.sendHeldIn(t),
    draftHandedBack: draftHandedBack,
    activityLine: t == null || onOpenActivity == null
        ? null
        : BoundActivityLine(chat: chat, thread: t, onOpen: onOpenActivity),
    onShowAgentDetails: onShowAgentDetails,
    toolCallExpansion: toolCallExpansion,
    toolProgress: chat.toolProgress,
    toolValueBudget: toolValueBudget,
    onPartChoose: onPartChoose,
    onOpenLink: onOpenLink,
    partReceipts: partReceipts,
    screenPreview: screen == null
        ? null
        : (run) => BoundBotScreenPreview(
            key: BoundBotScreenPreview.keyFor(screen, run.replyId),
            controller: screen,
            replyId: run.replyId,
            startedAt: run.startedAt,
            onTap: onOpenScreen,
          ),
    dock: needsYou == null
        ? null
        : (context, compact) =>
              BoundNeedsYouDock(chat: chat, queue: needsYou, compact: compact),
    reactionsFor: t == null ? null : (row) => chat.reactionsFor(t, row),
    onReactionDetails: t == null
        ? null
        : () => chat.reactionsIn(t)?.detailsOpened(),
    memoryDecisions: t == null ? null : chat.memoryDecisionsIn(t),
    chatController: chat.controllerFor(t),
    composerController: composerController,
    composerFocus: composerFocus,
    dictation: dictation,
    voiceRecording: voiceRecording,
    attachments: attachments,
    attachmentSource: attachmentSource,
    onAddAttachments: onAddAttachments,
    onRemoveAttachment: onRemoveAttachment,
    onOpenPromptLibrary: onOpenPromptLibrary,
    onSend: onSend,
    slashCommands: slashCommands,
    commandRunning:
        commandRunning ||
        !chat.modelSendAllowed ||
        t != null && chat.queueBusy(t),
    queueView: protectedQueueView(chat, t),
    sendTarget: sendTarget,
    starterPrompts: starterPrompts,
    welcomeCard: welcomeCard,
    onCheckProviders: onCheckProviders,
    onPickStarter: onPickStarter ?? (_) {},
    greetingName: greetingName,
    header: header,
    findBar: findBar,
    jumps: jumps,
    latestReplyId: latestReply.id,
    turnActionStatus: latestReply.status,
    welcome: welcome,
    showSources: showSources,
    modelPill: recipientChip == null
        ? composerModelPill(chat, onSetupModel: onSetupModel)
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: recipientChip),
              const SizedBox(width: 8),
              Flexible(
                child: composerModelPill(chat, onSetupModel: onSetupModel),
              ),
            ],
          ),
    botContext: t?.botContext,
    onRetry: t == null || chat.lastPromptText(t) == null
        ? null
        : () => chat.retry(t),
    // A held turn still offers Edit, dimmed with the reason (turnActionStatus).
    onEdit:
        !editable || t == null || !chat.canEditLastPrompt(t, ignoringHold: true)
        ? null
        : () => chat.editLastPrompt(t),
    onEditPrompt: !editable ? null : onEditPrompt,
    promptEditPlan: !editable || t == null
        ? null
        : (id) => chat.promptEditPlan(t, id),
    onBranch: !branchable || t == null || !chat.canBranch(t)
        ? null
        : (id) => unawaited(chat.branch(t, fromMessageId: id)),
    onLoadOlder: t == null || !chat.hasOlder(t.id)
        ? null
        : () => chat.loadOlder(t.id),
    onAnswerApproval: t == null
        ? null
        : (id, choice) => chat.answerApproval(t, id, choice),
    onAnswerClarify: t == null
        ? null
        : (id, answers) => chat.answerClarify(t, id, answers),
    onSkipUnsupported: t == null
        ? null
        : (id, kind) => chat.skipUnsupported(t, id, kind),
    onAnswerVault: t == null
        ? null
        : (id, kind, {identifier = '', password = '', code = ''}) =>
              chat.answerVaultRequest(
                t,
                id,
                kind,
                identifier: identifier,
                password: password,
                code: code,
              ),
    onStop: t == null || chat.transport == null
        ? null
        : () => chat.stopReply(t),
    queued: t == null ? const [] : chat.queuedIn(t),
    onRemoveQueued: t == null ? null : (prompt) => chat.removeQueued(t, prompt),
    onSendQueued: t == null || !chat.queuePaused(t)
        ? null
        : () => chat.sendQueued(t),
  );
}
