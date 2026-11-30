import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_chat_core/flutter_chat_core.dart';
import 'package:flutter_chat_ui/flutter_chat_ui.dart'
    show ChatMessage, ComposerHeightNotifier;
import 'package:provider/provider.dart';

import '../../settings/report_bug_link.dart' show LinkOpener;
import '../../theme/hermes_theme.dart';
import '../../widgets/markdown_links.dart';
import '../chat_message_kinds.dart';
import '../chat_branch_family.dart';
import '../chat_transport.dart' show ReplyStatusKind;
import '../../../l10n/l10n.dart';
import '../checkpoints/transcript_outcome.dart';
import '../reactions/reaction_state.dart';
import '../reactions/reaction_cards.dart';
import '../parts/chat_data_part.dart' show ChatPartSend;
import '../parts/chat_part_receipts.dart';
import '../chat_models.dart'
    show
        ApprovalRequest,
        ChatAttachment,
        ClarifyRequest,
        ReplyLoss,
        Subagent,
        ToolCall,
        UnsupportedKind,
        UnsupportedRequest,
        VaultKind,
        VaultRequest;
import '../attachments/draggable_attachment.dart';
import 'approval_card.dart';
import 'chat_text_message.dart';
import 'attachment_views.dart';
import 'clarify_card.dart';
import 'day_separator.dart';
import 'following_chat_list.dart';
import 'transcript_jump.dart';
import 'message_actions.dart';
import 'message_time.dart';
import 'prompt_actions.dart';
import 'quote_selection.dart';
import 'relative_time.dart';
import '../../macos/menu_selection_area.dart';
import 'message_drag_grip.dart';
import 'read_aloud_actions.dart';
import '../first_run_card.dart' show isProviderReplyError;
import '../sources/turn_sources.dart' show TurnSource;
import '../starter_prompts.dart';
import '../../providers/widgets/connect_model_card.dart'
    show ProviderReplyFailure;
import 'reasoning_block.dart';
import 'review_summary_note.dart';
import 'scroll_to_latest_button.dart';
import 'sources_row.dart';
import '../../theme/type_scale.dart';
import 'reply_duration.dart';
import 'reply_error_note.dart';
import 'reply_interrupted_note.dart';
import 'reply_reconnecting_note.dart';
import 'subagent_card.dart';
import 'tool_call_expansion.dart';
import 'tool_call_group.dart';
import '../tool_progress.dart';
import 'transcript_outcome_line.dart';
import 'unsupported_request_card.dart';
import 'vault_request_card.dart';
import 'welcome_view.dart';
import 'voice_message_attachment.dart';

/// The widest the messages and the composer grow; a wider window centers the
/// column, since long lines of prose are harder to read.
const double kChatColumnMaxWidth = 680;

/// Gutters around chat messages. The package's 8 px sat tighter than the top
/// bar and composer, and 2 px between the items of one reply ran the tool
/// cards into the text.
const double kChatGutter = 20;
const double kChatTurnGap = 20;
const double kChatItemGap = 8;

/// Builds the still preview of the Bot screen for the reply [run], which goes
/// under the tool calls of its latest `computer_use` call.
typedef ScreenPreviewBuilder = Widget Function(ScreenPreviewRun run);

