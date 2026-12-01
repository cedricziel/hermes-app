import '../../files/widgets/safe_path_text.dart' show wellFormedText;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../widgets/disclosure_tile.dart';
import '../moa_progress_state.dart';

class MoaProgressCard extends StatelessWidget {
  const MoaProgressCard({
    super.key,
    required this.progress,
    this.initiallyOpen = false,
    this.onDetails,
  });
  final MoaProgress progress;
  final bool initiallyOpen;
  final VoidCallback? onDetails;
  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final phase = progress.aggregating
        ? l10n.chatWidgetsMoaPhaseAggregating
        : progress.phase ?? l10n.chatWidgetsMoaPhaseAdvisors;
    final done = progress.done, total = progress.total;
    final counts = done != null && total != null && done >= 0 && total >= done;
    final fraction =
        done != null && total != null && done >= 0 && total > 0 && done <= total
        ? done / total
        : null;
    return DisclosureTile(
      dense: true,
      initiallyExpanded: initiallyOpen,
      onExpansionChanged: (expanded) {
        if (expanded) onDetails?.call();
      },
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.chatWidgetsMoaProgressTitle(
              progress.live ? phase : l10n.chatWidgetsMoaFinished,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (counts) Text(l10n.chatWidgetsMoaReferences(done, total)),
          if (progress.aggregator case final aggregator?)
            Text(
              l10n.chatWidgetsMoaAggregator(aggregator),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          if (progress.live && fraction != null)
            LinearProgressIndicator(value: fraction),
        ],
      ),
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!progress.referencesAvailable)
                Text(l10n.chatWidgetsMoaReferencesUnavailable)
              else if (progress.references.isEmpty)
                Text(l10n.chatWidgetsMoaNoReferences),
              if (progress.referencesAvailable)
                for (final reference in progress.references)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          wellFormedText(
                            reference.label.isEmpty
                                ? l10n.chatWidgetsMoaAdvisorReference
                                : reference.label,
                          ),
                        ),
                        const SizedBox(height: 4),
                        SelectableText(wellFormedText(reference.text)),
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }
}
