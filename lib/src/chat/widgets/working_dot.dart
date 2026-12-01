import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';

/// The sidebar's mark for a thread a turn is running in: a small spinner,
/// announced to screen readers as Working.
class WorkingDot extends StatelessWidget {
  const WorkingDot({super.key, this.size = 10});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: context.l10n.chatWidgetsWorking,
      child: SizedBox(
        width: size,
        height: size,
        child: CircularProgressIndicator.adaptive(
          strokeWidth: 2,
          valueColor: AlwaysStoppedAnimation(
            Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    );
  }
}
