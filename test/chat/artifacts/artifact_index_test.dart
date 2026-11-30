import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_index.dart';

String _html(int lines, {String head = '<!DOCTYPE html><html><body>'}) =>
    '$head\n${List.filled(lines, '<p>row</p>').join('\n')}\n</body></html>';

String _fence(String language, String body) => '```$language\n$body\n```';

void main() {
  group('classification', () {
    test('a small HTML fence stays code', () {
      final index = ArtifactIndex.scan(_fence('html', _html(8)));
      expect(
        index.artifactFor(
          scanFencedBlocks(_fence('html', _html(8))).single.body,
        ),
        isNull,
      );
    });

    test('a long HTML fence is an HTML artifact', () {
      final markdown = _fence('html', _html(120));
      final index = ArtifactIndex.scan(markdown);
      final block = scanFencedBlocks(markdown).single;
      final artifact = index.artifactFor(block.body);
      expect(artifact, isNotNull);
      expect(artifact!.kind, ArtifactKind.html);
      expect(artifact.lineCount, 122);
    });

    test('an unlabelled page is HTML', () {
      final markdown = _fence('', _html(120));
      final block = scanFencedBlocks(markdown).single;
      final artifact = ArtifactIndex.scan(markdown).artifactFor(block.body);
      expect(artifact?.kind, ArtifactKind.html);
    });

    test('an SVG fence is an SVG artifact', () {
      final body =
          '<svg xmlns="http://www.w3.org/2000/svg">\n'
          '${List.filled(40, '<rect width="10" height="10"/>').join('\n')}\n'
          '</svg>';
      final markdown = _fence('svg', body);
      final block = scanFencedBlocks(markdown).single;
      final artifact = ArtifactIndex.scan(markdown).artifactFor(block.body);
      expect(artifact?.kind, ArtifactKind.svg);
    });

    test('60 lines of code is an artifact, 59 is not', () {
      final sixty = _fence('dart', List.filled(60, 'var a = 1;').join('\n'));
      final fiftyNine = _fence(
        'dart',
        List.filled(59, 'var a = 1;').join('\n'),
      );
      expect(
        ArtifactIndex.scan(sixty)
            .artifactFor(scanFencedBlocks(sixty).single.body)
            ?.kind,
        ArtifactKind.code,
      );
      expect(
        ArtifactIndex.scan(fiftyNine)
            .artifactFor(scanFencedBlocks(fiftyNine).single.body),
        isNull,
      );
    });

    test('60 lines of a document is an artifact under the document floor', () {
      final body =
          '<!DOCTYPE html><html><body>\n'
          '${List.filled(58, '<p>x</p>').join('\n')}\n</body></html>';
      expect(body.length, lessThan(kArtifactMinDocumentChars));
      final sixty = _fence('html', body);
      final fiftyNine = _fence(
        'html',
        '<!DOCTYPE html><html><body>\n'
            '${List.filled(57, '<p>x</p>').join('\n')}\n</body></html>',
      );
      expect(
        ArtifactIndex.scan(sixty)
            .artifactFor(scanFencedBlocks(sixty).single.body)
            ?.kind,
        ArtifactKind.html,
      );
      expect(
        ArtifactIndex.scan(fiftyNine)
            .artifactFor(scanFencedBlocks(fiftyNine).single.body),
        isNull,
      );
    });

    test('4,000 characters of code is an artifact even in few lines', () {
      final body = List.filled(40, 'x' * 100).join('\n');
      final markdown = _fence('txt', body);
      expect(
        ArtifactIndex.scan(markdown)
            .artifactFor(scanFencedBlocks(markdown).single.body),
        isNotNull,
      );
    });

    test('a fence still open is never an artifact', () {
      final body = List.filled(80, 'var a = 1;').join('\n');
      final markdown = '```dart\n$body\n';
      expect(
        ArtifactIndex.scan(markdown)
            .artifactFor(scanFencedBlocks(markdown).single.body),
        isNull,
      );
    });

    test('a user message becomes nothing', () {
      final markdown = _fence('html', _html(120));
      final index = ArtifactIndex.scan(markdown, assistant: false);
      expect(index.artifactFor(scanFencedBlocks(markdown).single.body), isNull);
    });

    test('a body that differs from the index is not an artifact', () {
      final markdown = _fence('html', _html(120));
      expect(
        ArtifactIndex.scan(markdown).artifactFor('something else'),
        isNull,
      );
    });
  });

  group('titles', () {
    test('comes from the title element, decoded', () {
      final markdown = _fence(
        'html',
        '<!DOCTYPE html><html><head><title>Q3 &amp; Q4 revenue</title></head>\n'
            '${List.filled(120, '<p>row</p>').join('\n')}</html>',
      );
      final block = scanFencedBlocks(markdown).single;
      expect(
        ArtifactIndex.scan(markdown).artifactFor(block.body)?.title,
        'Q3 & Q4 revenue',
      );
    });

    test('falls back to the first h1, tags stripped', () {
      final markdown = _fence(
        'html',
        '<html><body><h1>  Irrigation <em>plan</em> </h1>\n'
            '${List.filled(120, '<p>row</p>').join('\n')}</body></html>',
      );
      final block = scanFencedBlocks(markdown).single;
      expect(
        ArtifactIndex.scan(markdown).artifactFor(block.body)?.title,
        'Irrigation plan',
      );
    });

    test('falls back to a leading filename comment, basename only', () {
      final markdown = _fence(
        'dart',
        '// lib/feature/dashboard.dart\n${List.filled(60, 'var a = 1;').join('\n')}',
      );
      final block = scanFencedBlocks(markdown).single;
      expect(
        ArtifactIndex.scan(markdown).artifactFor(block.body)?.title,
        'dashboard.dart',
      );
    });

    test('is null when nothing names it', () {
      final markdown = _fence('dart', List.filled(60, 'var a = 1;').join('\n'));
      final block = scanFencedBlocks(markdown).single;
      expect(
        ArtifactIndex.scan(markdown).artifactFor(block.body)?.title,
        isNull,
      );
    });
  });

  group('versions', () {
    test('groups same kind and title in document order', () {
      final page =
          '<html><head><title>Dashboard</title></head><body>\n'
          '${List.filled(120, '<p>row</p>').join('\n')}</body></html>';
      final other =
          '<html><head><title>Other</title></head><body>\n'
          '${List.filled(120, '<p>row</p>').join('\n')}</body></html>';
      final markdown = [
        _fence('html', page),
        _fence('html', other),
        _fence('html', page),
      ].join('\n\ntext\n\n');
      final index = ArtifactIndex.scan(markdown);
      final blocks = scanFencedBlocks(markdown);
      final first = index.artifactFor(blocks[0].body)!;
      final versions = index.versionsOf(first);
      expect(versions, hasLength(2));
      expect(versions.map((v) => v.body), [
        blocks.first.body,
        blocks.last.body,
      ]);
    });
  });

  group('scanner', () {
    test('reads plain, tilde and CRLF fences in order', () {
      final blocks = scanFencedBlocks(
        'a\n```dart\nx\n```\nb\n~~~js\ny\n~~~\nc\r\n```py\r\nz\r\n```\r\n',
      );
      expect(blocks.map((b) => b.language), ['dart', 'js', 'py']);
      expect(blocks.map((b) => b.body), ['x', 'y', 'z']);
      expect(blocks.every((b) => b.closed), isTrue);
    });

    test('a fence inside a longer fence is body, not a fence', () {
      final blocks = scanFencedBlocks('````md\n```dart\nx\n```\n````\n');
      expect(blocks, hasLength(1));
      expect(blocks.single.body, '```dart\nx\n```');
    });

    test('an unterminated fence runs to the end and is not closed', () {
      final blocks = scanFencedBlocks('```dart\na\nb\n');
      expect(blocks.single.body, 'a\nb');
      expect(blocks.single.closed, isFalse);
    });
  });
}
