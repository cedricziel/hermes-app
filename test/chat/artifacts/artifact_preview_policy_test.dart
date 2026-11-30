import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_index.dart';
import 'package:hermes_app/src/chat/artifacts/artifact_preview_policy.dart';

void main() {
  group('platform gate', () {
    test('iOS, Android and macOS preview', () {
      for (final platform in [
        TargetPlatform.iOS,
        TargetPlatform.android,
        TargetPlatform.macOS,
      ]) {
        expect(supportsArtifactPreview(platform), isTrue, reason: '$platform');
      }
    });

    test('every other platform shows source only', () {
      for (final platform in [
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.fuchsia,
      ]) {
        expect(supportsArtifactPreview(platform), isFalse, reason: '$platform');
      }
      expect(supportsArtifactPreview(null), isFalse);
    });

    test('only documents preview; source is never put in a page', () {
      expect(isPreviewableArtifact(ArtifactKind.html), isTrue);
      expect(isPreviewableArtifact(ArtifactKind.svg), isTrue);
      expect(isPreviewableArtifact(ArtifactKind.code), isFalse);
    });
  });

  group('the policy', () {
    test('denies by default and allows only the listed networks', () {
      for (final fragment in [
        "default-src 'none'",
        "frame-src 'none'",
        "object-src 'none'",
        "form-action 'none'",
        "base-uri 'none'",
      ]) {
        expect(kArtifactPreviewCsp, contains(fragment));
      }
      for (final host in kArtifactPreviewNetworks) {
        expect(kArtifactPreviewCsp, contains(host));
      }
      expect(
        kArtifactPreviewCsp,
        contains('style-src \'unsafe-inline\' https://fonts.googleapis.com'),
      );
      expect(
        kArtifactPreviewCsp,
        contains('font-src data: https://fonts.gstatic.com'),
      );
    });
  });

  group('sandboxed document', () {
    String document(String body, [ArtifactKind kind = ArtifactKind.html]) =>
        sandboxedArtifactDocument(body, kind: kind);

    test('the policy is the first thing in a document', () {
      const body =
          '<!DOCTYPE html><html><head><title>Q3</title></head>'
          '<body>x</body></html>';
      final head = document(body);
      expect(
        head.indexOf('Content-Security-Policy'),
        lessThan(head.indexOf('<html>')),
      );
      expect(
        head.indexOf('Content-Security-Policy'),
        lessThan(head.indexOf('<title>')),
      );
      // The doctype stays first, so standards mode holds.
      expect(head, startsWith('<!DOCTYPE html>'));
    });

    test('a <head> in a comment or an attribute does not carry the policy', () {
      const comment =
          '<!-- <head> --><html><head><title>Q3</title></head>'
          '<body>x</body></html>';
      final inComment = document(comment);
      expect(
        inComment.indexOf('Content-Security-Policy'),
        lessThan(inComment.indexOf('-->')),
      );
      expect(
        RegExp('Content-Security-Policy').allMatches(inComment),
        hasLength(1),
      );
      const attribute = '<html><body><div title="<head>">x</div></body></html>';
      final inAttribute = document(attribute);
      expect(
        inAttribute,
        startsWith('<meta http-equiv="Content-Security-Policy"'),
      );
      expect(
        RegExp('Content-Security-Policy').allMatches(inAttribute),
        hasLength(1),
      );
    });

    test('a leading comment before the doctype keeps the head after it', () {
      const body = '<!-- chart --><!DOCTYPE html><html><body>x</body></html>';
      final head = document(body);
      expect(head, startsWith('<!-- chart --><!DOCTYPE html><meta'));
    });

    test('a doctype in a comment does not carry the policy into it', () {
      const body =
          '<!-- <!DOCTYPE html> --><!DOCTYPE html><html><head>'
          '<title>Q3</title></head><body>x</body></html>';
      final head = document(body);
      final policy = head.indexOf('Content-Security-Policy');
      // A leading comment is nothing to worry about: the policy is simply not
      // inside it.
      expect(policy, greaterThan(head.indexOf('-->')));
      expect(policy, lessThan(head.indexOf('<title>')));
      expect(RegExp('Content-Security-Policy').allMatches(head), hasLength(1));
    });

    test('a doctype in an attribute does not carry the policy into it', () {
      const body = '<div title="<!DOCTYPE html>"><p>x</p></div>';
      final head = document(body);
      expect(head, startsWith('<meta http-equiv="Content-Security-Policy"'));
      expect(head, endsWith(body));
      expect(RegExp('Content-Security-Policy').allMatches(head), hasLength(1));
    });

    test('a doctype shown in a sample does not carry the policy into it', () {
      const body =
          '<pre>&lt;!DOCTYPE html&gt;</pre><!DOCTYPE html><html><body>x</body></html>';
      final head = document(body);
      expect(head, startsWith('<meta http-equiv="Content-Security-Policy"'));
    });

    test(
      'many leading comments are read linearly and still police the page',
      () {
        final comments = List.filled(200, '<!-- x -->').join();
        final head = document(
          '$comments<!DOCTYPE html><html><body>x</body></html>',
        );
        expect(head, startsWith('$comments<!DOCTYPE html><meta'));
        expect(
          RegExp('Content-Security-Policy').allMatches(head),
          hasLength(1),
        );
        final fragment = document(
          '${List.filled(200, '<!-- x -->').join()}<p>x</p>',
        );
        expect(
          fragment,
          startsWith('<meta http-equiv="Content-Security-Policy"'),
        );
        expect(fragment, endsWith('<p>x</p>'));
      },
    );

    test('a doctype the document starts with keeps the head after it', () {
      const body =
          '\n  <!DOCTYPE html><html><head><title>Q3</title></head><body>x</body></html>';
      final head = document(body);
      expect(
        head.indexOf('Content-Security-Policy'),
        lessThan(head.indexOf('<html>')),
      );
      expect(head.trimLeft(), startsWith('<!DOCTYPE html><meta'));
    });

    test('the artifact keeps its text', () {
      const body =
          '<!DOCTYPE html><html><head><title>Q3</title></head>'
          '<body><p>hello</p></body></html>';
      final head = document(body);
      expect(head, contains('<title>Q3</title>'));
      expect(head, contains('<p>hello</p>'));
      expect(head, endsWith('</body></html>'));
      const fragment = '<p>hello</p>';
      final wrapped = document(fragment);
      expect(wrapped, endsWith(fragment));
      expect(wrapped, contains('Content-Security-Policy'));
    });

    test('an SVG is inlined in a wrapping document', () {
      const body =
          '<svg xmlns="http://www.w3.org/2000/svg"><circle r="4"/></svg>';
      final head = document(body, ArtifactKind.svg);
      expect(head, startsWith('<!DOCTYPE html><html><head>'));
      expect(head, contains(body));
    });
  });
}
