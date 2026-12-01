import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';

import '../../../l10n/l10n.dart';
import '../../share/shared_item.dart';
import '../attachments/attachment_paste.dart';
import '../../bot_mode/bot_chat_context.dart';
import '../../theme/app_icons.dart';
import '../../theme/hermes_theme.dart';
import '../queued_prompt.dart';
import '../slash_command.dart';
import 'queued_prompts.dart';
import 'composer_status_line.dart';
import 'composer_stop_button.dart';
import 'chat_suggestions.dart';
import '../../widgets/named_icon_button.dart';
import '../../voice/dictation_controller.dart';
import '../../voice/dictation_view.dart';
import '../../voice/widgets/voice_recording_controls.dart';
import '../../voice/voice_recording_view.dart';
import '../../voice/widgets/dictation_notice.dart';
import '../../voice/widgets/voice_waveform.dart';
import '../../voice/dictation_settings.dart';

/// The composer's text field, for finding it among other fields.
const chatComposerFieldKey = Key('chat-composer-field');

/// The whole composer card, for what has to float above it (a snack bar).
const chatComposerKey = Key('chat-composer');

/// The platforms whose window can lose the focus while the app stays open.
const _desktopPlatforms = {
  TargetPlatform.macOS,
  TargetPlatform.windows,
  TargetPlatform.linux,
};

/// Opens the platform text input for the field of [node] while it has the
/// focus.
///
/// A rebuilt [EditableText] (a chat opened after launch, the app coming back
/// from another window) leaves the old input connection behind: the field
/// keeps the focus but nothing typed reaches it until it is clicked again.
/// [EditableTextState.requestKeyboard] opens a fresh connection for it.
void reopenComposerInput(FocusNode node) {
  if (!node.hasFocus) return;
  final field = node.context?.findAncestorStateOfType<EditableTextState>();
  field?.requestKeyboard();
}

