import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../files/widgets/safe_path_text.dart' show wellFormedText;
import '../../theme/hermes_theme.dart';
import '../../widgets/busy_bar.dart';
import '../tool_progress.dart';

/// What a running tool call reported about itself, drawn under its card's
/// header: the server's percentage on a thin bar and, when the server stated
/// one, its own status line.
///
/// A report without a percentage draws no bar and no number, only its line:
/// the app never derives a share from `progress` and `total`. A report with
/// neither draws nothing. It is not a live region, so a frame every 500 ms
/// does not interrupt a screen reader.
class ToolCallProgress extends StatelessWidget {
  const ToolCallProgress({super.key, required this.progress});

  final ToolProgress progress;

  @override
  Widget build(BuildContext context) {
    // The mapper clamps a server's percentage; a report built elsewhere still
    // cannot draw past the bar or print more than 100.
    final percent = progress.percent?.clamp(0, 100);
    final message = progress.message;
    if (percent == null && message == null) return const SizedBox.shrink();
    final style = Theme.of(context).textTheme.labelSmall!
        .copyWith(color: context.hermesColors.subtleText);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (percent != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: ExcludeSemantics(
              child: BusyBar(
                value: percent / 100,
                minHeight: 2,
                // A light track: the theme's default one is nearly as dark as
                // the fill, which read as a divider rather than a bar.
                backgroundColor: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
          ),
        if (percent != null || message != null)
          Padding(
            // The tile already insets its title by the header's 10; this only
            // sets the line's own rhythm.
            padding: const EdgeInsets.only(top: 6, bottom: 6),
            child: Row(
              children: [
                if (percent != null)
                  Text(
                    context.l10n.chatWidgetsToolProgressPercent(percent),
                    style: style.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                if (percent != null && message != null)
                  const SizedBox(width: 8),
                if (message != null)
                  Expanded(
                    child: Text(
                      wellFormedText(message),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
