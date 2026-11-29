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
  });

  group('sandboxed document', () {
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
        contains('font-src data: https://fonts.gstatic.com'),
      );
    });

    test('a fragment is wrapped and kept byte for byte', () {
      const body = '<p>hello</p>';
      final document = sandboxedArtifactDocument(body, kind: ArtifactKind.html);
      expect(document, startsWith('<!DOCTYPE html><html><head>'));
      expect(document, contains('Content-Security-Policy'));
      expect(document, endsWith('$body</body></html>'));
    });

    test('the policy goes first in an existing head', () {
      const body =
          '<!DOCTYPE html><html><head><title>Q3</title></head><body>x</body></html>';
      final document = sandboxedArtifactDocument(body, kind: ArtifactKind.html);
      expect(
        document.indexOf('Content-Security-Policy'),
        lessThan(document.indexOf('<title>')),
      );
      expect(document, contains('<title>Q3</title>'));
    });

    test('an html element without a head gains one', () {
      const body = '<html><body>x</body></html>';
      final document = sandboxedArtifactDocument(body, kind: ArtifactKind.html);
      expect(document, contains('<html><head><meta http-equiv='));
      expect(document, contains('<body>x</body>'));
    });

    test('an SVG is inlined in a wrapping document', () {
      const body =
          '<svg xmlns="http://www.w3.org/2000/svg"><circle r="4"/></svg>';
      final document = sandboxedArtifactDocument(body, kind: ArtifactKind.svg);
      expect(document, startsWith('<!DOCTYPE html><html><head>'));
      expect(document, contains(body));
    });
  });
}
