import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';

import 'package:hermes_app/src/chat/widgets/chat_composer.dart';
import 'package:hermes_app/src/chat/widgets/quote_selection.dart';
import 'package:hermes_app/src/macos/menu_selection_area.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';

import '../support/test_localizations.dart';

void main() {
  group('quoteBlockFor', () {
    test('leads each line and ends with a blank line', () {
      expect(quoteBlockFor('one\ntwo'), '> one\n> two\n\n');
    });

    test('keeps the text exactly, with one line ending', () {
      expect(quoteBlockFor('a\tb  \né'), '> a\tb  \n> é\n\n');
      expect(
        quoteBlockFor(r'$notInterpolated {x}'),
        '> \$notInterpolated {x}\n\n',
      );
      expect(quoteBlockFor('a\r\nb\rc\nd'), '> a\n> b\n> c\n> d\n\n');
    });

    test('a blank selection makes no block', () {
      expect(quoteBlockFor(''), isNull);
      expect(quoteBlockFor(' \n\t '), isNull);
    });

    test('caps the selection at four thousand characters', () {
      final block = quoteBlockFor('a' * 4100);
      expect(block, '> ${'a' * 4000}\n\n');
    });

    test('never cuts a surrogate pair, a combining mark or a joined emoji', () {
      // A naive 4,000-unit cut would keep only the emoji's high surrogate.
      expect(quoteBlockFor('a' * 3999 + '😀'), '> ${'a' * 3999}\n\n');
      // The cut can take two whole clusters, not the second half of one.
      expect(quoteBlockFor('e\u0301' * 3, maxChars: 5), '> e\u0301e\u0301\n\n');
      // A family emoji is one grapheme however many code units it joins.
      const family = '👩\u200d👩\u200d👧';
      expect(quoteBlockFor('$family$family', maxChars: 8), '> $family\n\n');
    });
  });

  group('insertQuoteIn', () {
    test('inserts at the cursor and keeps the draft on both sides', () {
      const value = TextEditingValue(
        text: 'Hello world',
        selection: TextSelection.collapsed(offset: 6),
      );
      final next = insertQuoteIn(value, 'quoted')!;
      expect(next.text, 'Hello \n\n> quoted\n\nworld');
      expect(
        next.selection,
        TextSelection.collapsed(offset: 6 + '\n\n> quoted\n\n'.length),
      );
    });

    test('appends after a draft with the cursor at its end', () {
      const value = TextEditingValue(
        text: 'Draft',
        selection: TextSelection.collapsed(offset: 5),
      );
      final next = insertQuoteIn(value, 'one\ntwo')!;
      expect(next.text, 'Draft\n\n> one\n> two\n\n');
      expect(next.selection.baseOffset, next.text.length);
      expect(next.text, startsWith('Draft'));
    });

    test('takes an invalid cursor as the end of the draft', () {
      const value = TextEditingValue(text: 'Draft');
      final next = insertQuoteIn(value, 'one')!;
      expect(next.text, 'Draft\n\n> one\n\n');
    });

    test('leaves the composer alone for a blank selection', () {
      const value = TextEditingValue(
        text: 'Draft',
        selection: TextSelection.collapsed(offset: 5),
      );
      expect(insertQuoteIn(value, '   '), isNull);
    });
  });

  group('quoteMenuItems', () {
    final copy = ContextMenuButtonItem(
      type: ContextMenuButtonType.copy,
      onPressed: () {},
    );

    test('adds Quote after the platform entries', () {
      var quoted = 0;
      final items = quoteMenuItems(
        [copy],
        selectedText: 'selected text',
        label: 'Quote',
        onQuote: () => quoted++,
      );
      expect(items, hasLength(2));
      expect(items.first, same(copy));
      expect(items.last.label, 'Quote');
      items.last.onPressed!();
      expect(quoted, 1);
    });

    test('adds nothing for an empty selection', () {
      final items = [copy];
      expect(
        quoteMenuItems(
          items,
          selectedText: null,
          label: 'Quote',
          onQuote: () {},
        ),
        same(items),
      );
      expect(
        quoteMenuItems(
          items,
          selectedText: '  \n',
          label: 'Quote',
          onQuote: () {},
        ),
        same(items),
      );
    });
  });

  group('quoting into the composer', () {
    testWidgets('changes the draft and sends nothing', (tester) async {
      final controller = TextEditingController(text: 'Draft');
      controller.selection = const TextSelection.collapsed(offset: 5);
      addTearDown(controller.dispose);
      final sent = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) => AppThemeScopes(child: child!),
          theme: buildHermesLightTheme(),
          localizationsDelegates: kTestLocalizationsDelegates,
          home: Scaffold(
            body: ChatComposer(
              controller: controller,
              onSend: sent.add,
              onRemoveAttachment: (_) {},
            ),
          ),
        ),
      );

      quoteIntoComposer(controller, 'one\ntwo');
      await tester.pump();

      expect(controller.text, 'Draft\n\n> one\n> two\n\n');
      expect(controller.selection.baseOffset, controller.text.length);
      expect(sent, isEmpty);
    });
  });

  group('the Quote offer', () {
    Future<void> pumpQuotable(
      WidgetTester tester, {
      ValueChanged<String>? onQuote,
      TargetPlatform platform = TargetPlatform.macOS,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHermesLightTheme(platform: platform),
          localizationsDelegates: kTestLocalizationsDelegates,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: 600,
                child: QuotableSelection(
                  onQuote: onQuote,
                  child: const Text('Select this sentence to quote it.'),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Future<void> selectSentence(WidgetTester tester) async {
      final text = find.text('Select this sentence to quote it.');
      final start = tester.getTopLeft(text) + const Offset(2, 8);
      final end = tester.getTopRight(text) + const Offset(-2, 8);
      final gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveTo(end);
      await tester.pump();
      await gesture.up();
      await tester.pump();
    }

    testWidgets('a desktop selection floats a Quote action', (tester) async {
      final offer = find.byWidgetPredicate(
        (w) => w is Tooltip && w.message == 'Quote',
      );
      final quoted = <String>[];
      await pumpQuotable(tester, onQuote: quoted.add);
      await selectSentence(tester);
      expect(offer, findsOneWidget);

      await tester.tap(offer);
      await tester.pump();
      expect(quoted, hasLength(1));
      expect(quoted.single, contains('Select this sentence'));
      expect(offer, findsNothing);
    });

    testWidgets('a read-only surface offers no Quote', (tester) async {
      await pumpQuotable(tester);
      await selectSentence(tester);
      expect(
        find.byWidgetPredicate((w) => w is Tooltip && w.message == 'Quote'),
        findsNothing,
      );
      expect(
        tester
            .widget<MenuSelectionArea>(find.byType(MenuSelectionArea))
            .contextMenuBuilder,
        isNull,
      );
    });

    testWidgets('a touch platform offers Quote in its selection menu', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await pumpQuotable(
        tester,
        onQuote: (text) => quoteIntoComposer(controller, text),
        platform: TargetPlatform.iOS,
      );
      await selectSentence(tester);
      expect(
        find.byWidgetPredicate((w) => w is Tooltip && w.message == 'Quote'),
        findsNothing,
      );

      final area = tester.widget<MenuSelectionArea>(
        find.byType(MenuSelectionArea),
      );
      final region = tester
          .state<SelectionAreaState>(find.byType(SelectionArea))
          .selectableRegion;
      final menu = area.contextMenuBuilder!(
        tester.element(find.byType(QuotableSelection)),
        region,
      ) as AdaptiveTextSelectionToolbar;
      final quote = menu.buttonItems!.singleWhere(
        (item) => item.label == 'Quote',
      );
      quote.onPressed!();
      await tester.pump();

      expect(controller.text, contains('> '));
      expect(controller.text, contains('Select this sentence'));
    });
  });
}
