import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';

import '../../widgets/disclosure_tile.dart';
import 'side_result_state.dart';

class SideResultCard extends StatelessWidget {
  const SideResultCard({
    super.key,
    required this.result,
    this.initiallyOpen = false,
    this.onDetails,
  });
  final SideResult? result;
  final bool initiallyOpen;
  final VoidCallback? onDetails;
  @override
  Widget build(BuildContext context) {
    final value = result;
    if (value == null) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Text(context.l10n.chatSideResultsUnavailable),
      );
    }
    return DisclosureTile(
      dense: true,
      initiallyExpanded: initiallyOpen,
      onExpansionChanged: (open) {
        if (open) onDetails?.call();
      },
      title: Text(
        value.kind == SideResultKind.background
            ? context.l10n.chatSideResultsBackgroundTitle
            : context.l10n.chatSideResultsQuestionTitle,
      ),
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 240),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (value.question case final question?)
                    Text(context.l10n.chatSideResultsQuestion(question)),
                  SelectableText(
                    value.text.isEmpty
                        ? context.l10n.chatSideResultsNoText
                        : value.text,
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
