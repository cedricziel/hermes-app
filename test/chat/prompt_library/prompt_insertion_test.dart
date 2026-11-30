import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/prompt_library/prompt_insertion.dart';

TextEditingValue draft(String text, {int? caret}) => TextEditingValue(
  text: text,
  selection: TextSelection.collapsed(offset: caret ?? text.length),
);

void main() {
  test('an empty draft becomes the prompt', () {
    final value = insertPrompt(draft(''), 'Explain this error');

    expect(value.text, 'Explain this error');
    expect(value.selection, const TextSelection.collapsed(offset: 18));
  });

  test('a whitespace-only draft is replaced, not appended to', () {
    final value = insertPrompt(draft('   '), 'Prompt');

    expect(value.text, 'Prompt');
  });

  test('appends at the end after a blank line', () {
    final value = insertPrompt(draft('First line'), 'Second prompt');

    expect(value.text, 'First line\n\nSecond prompt');
    expect(value.selection, const TextSelection.collapsed(offset: 25));
  });

  test('inserts at the cursor in the middle of the draft', () {
    final value = insertPrompt(draft('HeadTail', caret: 4), 'Prompt');

    expect(value.text, 'Head\n\nPrompt\n\nTail');
    expect(value.selection, const TextSelection.collapsed(offset: 12));
  });

  test('adds no extra blank line before text that already ends in one', () {
    final value = insertPrompt(draft('Head\n\n'), 'Prompt');

    expect(value.text, 'Head\n\nPrompt');
  });

  test('tops a single newline up to a blank line', () {
    final value = insertPrompt(draft('Head\n'), 'Prompt');

    expect(value.text, 'Head\n\nPrompt');
  });

  test('keeps the text after the cursor and separates it', () {
    final value = insertPrompt(draft('Tail', caret: 0), 'Prompt');

    expect(value.text, 'Prompt\n\nTail');
    expect(value.selection, const TextSelection.collapsed(offset: 6));
  });

  test('replaces a selection without dropping the rest', () {
    const value = TextEditingValue(
      text: 'Head OLD tail',
      selection: TextSelection(baseOffset: 5, extentOffset: 8),
    );

    final inserted = insertPrompt(value, 'New');

    expect(inserted.text, 'Head \n\nNew\n\n tail');
  });

  test('a blank prompt changes nothing', () {
    final value = draft('Kept');

    expect(insertPrompt(value, '   '), same(value));
  });

  test('trims the prompt itself', () {
    final value = insertPrompt(draft(''), '  Prompt  ');

    expect(value.text, 'Prompt');
  });
}
