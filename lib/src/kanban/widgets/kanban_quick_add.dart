import 'package:material_ui/material_ui.dart';

import '../../theme/app_icons.dart';
import '../../theme/hermes_theme.dart';

/// The one-line add row after a column's cards: type a title, press Enter,
/// and the card is created in that column. The text stays when the action
/// fails, so it can be retried; it clears when the card exists.
class KanbanQuickAdd extends StatefulWidget {
  const KanbanQuickAdd({super.key, required this.hint, required this.onSubmit});

  /// The field's placeholder and accessibility name.
  final String hint;

  /// Creates the card; answers whether it went through.
  final Future<bool> Function(String title) onSubmit;

  @override
  State<KanbanQuickAdd> createState() => _KanbanQuickAddState();
}

class _KanbanQuickAddState extends State<KanbanQuickAdd> {
  final _title = TextEditingController();
  final _focus = FocusNode();
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _title.text.trim();
    if (title.isEmpty || _busy) return;
    setState(() => _busy = true);
    final ok = await widget.onSubmit(title);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      _title.clear();
      // Adding several cards in a row should not need a tap between each.
      _focus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: TextField(
        controller: _title,
        focusNode: _focus,
        enabled: !_busy,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: scheme.surfaceContainerHighest,
          hintText: widget.hint,
          prefixIcon: const AppIcon(AppIcons.add, size: 18),
          prefixIconConstraints: const BoxConstraints(minWidth: 36),
          suffixIcon: _busy
              ? const Padding(
                  padding: EdgeInsetsDirectional.only(end: 12),
                  child: SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                  ),
                )
              : null,
          suffixIconConstraints: const BoxConstraints(minWidth: 36),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(kHermesRadius),
            borderSide: BorderSide.none,
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 4,
            vertical: 8,
          ),
        ),
      ),
    );
  }
}