/// The `flutter_chat_ui` builders that give Hermes' message kinds and empty
/// state their assistant-ui look inside a `Chat`.
///
/// Text goes through [ChatTextMessage] for both roles: it renders
/// markdown (headings, lists, tables, links, inline code, and fenced code
/// blocks with a language label and copy button) via `gpt_markdown`. Only the
/// surface differs — the user's turn is a rounded chip, the assistant's is
/// bare prose.
///
/// Widths are left to the caller: nothing here hard-codes a max width.
///
/// A finished reply gets an action bar. [latestReplyId] names the one reply
/// that can be asked again, and [onRetry] does it; while it is null nothing
/// can. [onEdit] takes that reply's prompt back to change it, and
/// [turnActionStatus] says while either runs or why it failed. [onBranch],
/// given a reply's message id, copies the chat up to that reply into a new
/// one; every finished reply offers it. The welcome
/// view offers [starterPrompts], the generic ones when null, and hands a
/// tapped one to [onPickPrompt]; a [welcomeCard] takes their place. A reply
/// that failed with the model provider's error offers [onCheckProviders].
/// While [onLoadOlder] is set, scrolling to the top of the thread calls it.
/// A tapped link goes to [openLink], the system browser when null. A
/// [topSliver] sits above the first message and scrolls with the thread. A
/// finished reply shows the row of the pages it drew on unless [showSources]
/// is false (the quick panel). A message that opens a new local day gets a
/// separator above it, read from the order in [transcriptController]. Every
/// user bubble and every finished reply shows its local time, and reply text
/// offers Quote when [onQuote] is given (a surface with a composer).
Builders buildChatBuilders({
  required ValueChanged<StarterPrompt> onPickPrompt,
  bool showSources = true,
  bool showArtifacts = true,
  List<StarterPrompt>? starterPrompts,
  Widget? welcomeCard,
  VoidCallback? onCheckProviders,
  String? greetingName,
  String? assistantName,
  ValueListenable<String?>? latestReplyId,
  ValueListenable<TurnActionStatus>? turnActionStatus,
  String? lastPromptId,
  VoidCallback? onRetry,
  VoidCallback? onEdit,
  PromptEditPlan? Function(String messageId)? promptEditPlan,
  void Function(String messageId, PromptEditPlan plan)? onEditPrompt,
  ValueChanged<String>? onBranch,
  Future<void> Function()? onLoadOlder,
  ValueChanged<String>? onQuote,
  ChatController? transcriptController,
  Future<void> Function(String requestId, String choice)? onAnswerApproval,
  Future<void> Function(String requestId, Map<String, List<String>> answers)?
  onAnswerClarify,
  Future<void> Function(String requestId, UnsupportedKind kind)?
  onSkipUnsupported,
  Future<void> Function(
    String requestId,
    VaultKind kind, {
    String identifier,
    String password,
    String code,
  })?
  onAnswerVault,
  List<ReportedReaction>? Function(DurableReactionRow row)? reactionsFor,
  VoidCallback? onReactionDetails,
  LinkOpener? openLink,
  ScreenPreviewBuilder? screenPreview,
  ValueChanged<String>? onShowAgentDetails,
  ChatPartSend? onPartChoose,
  ValueChanged<Uri>? onOpenLink,
  ChatPartReceipts? partReceipts,
  Widget? topSliver,
  ToolCallExpansionStore? toolCallExpansion,
  ToolProgressStore? toolProgress,
  TranscriptJump? jumps,
}) {
  final onLinkTap = markdownLinkHandler(open: openLink);
  return Builders(
    chatAnimatedListBuilder: (context, itemBuilder) => FollowingChatList(
      itemBuilder: itemBuilder,
      onEndReached: onLoadOlder,
      topSliver: topSliver,
      jumps: jumps,
    ),
    scrollToBottomBuilder: (context, animation, onPressed) =>
        ScrollToLatestButton(animation: animation, onPressed: onPressed),
    textMessageBuilder:
        (context, message, index, {required isSentByMe, groupStatus}) =>
            _buildText(
              context,
              message,
              index,
              isSentByMe: isSentByMe,
              groupStatus: groupStatus,
              latestReplyId: latestReplyId,
              turnActionStatus: turnActionStatus,
              onRetry: onRetry,
              onEdit: onEdit,
              promptEditPlan: promptEditPlan,
              onEditPrompt: onEditPrompt,
              lastPromptId: lastPromptId,
              onBranch: onBranch,
              onLinkTap: onLinkTap,
              onCheckProviders: onCheckProviders,
              showSources: showSources,
              showArtifacts: showArtifacts,
              onQuote: onQuote,
            ),
    imageMessageBuilder: (
      context,
      message,
      index, {
      required isSentByMe,
      groupStatus,
    }) => _buildAttachment(message.metadata, image: true, id: message.id),
    fileMessageBuilder: (
      context,
      message,
      index, {
      required isSentByMe,
      groupStatus,
    }) => _buildAttachment(message.metadata, image: false, id: message.id),
    customMessageBuilder:
        (context, message, index, {required isSentByMe, groupStatus}) =>
            _buildCustom(
              context,
              message,
              index,
              isSentByMe: isSentByMe,
              groupStatus: groupStatus,
              onAnswerApproval: onAnswerApproval,
              onAnswerClarify: onAnswerClarify,
              onSkipUnsupported: onSkipUnsupported,
              onAnswerVault: onAnswerVault,
              screenPreview: screenPreview,
              onShowAgentDetails: onShowAgentDetails,
              onPartChoose: onPartChoose,
              onOpenLink: onOpenLink,
              partReceipts: partReceipts,
              toolCallExpansion: toolCallExpansion,
              toolProgress: toolProgress,
            ),
    chatMessageBuilder:
        (
          context,
          message,
          index,
          animation,
          child, {
          isRemoved,
          required isSentByMe,
          groupStatus,
        }) {
          final bubble = ChatMessage(
            message: message,
            index: index,
            animation: animation,
            isRemoved: isRemoved,
            groupStatus: groupStatus,
            horizontalPadding: kChatGutter,
            verticalPadding: kChatTurnGap,
            verticalGroupedPadding: kChatItemGap,
            child: _withReactions(
              child,
              message.metadata,
              reactionsFor,
              onReactionDetails,
            ),
          );
          // A row that is animating out keeps an index the list no longer
          // has, and a label it leaves behind would float over the next turn.
          final label = isRemoved == true
              ? null
              : _daySeparatorLabel(
                  context,
                  message,
                  index,
                  transcriptController,
                );
          if (label == null) return bubble;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: kChatGutter),
                child: ChatDaySeparator(label: label),
              ),
              bubble,
            ],
          );
        },
    emptyChatListBuilder: (context) => WelcomeView(
      greetingName: greetingName,
      assistantName: assistantName,
      prompts: assistantName == null
          ? starterPrompts ?? kGenericStarterPrompts
          : const [],
      onPick: onPickPrompt,
      card: welcomeCard,
      bottomPadding:
          context.watch<ComposerHeightNotifier>().height +
          MediaQuery.paddingOf(context).bottom,
    ),
  );
}

