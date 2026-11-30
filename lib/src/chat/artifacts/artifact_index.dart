import 'package:html_unescape/html_unescape.dart';

/// What an artifact is, in the terms the card and viewer show.
enum ArtifactKind { html, svg, code }

/// The smallest HTML or SVG document that becomes an artifact.
const int kArtifactMinDocumentChars = 1000;

/// The smallest block of any language that becomes an artifact, by lines and
/// by characters: a 60-line fence is code the reader will not read in a
/// bubble.
const int kArtifactMinCodeLines = 60;
const int kArtifactMinCodeChars = 4000;

final _unescape = HtmlUnescape();

/// One fenced block as written in a message: the language the fence names, the
/// body between the fences, and whether the fence was closed.
final class FencedBlock {
  const FencedBlock({
    required this.language,
    required this.body,
    required this.closed,
  });

  final String language;
  final String body;
  final bool closed;
}

/// A fenced block of an assistant reply that is worth its own card.
final class Artifact {
  const Artifact({
    required this.kind,
    required this.language,
    required this.body,
    required this.title,
    required this.lineCount,
  });

  final ArtifactKind kind;

  /// The language the fence named, empty when it named none.
  final String language;

  /// The fence body, byte for byte, so Copy and Save write what was sent.
  final String body;

  /// `<title>`, then `<h1>`, then a leading filename comment; null when the
  /// document wrote none and the card shows a fixed name for the kind.
  final String? title;

  final int lineCount;

  /// Whether [other] is another version of this artifact: the same kind and
  /// the same title. An artifact that names no title is never grouped, so two
  /// unrelated long fences do not become versions of one another.
  bool isVersionOf(Artifact other) =>
      title != null &&
      other.title != null &&
      kind == other.kind &&
      title == other.title;
}

/// The fenced blocks of one message, and which of them are artifacts.
///
/// The scanner mirrors the fence forms the markdown renderer accepts, and the
/// renderer's own text is the key: a card is only built for a block whose body
/// this index read from the message, so a form the scanner gets wrong costs a
/// card and never shows the wrong text. Matching on the body rather than on a
/// counted position keeps cards working when the renderer draws a suffix of
/// the message (a streaming reply rebuilds only its tail).
final class ArtifactIndex {
  ArtifactIndex._(this._artifacts);

  /// Reads [markdown]. [assistant] is false for a message the user sent, where
  /// nothing becomes an artifact.
  factory ArtifactIndex.scan(String markdown, {bool assistant = true}) {
    final blocks = scanFencedBlocks(markdown);
    final artifacts = <Artifact>[];
    for (var i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      if (!assistant || !block.closed) continue;
      final kind = _kindOf(block);
      final lines = _lineCount(block.body);
      final qualifies =
          lines >= kArtifactMinCodeLines ||
          block.body.length >= kArtifactMinCodeChars ||
          (kind != ArtifactKind.code &&
              block.body.length >= kArtifactMinDocumentChars);
      if (!qualifies) continue;
      artifacts.add(
        Artifact(
          kind: kind,
          language: block.language,
          body: block.body,
          title: _titleOf(block, kind),
          lineCount: lines,
        ),
      );
    }
    return ArtifactIndex._(artifacts);
  }

  final List<Artifact> _artifacts;

  /// The artifact whose body is exactly [body], or null when that block is not
  /// an artifact of this message.
  Artifact? artifactFor(String body) {
    for (final artifact in _artifacts) {
      if (artifact.body == body) return artifact;
    }
    return null;
  }

  /// Every artifact of the message that is a version of [artifact], in
  /// document order: the same kind and title, or just itself when it has no
  /// title.
  List<Artifact> versionsOf(Artifact artifact) => artifact.title == null
      ? [artifact]
      : [
          for (final other in _artifacts)
            if (other.isVersionOf(artifact)) other,
        ];
}

/// The fenced blocks of [markdown], in document order, exactly as
/// `gpt_markdown` hands them to a `codeBuilder` for the forms the scanner
/// knows (plain ``` and ~~~ fences, up to three spaces of indent, CRLF, an
/// unterminated last fence).
List<FencedBlock> scanFencedBlocks(String markdown) {
  final lines = markdown.split('\n');
  // A document's final newline ends its last line, it does not start an empty
  // one, so a fence that runs to the end has no trailing blank line.
  if (markdown.endsWith('\n')) lines.removeLast();
  final blocks = <FencedBlock>[];
  var i = 0;
  while (i < lines.length) {
    final open = _openFence(lines[i]);
    if (open == null) {
      i++;
      continue;
    }
    final body = <String>[];
    var closed = false;
    i++;
    while (i < lines.length) {
      if (_closesFence(lines[i], open.marker, open.length)) {
        closed = true;
        i++;
        break;
      }
      body.add(_stripIndent(_withoutCarriageReturn(lines[i]), open.indent));
      i++;
    }
    blocks.add(
      FencedBlock(
        language: open.language,
        body: body.join('\n'),
        closed: closed,
      ),
    );
    if (!closed) break;
  }
  return blocks;
}

