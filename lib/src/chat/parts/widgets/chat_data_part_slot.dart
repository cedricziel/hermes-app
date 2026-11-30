import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../telemetry/breadcrumbs.dart';
import '../../chat_models.dart';
import '../chat_data_part.dart';
import '../chat_data_part_ingress.dart';
import '../chat_part_receipts.dart';
import '../chat_part_registry.dart';

/// Draws the structured part a tool call's result carries, under the call.
///
/// A call without a `ui` object draws nothing and records nothing; a malformed
/// one records `invalid` and draws nothing, so the tool card keeps its generic
/// body. A part no view can draw falls back to [ChatDataPartEmptyView]. The
/// breadcrumb carries the part type and the outcome only, once per call.
class ChatDataPartSlot extends StatefulWidget {
  const ChatDataPartSlot({
    super.key,
    required this.call,
    this.onChoose,
    this.onOpenLink,
    this.receiptKey = '',
    this.receipts,
  });

  final ToolCall call;

  /// Sends a chosen option as a normal message; null disables the choices.
  final ChatPartSend? onChoose;

  /// Opens a safe web address from a part; null leaves links inert.
  final ValueChanged<Uri>? onOpenLink;

  /// The key of this call inside [receipts]: the message and the call.
  final String receiptKey;

  /// What was already chosen from this call's options part.
  final ChatPartReceipts? receipts;

  @override
  State<ChatDataPartSlot> createState() => _ChatDataPartSlotState();
}

class _ChatDataPartSlotState extends State<ChatDataPartSlot> {
  Widget? _view;
  ChatDataPartResolution _resolution = const ChatDataPartResolution();
  ChatDataPartOutcome? _outcome;
  Object? _resolvedCall;
  String? _resolvedReceipt;
  ChatPartSend? _resolvedChoose;
  ValueChanged<Uri>? _resolvedOpen;
  ChatDataPartOutcome? _recordedOutcome;
  var _resolved = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(ChatDataPartSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    _resolve();
  }

  void _resolve() {
    final call = widget.call;
    final receipt = widget.receipts?.choiceFor(widget.receiptKey);
    if (_resolved &&
        identical(_resolvedCall, call) &&
        _resolvedReceipt == receipt &&
        _resolvedChoose == widget.onChoose &&
        _resolvedOpen == widget.onOpenLink) {
      return;
    }
    _resolved = true;
    _resolvedCall = call;
    _resolvedReceipt = receipt;
    _resolvedChoose = widget.onChoose;
    _resolvedOpen = widget.onOpenLink;
    final resolution = resolveChatDataPart(call);
    _resolution = resolution;
    final part = resolution.part;
    if (part == null) {
      _view = null;
      _outcome = resolution.outcome;
    } else {
      final callKey = widget.receiptKey.isNotEmpty
          ? widget.receiptKey
          : (call.id.isNotEmpty ? call.id : 'part');
      final render = standardChatPartRegistry(
        onSend: widget.onChoose,
        onOpenLink: widget.onOpenLink,
        chosenLabel: receipt,
        onChosen: (label) => widget.receipts?.record(widget.receiptKey, label),
        // Keyed by the call, so a re-resolved part (the send path is dropped
        // while the prompt goes out) updates the options state instead of
        // replacing it and losing the choice in flight.
        optionsKey: ValueKey('chat-data-part-options-$callKey'),
      ).build(part);
      _view = render.view;
      _outcome = render.view == null || render.fallback
          ? ChatDataPartOutcome.fallback
          : ChatDataPartOutcome.rendered;
    }
    _record();
  }

  void _record() {
    final outcome = _outcome;
    if (outcome == null) return;
    if (_recordedOutcome == outcome) return;
    _recordedOutcome = outcome;
    _crumbs()('chat.part.rendered', {
      'type': _resolution.type,
      'outcome': outcome.name,
    });
  }

  Breadcrumbs _crumbs() {
    try {
      return context.read<Breadcrumbs>();
    } on ProviderNotFoundException {
      return Breadcrumbs.none;
    }
  }

  @override
  Widget build(BuildContext context) {
    final view = _view;
    return view == null
        ? const SizedBox.shrink()
        : Padding(padding: const EdgeInsets.only(top: 6), child: view);
  }
}