Widget _withReactions(
  Widget child,
  Map<String, dynamic>? metadata,
  List<ReportedReaction>? Function(DurableReactionRow row)? reactionsFor,
  VoidCallback? onDetails,
) {
  final row = metadata?[kMetaCanonicalRow];
  final reactions = row is DurableReactionRow ? reactionsFor?.call(row) : null;
  if (reactions == null || reactions.isEmpty) return child;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      child,
      Material(
        type: MaterialType.transparency,
        child: MessageReactionCard(reactions: reactions, onDetails: onDetails),
      ),
    ],
  );
}

/// The label of the separator above [message], when it opens a new local day.
///
/// The message before it comes from the live flyer list, because the list
/// holds the order the reader sees. Null above the first message, for a row
/// with no timestamp, and wherever there is no controller to ask (a widget
/// built alone).
String? _daySeparatorLabel(
  BuildContext context,
  Message message,
  int index,
  ChatController? controller,
) {
  final at = message.createdAt;
  if (at == null || controller == null) return null;
  final messages = controller.messages;
  Message? previous;
  if (index > 0 &&
      index < messages.length &&
      messages[index].id == message.id) {
    previous = messages[index - 1];
  } else {
    final atIndex = messages.indexWhere((m) => m.id == message.id);
    if (atIndex > 0) previous = messages[atIndex - 1];
  }
  if (previous == null || !startsNewLocalDay(at, previous.createdAt)) {
    return null;
  }
  return daySeparatorLabel(context.l10n, at);
}