String _withoutCarriageReturn(String line) =>
    line.endsWith('\r') ? line.substring(0, line.length - 1) : line;

({int indent, String marker, int length, String language})? _openFence(
  String raw,
) {
  final line = _withoutCarriageReturn(raw);
  final match = RegExp(r'^( {0,3})(`{3,}|~{3,})(.*)$').firstMatch(line);
  if (match == null) return null;
  final marker = match[2]!;
  final info = match[3]!.trim();
  if (marker.startsWith('`') && info.contains('`')) return null;
  var language = info.isEmpty ? '' : info.split(RegExp(r'\s+')).first;
  if (language.startsWith('{.')) language = language.substring(2);
  language = language.replaceAll(RegExp(r'[{}]'), '').toLowerCase();
  return (
    indent: match[1]!.length,
    marker: marker[0],
    length: marker.length,
    language: language,
  );
}

bool _closesFence(String raw, String marker, int length) {
  final line = _withoutCarriageReturn(raw);
  final match = RegExp(r'^ {0,3}(`{3,}|~{3,})\s*$').firstMatch(line);
  if (match == null) return false;
  final found = match[1]!;
  return found[0] == marker && found.length >= length;
}

String _stripIndent(String line, int indent) {
  var removed = 0;
  while (removed < indent && removed < line.length && line[removed] == ' ') {
    removed++;
  }
  return removed == 0 ? line : line.substring(removed);
}

ArtifactKind _kindOf(FencedBlock block) {
  final head = block.body.trimLeft().toLowerCase();
  if (block.language == 'svg' || head.startsWith('<svg')) {
    return ArtifactKind.svg;
  }
  if (head.startsWith('<?xml') &&
      head
          .substring(0, head.length < 500 ? head.length : 500)
          .contains('<svg')) {
    return ArtifactKind.svg;
  }
  if (block.language == 'html' ||
      block.language == 'htm' ||
      block.language == 'xhtml' ||
      head.startsWith('<!doctype html') ||
      head.startsWith('<html')) {
    return ArtifactKind.html;
  }
  return ArtifactKind.code;
}

int _lineCount(String body) {
  if (body.isEmpty) return 0;
  var lines = 1;
  for (var i = 0; i < body.length; i++) {
    if (body.codeUnitAt(i) == 0x0A) lines++;
  }
  return lines;
}

String? _titleOf(FencedBlock block, ArtifactKind kind) {
  if (kind != ArtifactKind.code) {
    final fromDocument = _documentTitle(block.body);
    if (fromDocument != null) return fromDocument;
  }
  return _filenameTitle(block.body);
}

String? _documentTitle(String body) {
  final tag = RegExp(
    r'<title[^>]*>([\s\S]*?)</title>',
    caseSensitive: false,
  ).firstMatch(body);
  final heading = tag == null
      ? RegExp(
          r'<h1[^>]*>([\s\S]*?)</h1>',
          caseSensitive: false,
        ).firstMatch(body)
      : null;
  final raw = tag?.group(1) ?? heading?.group(1);
  if (raw == null) return null;
  return _cleanTitle(raw);
}

final _filenameComment = RegExp(
  r'^(?://|#|<!--|/\*)\s*(\S+\.(?:html?|xhtml|svg|dart|py|js|mjs|ts|tsx|jsx|css|'
  r'json|sh|bash|yaml|yml|md|sql|go|rs|java|kt|swift|c|h|cpp|rb|php|lua|r))'
  r'\s*(?:-->|\*/)?$',
);

String? _filenameTitle(String body) {
  for (final line in body.split('\n')) {
    if (line.trim().isEmpty) continue;
    final match = _filenameComment.firstMatch(line.trim());
    if (match == null) return null;
    final name = match[1]!;
    final slash = name.lastIndexOf('/');
    return slash < 0 ? name : name.substring(slash + 1);
  }
  return null;
}

String? _cleanTitle(String raw) {
  final text = _unescape
      .convert(raw.replaceAll(RegExp(r'<[^>]*>'), ' '))
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return text.isEmpty ? null : text;
}