/// The chat composer: a card with the text field on top and, below it,
/// attach, [modelPill], and send. Stop sits beside the field; the queue is
/// collapsed inside the card. [attachments] are listed above it.
///
/// [attachments] count as sendable content on their own, so a blank field
/// then sends an empty text through [onSend], which the caller pairs with its
/// pending attachments. The composer never clears [controller]: the caller
/// does once it accepts the send, so a refused send keeps the text. While
/// [replying] a send is queued, so the hint says so. While [sendHeld] (a full
/// restore is settling) Send and Enter do nothing and a line above says why;
/// typing goes on. [draftHandedBack] shows the line that says the last message
/// was put back into the field. Enter sends and Shift+Enter breaks the line.
class ChatComposer extends StatefulWidget {
  const ChatComposer({
    super.key,
    required this.controller,
    this.focusNode,
    required this.onSend,
    required this.onRemoveAttachment,
    this.onAttach,
    this.onOpenPromptLibrary,
    this.attachments = const [],
    this.replying = false,
    this.onStop,
    this.queued = const [],
    this.onRemoveQueued,
    this.onSendQueued,
    this.modelPill,
    this.slashCommands = const [],
    this.commandRunning = false,
    this.queueView,
    this.botContext,
    this.dictation,
    this.recording,
    this.sendHeld = false,
    this.draftHandedBack = false,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String> onSend;
  final VoidCallback? onAttach;

  /// Opens the prompt library; without it there is no such button.
  final VoidCallback? onOpenPromptLibrary;
  final List<SharedFile> attachments;
  final ValueChanged<SharedFile> onRemoveAttachment;
  final bool replying;
  final Future<void> Function()? onStop;
  final List<QueuedPrompt> queued;
  final ValueChanged<QueuedPrompt>? onRemoveQueued;
  final VoidCallback? onSendQueued;
  final Widget? modelPill;
  final List<SlashCommand> slashCommands;
  final bool commandRunning;
  final Widget? queueView;
  final BotChatContext? botContext;

  /// Dictation into the draft; without it there is no microphone button.
  final DictationView? dictation;

  /// Hold Send to attach audio without transcribing or sending it.
  final VoiceRecordingView? recording;

  /// A full restore is settling: nothing is sent until it ends.
  final bool sendHeld;

  /// The last message was just put back into the field by a restore.
  final bool draftHandedBack;

  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<ChatComposer>
    with WidgetsBindingObserver {
  late final _focusNode = widget.focusNode ?? FocusNode();
  late final KeyEventResult Function(FocusNode, KeyEvent) _keyHandler = _onKey;
  int _selectedSlash = 0;
  bool _dismissSlash = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_onTextChanged);
    _focusNode.onKeyEvent = _keyHandler;
    // A composer built with a field that already has the focus (a chat
    // opened after launch) gets a new EditableText and must open its own
    // input connection; the old one went with the widget it replaced.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) reopenComposerInput(_focusNode);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The engine drops the platform text input while the app is away; the
    // field that still has the focus takes it again on return. A phone hides
    // its keyboard on purpose and keeps the focus, so only a desktop window
    // takes it back.
    if (state != AppLifecycleState.resumed) return;
    if (!_desktopPlatforms.contains(defaultTargetPlatform)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) reopenComposerInput(_focusNode);
    });
  }

  @override
  void didUpdateWidget(ChatComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
    }
  }

  void _onTextChanged() {
    _selectedSlash = 0;
    _dismissSlash = false;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onTextChanged);
    if (widget.focusNode == null) {
      _focusNode.dispose();
    } else if (identical(_focusNode.onKeyEvent, _keyHandler)) {
      _focusNode.onKeyEvent = null;
    }
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent && _suggestions.isNotEmpty) {
      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        setState(
          () => _selectedSlash = (_selectedSlash + 1) % _suggestions.length,
        );
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        setState(
          () => _selectedSlash =
              (_selectedSlash - 1 + _suggestions.length) % _suggestions.length,
        );
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.escape) {
        setState(() => _dismissSlash = true);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.tab) {
        _chooseSlash(_suggestions[_selectedSlash % _suggestions.length]);
        return KeyEventResult.handled;
      }
    }
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.enter &&
        !HardwareKeyboard.instance.isShiftPressed) {
      if (_suggestions.isNotEmpty &&
          widget.controller.text.trim() !=
              _suggestions[_selectedSlash % _suggestions.length].name) {
        _chooseSlash(_suggestions[_selectedSlash % _suggestions.length]);
        return KeyEventResult.handled;
      }
      if (_dictating) {
        if (!widget.commandRunning && !widget.sendHeld) {
          widget.dictation!.onSend?.call();
        }
      } else {
        _send();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  bool get _dictating => widget.dictation?.active == true;

  List<SlashCommand> get _suggestions {
    final text = widget.controller.text;
    // The field holds dictated words, which pick no command.
    if (_dictating ||
        _dismissSlash ||
        !text.startsWith('/') ||
        text.contains(RegExp(r'\s'))) {
      return const [];
    }
    return widget.slashCommands
        .where(
          (command) =>
              command.name.toLowerCase().startsWith(text.toLowerCase()),
        )
        .take(8)
        .toList();
  }

  void _chooseSlash(SlashCommand command) {
    widget.controller.value = TextEditingValue(
      text: '${command.name} ',
      selection: TextSelection.collapsed(offset: command.name.length + 1),
    );
    _focusNode.requestFocus();
  }

  List<BotMention> get _mentions => _dictating
      ? const []
      : widget.botContext?.suggestions(
              widget.controller.text,
              widget.controller.selection.baseOffset < 0
                  ? widget.controller.text.length
                  : widget.controller.selection.baseOffset,
            ) ??
            const [];

  void _chooseMention(BotMention mention) {
    final replacement = '@${mention.handle} ';
    widget.controller.value = TextEditingValue(
      text: widget.controller.text.replaceRange(
        mention.start,
        mention.end,
        replacement,
      ),
      selection: TextSelection.collapsed(
        offset: mention.start + replacement.length,
      ),
    );
    _focusNode.requestFocus();
  }

  bool get _canSend =>
      !widget.commandRunning &&
      !widget.sendHeld &&
      widget.dictation?.active != true &&
      widget.recording?.active != true &&
      (widget.controller.text.trim().isNotEmpty ||
          widget.attachments.isNotEmpty);

  void _send() {
    if (_canSend) widget.onSend(widget.controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final subtle = context.hermesColors.subtleText;
    final onStop = widget.onStop;
    final onRemoveQueued = widget.onRemoveQueued;
    final modelPill = widget.modelPill;
    final dictation = widget.dictation;
    final dictating = dictation != null && dictation.active;
    final recording = widget.recording;
    final recordingActive = recording?.active == true;
    // The round buttons beside the field, as in the Claude app.
    final tonal = IconButton.styleFrom(
      backgroundColor: scheme.onSurface.withValues(alpha: 0.06),
    );
    final paste = AttachmentPaste.maybeOf(context);
    return Column(
      key: chatComposerKey,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_mentions.isNotEmpty)
          ChatSuggestions(
            header: context.l10n.chatComposerMentionHeader,
            maxHeight: 180,
            items: [
              for (final mention in _mentions)
                ChatSuggestion('@${mention.handle}', mention.title),
            ],
            onChoose: (index) => _chooseMention(_mentions[index]),
          ),
        if (_mentions.isNotEmpty) const SizedBox(height: 8),
        if (_suggestions.isNotEmpty)
          ChatSuggestions(
            selectedIndex: _selectedSlash % _suggestions.length,
            items: [
              for (final command in _suggestions)
                ChatSuggestion(command.name, command.description),
            ],
            onChoose: (index) => _chooseSlash(_suggestions[index]),
          ),
        if (widget.attachments.isNotEmpty)
          _AttachmentChips(
            attachments: widget.attachments,
            onRemove: widget.onRemoveAttachment,
          ),
        if (widget.sendHeld)
          ComposerStatusLine(
            key: const Key('composer-send-held'),
            text: context.l10n.chatComposerHoldRestoring,
            busy: true,
          )
        else if (widget.draftHandedBack)
          ComposerStatusLine(
            key: const Key('composer-handed-back'),
            text: context.l10n.chatComposerHoldHandedBack,
            icon: AppIcons.undo,
          ),
        if (dictation != null && DictationNotice.shows(dictation.phase))
          DictationNotice(
            phase: dictation.phase,
            onDismiss: dictation.onDismiss,
            onRetry: dictation.canRetry ? dictation.onRetry : null,
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(kHermesRadius + 6),
              border: Border.all(color: scheme.outline),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.queueView != null) widget.queueView!,
                  if (widget.queueView == null &&
                      widget.queued.isNotEmpty &&
                      onRemoveQueued != null)
                    QueuedPrompts(
                      prompts: widget.queued,
                      onRemove: onRemoveQueued,
                      onSendNow: widget.onSendQueued,
                    ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          key: chatComposerFieldKey,
                          controller: widget.controller,
                          focusNode: _focusNode,
                          // The recognized words go in while dictating.
                          readOnly: dictating || recordingActive,
                          minLines: 1,
                          maxLines: 8,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.newline,
                          contextMenuBuilder:
                              paste?.contextMenu ?? _platformMenu,
                          contentInsertionConfiguration:
                              paste?.contentInsertion,
                          decoration: InputDecoration(
                            hintText: widget.replying
                                ? context.l10n.chatComposerQueueHint
                                : widget.botContext == null
                                ? context.l10n.chatComposerHint
                                : context.l10n.chatComposerBotHint(
                                    widget.botContext!.title,
                                  ),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            contentPadding: const EdgeInsets.fromLTRB(
                              10,
                              8,
                              10,
                              4,
                            ),
                          ),
                        ),
                      ),
                      if (onStop != null) ComposerStopButton(onStop: onStop),
                    ],
                  ),
                  Row(
                    children: [
                      if (recordingActive)
                        NamedIconButton(
                          label: context.l10n.chatComposerCancelVoiceMessage,
                          icon: AppIcons.close,
                          color: subtle,
                          style: tonal,
                          onPressed: recording!.onCancel,
                        )
                      else if (dictating)
                        NamedIconButton(
                          label: context.l10n.chatComposerCancelVoiceInput,
                          icon: AppIcons.close,
                          color: subtle,
                          style: tonal,
                          onPressed: dictation.onCancel,
                        )
                      else if (widget.onAttach case final onAttach?)
                        NamedIconButton(
                          label: context.l10n.chatComposerAddAttachment,
                          icon: AppIcons.add,
                          color: subtle,
                          style: tonal,
                          onPressed: onAttach,
                        ),
                      if (!recordingActive && !dictating)
                        if (widget.onOpenPromptLibrary
                            case final openPromptLibrary?)
                          NamedIconButton(
                            key: const Key('composer-prompt-library'),
                            label: context.l10n.chatPromptLibraryOpen,
                            icon: AppIcons.memory,
                            color: subtle,
                            style: tonal,
                            onPressed: openPromptLibrary,
                          ),
                      Expanded(
                        child: recordingActive
                            ? VoiceRecordingStatus(recording: recording!)
                            : dictating
                            ? VoiceWaveform(
                                levels: dictation.levels,
                                elapsed: dictation.elapsed,
                                settling:
                                    dictation.phase == DictationPhase.settling,
                                onDevice:
                                    dictation.engine == DictationEngine.device,
                              )
                            : Align(
                                alignment: Alignment.centerLeft,
                                child: modelPill,
                              ),
                      ),
                      if (dictating) const SizedBox(width: 8),
                      if (dictation != null && !recordingActive)
                        _DictationButton(
                          dictation: dictation,
                          color: subtle,
                          style: tonal,
                        ),
                      HoldToRecordSend(
                        recording: !dictating && !widget.commandRunning
                            ? recording
                            : null,
                        onSend: dictating
                            ? (widget.commandRunning || widget.sendHeld
                                  ? null
                                  : dictation.onSend)
                            : _canSend
                            ? _send
                            : null,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// `TextField`'s own default, which a null builder would not give.
Widget _platformMenu(BuildContext context, EditableTextState state) =>
    SystemContextMenu.isSupportedByField(state)
    ? SystemContextMenu.editableText(editableTextState: state)
    : AdaptiveTextSelectionToolbar.editableText(editableTextState: state);

/// Starts dictation, or stops the recording while one runs. Hidden while the
/// transcript settles.
class _DictationButton extends StatelessWidget {
  const _DictationButton({
    required this.dictation,
    required this.color,
    required this.style,
  });

  final DictationView dictation;
  final Color color;
  final ButtonStyle style;

  @override
  Widget build(BuildContext context) => switch (dictation.phase) {
    DictationPhase.recording => NamedIconButton(
      label: context.l10n.chatComposerStopVoiceInput,
      icon: AppIcons.stopRecording,
      color: Theme.of(context).colorScheme.onSurface,
      style: style,
      onPressed: dictation.onStop,
    ),
    DictationPhase.settling => const SizedBox.shrink(),
    _ => NamedIconButton(
      label: context.l10n.chatComposerDictate,
      icon: AppIcons.mic,
      color: color,
      style: style,
      onPressed: dictation.onStart,
    ),
  };
}

class _AttachmentChips extends StatelessWidget {
  const _AttachmentChips({required this.attachments, required this.onRemove});

  final List<SharedFile> attachments;
  final ValueChanged<SharedFile> onRemove;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final file in attachments)
              InputChip(
                avatar: AppIcon(
                  file.isImage
                      ? AppIcons.image
                      : file.mimeType?.startsWith('audio/') == true
                      ? AppIcons.mic
                      : AppIcons.file,
                  size: 16,
                ),
                label: Text(file.name),
                deleteButtonTooltipMessage: context.l10n
                    .chatComposerRemoveAttachment(file.name),
                onDeleted: () => onRemove(file),
              ),
          ],
        ),
      ),
    );
  }
}