Widget _buildText(
  BuildContext context,
  TextMessage message,
  int index, {
  required bool isSentByMe,
  MessageGroupStatus? groupStatus,
  ValueListenable<String?>? latestReplyId,
  ValueListenable<TurnActionStatus>? turnActionStatus,
  VoidCallback? onRetry,
  VoidCallback? onEdit,
  PromptEditPlan? Function(String messageId)? promptEditPlan,
  void Function(String messageId, PromptEditPlan plan)? onEditPrompt,
  String? lastPromptId,
  ValueChanged<String>? onBranch,
  void Function(String url, String title)? onLinkTap,
  VoidCallback? onCheckProviders,
  bool showSources = true,
  bool showArtifacts = true,
  ValueChanged<String>? onQuote,
}) {
  final scheme = Theme.of(context).colorScheme;
  final error = message.metadata?[kMetaError] as String?;
  final loss = message.metadata?[kMetaLoss] as String?;
  final failure = message.metadata?[kMetaFailure] as String?;
  final style = TextStyle(
    color: scheme.onSurface,
    fontSize: messageFontSizeFor(Theme.of(context).platform),
    height: 1.5,
  );
  final textMessage = ChatTextMessage(
    message: message,
    linksDecoration: TextDecoration.underline,
    onLinkTap: onLinkTap,
    textStyle: style,
    backgroundColor: isSentByMe
        ? scheme.surfaceContainerHighest.withValues(alpha: 0.6)
        : Colors.transparent,
    borderRadius: BorderRadius.circular(isSentByMe ? kHermesRadius : 0),
    padding: isSentByMe
        ? const EdgeInsets.symmetric(horizontal: 16, vertical: 12)
        : EdgeInsets.zero,
    artifacts: showArtifacts && !isSentByMe,
  );
  final bubble = isSentByMe
      ? MenuSelectionArea(child: textMessage)
      : QuotableSelection(onQuote: onQuote, child: textMessage);
  // The grip drags the text out where drag-out exists; a reply that is still
  // streaming has no final text to hand out yet.
  final streaming = message.metadata?[kMetaStreaming] == true;
  final draggable = MessageDragGrip(
    text: message.text,
    enabled: !streaming,
    child: bubble,
  );
  final finishedAt = message.metadata?[kMetaFinishedAt] as DateTime?;
  final time = finishedAt ?? message.createdAt;
  final duration = replyTook(message.createdAt, finishedAt);
  // A prompt Hermes counts as a turn offers Edit; a command line, a note or a
  // steer does not. The action is shown only when the controller says it can
  // be taken back now, and never on the last prompt: the latest reply's own
  // action bar already edits that one.
  final prompt =
      isSentByMe &&
      message.metadata?[kMetaPrompt] == true &&
      message.id != lastPromptId;
  final plan = prompt ? promptEditPlan?.call(message.id) : null;
  final editPrompt = onEditPrompt;
  final withPromptActions = prompt
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            draggable,
            PromptActions(
              onEdit: plan == null || editPrompt == null
                  ? null
                  : () => editPrompt(message.id, plan),
            ),
          ],
        )
      : draggable;
  if (isSentByMe) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        withPromptActions,
        if (time != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: ChatMessageTime(time: time, textAlign: TextAlign.end),
          ),
      ],
    );
  }
  if (streaming) return withPromptActions;

  Widget actions(bool latest, TurnActionStatus status) => ReadAloudActions(
    messageId: message.id,
    text: message.text,
    builder: (readAloud, onReadAloud) => MessageActions(
      text: message.text,
      time: time,
      duration: duration,
      showCopy: message.text.isNotEmpty,
      stopped: message.metadata?[kMetaStopped] == true,
      regenerated: message.metadata?[kMetaRegenerated] == true,
      onRetry: latest ? onRetry : null,
      onEdit: latest ? onEdit : null,
      onBranch: onBranch == null ? null : () => onBranch(message.id),
      status: status,
      heldAnnounceKey:
          '${message.id}#${message.createdAt?.microsecondsSinceEpoch}#held',
      readAloud: readAloud,
      onReadAloud: onReadAloud,
    ),
  );
  Widget below(bool latest) => !latest || turnActionStatus == null
      ? actions(latest, TurnActionStatus.idle)
      : ValueListenableBuilder<TurnActionStatus>(
          valueListenable: turnActionStatus,
          builder: (_, status, _) => actions(true, status),
        );
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (message.text.isNotEmpty) draggable,
      if (loss != null)
        ReplyInterruptedNote(
          unconfirmed: loss == ReplyLoss.unconfirmed.name,
          text: switch (loss) {
            'restarted' => context.l10n.chatReplyInterruptedRestarted,
            'unconfirmed' => context.l10n.chatReplyUnconfirmed,
            _ => context.l10n.chatReplyInterruptedGone,
          },
          // The id repeats after a sign-out resets the counter; the creation
          // time does not.
          announceKey:
              '${message.id}#${message.createdAt?.microsecondsSinceEpoch}#$loss',
        )
      else if (failure != null)
        ReplyErrorNote(switch (failure) {
          kFailureMayStillRun => context.l10n.chatReplyFailedMayStillRun,
          'profileUnavailable' =>
            context.l10n.chatReplyFailedProfileUnavailable,
          _ => context.l10n.chatReplyFailedGeneric,
        })
      else if (error != null)
        if (onCheckProviders != null && isProviderReplyError(error))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: ProviderReplyFailure(
              message: error,
              onCheckProviders: onCheckProviders,
            ),
          )
        else
          ReplyErrorNote(error),
      if (showSources)
        if (message.metadata?[kMetaSources] case final List<TurnSource> sources)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: ReplySources(sources: sources),
          ),
      if (latestReplyId == null)
        below(false)
      else
        ValueListenableBuilder<String?>(
          valueListenable: latestReplyId,
          builder: (_, latest, _) => below(latest == message.id),
        ),
    ],
  );
}

Widget _buildAttachment(
  Map<String, dynamic>? metadata, {
  required bool image,
  required String id,
}) {
  final attachment = metadata?[kMetaAttachment];
  if (attachment is! ChatAttachment) return const SizedBox.shrink();
  return DraggableAttachment(
    attachment: attachment,
    child: image
        ? AttachmentThumbnail(attachment: attachment)
        : attachment.isAudio
        ? VoiceMessageAttachment(
            attachment: attachment,
            messageId: id,
            transcript: metadata?[kMetaVoiceTranscript] as String?,
          )
        : AttachmentCard(attachment: attachment),
  );
}

