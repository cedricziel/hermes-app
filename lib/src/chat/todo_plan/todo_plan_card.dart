import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';

import '../../widgets/disclosure_tile.dart';
import 'todo_plan_state.dart';

class TodoPlanCard extends StatelessWidget {
  const TodoPlanCard({
    super.key,
    required this.state,
    this.initiallyOpen = false,
  });
  final TodoPlanState state;
  final bool initiallyOpen;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state,
    builder: (context, _) {
      final snapshot = state.hasPlan ? state.snapshot! : null;
      if (snapshot == null) return const SizedBox.shrink();
      final completed = snapshot.completedCount;
      final l10n = context.l10n;
      final title = completed == null
          ? l10n.chatTodoPlanPartial
          : l10n.chatTodoPlanCompleted(completed, snapshot.entries.length);
      return DisclosureTile(
        initiallyExpanded: initiallyOpen,
        dense: true,
        onExpansionChanged: (open) {
          if (open) state.detailsOpened();
        },
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 240),
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final entry in snapshot.entries)
                      if (entry == null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(l10n.chatTodoPlanDetailsUnavailable),
                        )
                      else
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            entry.parent == null ? 0 : 12,
                            0,
                            0,
                            12,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(switch (entry.status) {
                                TodoStatus.pending =>
                                  l10n.chatTodoPlanStatusPending,
                                TodoStatus.inProgress =>
                                  l10n.chatTodoPlanStatusInProgress,
                                TodoStatus.completed =>
                                  l10n.chatTodoPlanStatusCompleted,
                                TodoStatus.cancelled =>
                                  l10n.chatTodoPlanStatusCancelled,
                              }, style: Theme.of(context).textTheme.labelSmall),
                              SelectableText(entry.content),
                            ],
                          ),
                        ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}
