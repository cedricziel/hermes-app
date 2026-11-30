import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/renderers/chat_file_tree.dart';
import 'package:hermes_app/src/widgets/middle_ellipsis.dart';

import 'renderer_host.dart';

ChatFileChange _change(String path, {int added = 0, int removed = 0}) =>
    ChatFileChange(path: path, added: added, removed: removed);

void main() {
  group('ChatFileTreeModel', () {
    test('groups shared folders and sums their churn', () {
      final model = ChatFileTreeModel.fromChanges([
        _change('lib/a.dart', added: 1),
        _change('lib/src/b.dart', added: 2, removed: 1),
      ]);
      expect(model.roots, hasLength(1));
      final lib = model.roots.single;
      expect(lib.name, 'lib');
      expect(lib.isFolder, isTrue);
      expect(lib.added, 3);
      expect(lib.removed, 1);
      expect(lib.children.map((entry) => entry.name), ['src', 'a.dart']);
      expect(model.shownFiles, 2);
      expect(model.totalFiles, 2);
    });

    test('merges a path that appears twice', () {
      final model = ChatFileTreeModel.fromChanges([
        _change('lib/a.dart', added: 1, removed: 1),
        _change('lib/a.dart', added: 2, removed: 3),
      ]);
      final file = model.roots.single.children.single;
      expect(file.name, 'a.dart');
      expect(file.added, 3);
      expect(file.removed, 4);
      expect(model.totalFiles, 1);
    });

    test('shows at most 300 paths and counts the rest', () {
      final model = ChatFileTreeModel.fromChanges([
        for (var i = 0; i < 320; i++) _change('src/file$i.dart', added: 1),
      ]);
      expect(model.shownFiles, 300);
      expect(model.omittedCount, 20);
      expect(model.totalFiles, 320);
      expect(model.added, 320);
    });

    test('keeps 12 levels and omits a deeper path', () {
      final twelve = [for (var i = 0; i < 11; i++) 'd$i'].join('/');
      final thirteen = [for (var i = 0; i < 12; i++) 'd$i'].join('/');
      final model = ChatFileTreeModel.fromChanges([
        _change('$twelve/file.dart', added: 1),
        _change('$thirteen/file.dart', added: 2),
      ]);
      expect(model.shownFiles, 1);
      expect(model.omittedCount, 1);
      expect(model.totalFiles, 2);
      var depth = 0;
      ChatFileTreeEntry entry = model.roots.single;
      while (entry.children.length == 1 && entry.children.single.isFolder) {
        entry = entry.children.single;
        depth++;
      }
      expect(depth, 10);
      expect(entry.children.single.name, 'file.dart');
    });

    test('counts a repeated path over a limit once', () {
      final over = _change('src/over.dart', added: 1);
      final model = ChatFileTreeModel.fromChanges([
        for (var i = 0; i < 300; i++) _change('src/file$i.dart'),
        over,
        over,
      ]);
      expect(model.shownFiles, 300);
      expect(model.omittedCount, 1);
      expect(model.totalFiles, 301);

      final deep = [for (var i = 0; i < 12; i++) 'd$i'].join('/');
      final repeatedDeep = ChatFileTreeModel.fromChanges([
        _change('$deep/file.dart'),
        _change('$deep/file.dart'),
      ]);
      expect(repeatedDeep.omittedCount, 1);
      expect(repeatedDeep.totalFiles, 1);
    });

    test('keeps escaping and absolute paths out of the tree', () {
      final model = ChatFileTreeModel.fromChanges([
        _change('../../etc/passwd'),
        _change('/etc/hosts'),
        _change('~/secret'),
        _change(r'C:\Windows\system.ini'),
        _change('lib/../lib/a.dart'),
        _change('lib/ok.dart', added: 1),
      ]);
      expect(model.roots, hasLength(1));
      expect(model.roots.single.name, 'lib');
      expect(model.roots.single.children.single.name, 'ok.dart');
      expect(model.untrusted, hasLength(5));
      expect(
        model.untrusted.map((entry) => entry.name),
        containsAll([
          '../../etc/passwd',
          '/etc/hosts',
          '~/secret',
          r'C:\Windows\system.ini',
        ]),
      );
      expect(model.shownFiles, 1);
      expect(model.totalFiles, 6);
    });

    test('leaves an empty path to the widget as untrusted', () {
      final model = ChatFileTreeModel.fromChanges([_change('   ', added: 1)]);
      expect(model.roots, isEmpty);
      expect(model.untrusted, hasLength(1));
      expect(model.untrusted.single.name, '');
    });
  });

  group('ChatFileTree', () {
    testWidgets('shows a summary, folders and churn at 320 pt and 2x text', (
      tester,
    ) async {
      await tester.pumpWidget(
        rendererHost(
          ChatFileTree(
            changes: [
              _change(
                'lib/src/a_very_long_file_name_that_keeps_its_extension.dart',
                added: 12,
                removed: 3,
              ),
              _change('lib/src/b.dart', added: 1),
              _change('lib/README.md'),
            ],
          ),
          width: 320,
          textScale: 2,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('3 files changed, +13 −3.'), findsOneWidget);
      expect(find.text('lib'), findsOneWidget);
      expect(find.text('src'), findsOneWidget);
      expect(find.text('+12'), findsWidgets);
      expect(find.text('−3'), findsWidgets);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is MiddleEllipsisText &&
              widget.text.endsWith('.dart') &&
              widget.text.contains('very_long'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('renders the 300-path cap without overflow', (tester) async {
      await tester.pumpWidget(
        rendererHost(
          ChatFileTree(
            changes: [
              for (var i = 0; i < 320; i++)
                _change('a_folder_that_is_long/file_number_$i.txt', added: 1),
            ],
          ),
          width: 320,
          textScale: 2,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining('320 files changed'), findsOneWidget);
      expect(find.textContaining('20 paths not shown'), findsOneWidget);
    });

    testWidgets('keeps a 12-level path with churn inside 320 pt at 3x text', (
      tester,
    ) async {
      final deep = [for (var i = 0; i < 11; i++) 'd$i'].join('/');
      await tester.pumpWidget(
        rendererHost(
          ChatFileTree(
            changes: [
              _change('$deep/file.dart', added: 123456, removed: 98765),
            ],
          ),
          width: 320,
          textScale: 3,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('+123456'), findsWidgets);
      expect(find.text('−98765'), findsWidgets);
    });

    testWidgets('shows an escaping path as an untrusted row', (tester) async {
      await tester.pumpWidget(
        rendererHost(
          ChatFileTree(
            changes: [
              _change('../../etc/passwd', added: 1),
              _change('lib/ok.dart'),
            ],
          ),
          width: 320,
          textScale: 2,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('1 unsafe path'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is MiddleEllipsisText && widget.text == '../../etc/passwd',
        ),
        findsOneWidget,
      );
    });

    testWidgets('shows the empty state', (tester) async {
      await tester.pumpWidget(rendererHost(const ChatFileTree(changes: [])));
      expect(find.text('No changed files'), findsOneWidget);
    });
  });
}