Widget _buildCustom(
  BuildContext context,
  CustomMessage message,
  int index, {
  required bool isSentByMe,
  MessageGroupStatus? groupStatus,
  Future<void> Function(String requestId, String choice)? onAnswerApproval,
  Future<void> Function(String requestId, Map<String, List<String>> answers)?
  onAnswerClarify,
  Future<void> Function(String requestId, UnsupportedKind kind)?
  onSkipUnsupported,
  Future<void> Function(
    String requestId,
    VaultKind kind, {
    String identifier,
    String password,
    String code,
  })?
  onAnswerVault,
  ScreenPreviewBuilder? screenPreview,
  ValueChanged<String>? onShowAgentDetails,
  ChatPartSend? onPartChoose,
  ValueChanged<Uri>? onOpenLink,
  ChatPartReceipts? partReceipts,
  ToolCallExpansionStore? toolCallExpansion,
  ToolProgressStore? toolProgress,
}) {
  final metadata = message.metadata;
  switch (metadata?[kMetaKind]) {
    case kKindToolGroup:
      return ToolCallGroup(
        calls: metadata![kMetaToolCalls] as List<ToolCall>,
        approvals:
            metadata[kMetaToolApprovals] as Map<int, ApprovalRequest>? ??
            const {},
        onAnswerApproval: onAnswerApproval,
        expansion: toolCallExpansion,
        expansionScope: message.id,
        toolProgress: toolProgress,
        onPartChoose: isSentByMe ? null : onPartChoose,
        onOpenLink: onOpenLink,
        partReceipts: partReceipts,
        showParts: !isSentByMe,
        preview: switch (metadata[kMetaScreenPreview]) {
          final ScreenPreviewRun run => screenPreview?.call(run),
          _ => null,
        },
      );
    case kKindSubagents:
      return SubagentGroupCard(
        subagents: metadata![kMetaSubagents] as List<Subagent>,
        onShowDetails: onShowAgentDetails,
      );
    case kKindReviewSummary:
      return ReviewSummaryNote(
        items: metadata![kMetaReviewItems] as List<String>,
      );
    case kKindOutcomeLine:
      final outcome = metadata![kMetaOutcome];
      if (outcome is! TranscriptOutcome) return const SizedBox.shrink();
      return TranscriptOutcomeLine(
        text: transcriptOutcomeText(context.l10n, outcome),
      );
    case kKindReasoning:
      return ReasoningBlock(
        text: metadata![kMetaReasoningText] as String,
        active: metadata[kMetaReasoningActive] == true,
        startedAt: metadata[kMetaThinkingStartedAt] as DateTime?,
      );
    case kKindThinking:
      return ReasoningBlock(
        text: '',
        active: true,
        startedAt: metadata![kMetaThinkingStartedAt] as DateTime,
        activity: switch (metadata[kMetaThinkingActivityKind]) {
          ReplyStatusKind.compacting => context.l10n.chatStatusCompacting,
          ReplyStatusKind.compressing => context.l10n.chatStatusCompressing,
          _ => metadata[kMetaThinkingActivity] as String,
        },
      );
    case kKindReconnecting:
      final idle = metadata![kMetaReconnectIdle] == true;
      return ReplyReconnectingNote(
        text: idle
            ? context.l10n.chatReplyReconnectIdle
            : context.l10n.chatReplyReconnecting,
        announceKey:
            '${message.id}#${metadata[kMetaReconnectEpisode]}${idle ? 'i' : ''}',
      );
    case kKindInputRequest:
      return switch (metadata![kMetaInputRequest]) {
        ApprovalRequest request => ApprovalCard(
          request: request,
          onAnswer: onAnswerApproval == null
              ? null
              : (choice) => onAnswerApproval(request.requestId, choice),
        ),
        ClarifyRequest request => ClarifyCard(
          request: request,
          onAnswer: onAnswerClarify == null
              ? null
              : (answers) => onAnswerClarify(request.requestId, answers),
        ),
        UnsupportedRequest request => UnsupportedRequestCard(
          request: request,
          onSkip: onSkipUnsupported == null
              ? null
              : () => onSkipUnsupported(request.requestId, request.kind),
        ),
        VaultRequest request => VaultRequestCard(
          request: request,
          onAnswer: onAnswerVault == null
              ? null
              : (identifier, password, code) => onAnswerVault(
                  request.requestId,
                  request.kind,
                  identifier: identifier,
                  password: password,
                  code: code,
                ),
          onSkip: onAnswerVault == null
              ? null
              : () => onAnswerVault(request.requestId, request.kind),
        ),
        _ => const SizedBox.shrink(),
      };
    default:
      return const SizedBox.shrink();
  }
}
