import 'package:material_ui/material_ui.dart';

/// Puts [prompt] into [draft] at its selection, separated from text already
/// there by a blank line, and never removes text. An empty draft becomes the
/// prompt. The caret ends after what was inserted.
///
/// A selection is replaced, as typing would: the prompt goes where the user
/// pointed. A draft that already ends in a blank line gets no extra one.
TextEditingValue insertPrompt(TextEditingValue draft, String prompt) {
  final text = draft.text;
  final inserted = prompt.trim();
  if (inserted.isEmpty) return draft;
  if (text.trim().isEmpty) {
    return TextEditingValue(
      text: inserted,
      selection: TextSelection.collapsed(offset: inserted.length),
    );
  }
  final selection = _selectionWithin(draft);
  final before = text.substring(0, selection.start);
  final after = text.substring(selection.end);
  final head = before.isEmpty
      ? ''
      : before.endsWith('\n\n')
      ? ''
      : before.endsWith('\n')
      ? '\n'
      : '\n\n';
  final tail = after.isEmpty
      ? ''
      : after.startsWith('\n\n')
      ? ''
      : after.startsWith('\n')
      ? '\n'
      : '\n\n';
  final joined = '$before$head$inserted$tail$after';
  final caret = before.length + head.length + inserted.length;
  return TextEditingValue(
    text: joined,
    selection: TextSelection.collapsed(offset: caret),
  );
}

TextSelection _selectionWithin(TextEditingValue draft) {
  final selection = draft.selection;
  if (selection.isValid && !selection.isCollapsed) {
    final start = selection.start.clamp(0, draft.text.length);
    final end = selection.end.clamp(0, draft.text.length);
    return TextSelection(baseOffset: start, extentOffset: end);
  }
  final offset = selection.isValid
      ? selection.extentOffset.clamp(0, draft.text.length)
      : draft.text.length;
  return TextSelection.collapsed(offset: offset);
}
