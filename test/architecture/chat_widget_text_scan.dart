/// The chat widget files' own text: a `Text('…')` whose literal is fixed
/// English words, rather than a localization read.
///
/// docs/architecture/localization.md: user-visible text comes from
/// `lib/l10n/arb/`, read with `context.l10n`. A widget passes a `String` it
/// was given (a title, a server value, a caller's `context.l10n.…`) just
/// fine; this scan only reports a literal written at the call site.
library;

import 'source_scan.dart';

/// `Text(` however it is split over lines; `\b` keeps `SelectableText(` and
/// `RichText(` out.
final _textCall = RegExp(r'\bText\(');

/// Letters that are part of the literal itself, not of an interpolation.
final _interpolation = RegExp(r'\$\{[^}]*\}|\$[A-Za-z_][A-Za-z0-9_]*');
final _letters = RegExp('[A-Za-z]{2}');

/// Whether [path] is a chat widget file: `lib/src/chat/widgets/` or one of
/// the area directories' own `widgets/`.
bool isChatWidgetFile(String path) =>
    path.startsWith('lib/src/chat/') && path.contains('/widgets/');

/// The body of the string literal [source] starts with (after an optional
/// `const` and `r` prefix), or null when it starts with something else.
///
/// The other quote may sit inside the literal unescaped (`"Don't"`,
/// `'say "hi"'`), and triple-quoted literals may hold both quotes; escapes
/// count only outside raw strings.
String? leadingStringLiteral(String source) {
  bool space(int at) =>
      at < source.length && RegExp(r'\s').hasMatch(source[at]);
  var i = 0;
  while (space(i)) {
    i++;
  }
  if (source.startsWith('const', i)) {
    i += 5;
    while (space(i)) {
      i++;
    }
  }
  var raw = false;
  if (i < source.length && (source[i] == 'r' || source[i] == 'R')) {
    raw = true;
    i++;
  }
  for (final delimiter in const ['"""', "'''", '"', "'"]) {
    if (!source.startsWith(delimiter, i)) continue;
    final start = i + delimiter.length;
    var at = start;
    while (at < source.length) {
      if (!raw && source[at] == r'\') {
        at += 2;
        continue;
      }
      if (source.startsWith(delimiter, at)) {
        return source.substring(start, at);
      }
      if (delimiter.length == 1 && source[at] == '\n') return null;
      at++;
    }
    return null;
  }
  return null;
}

/// One file's English `Text` literals.
List<Hit> chatWidgetTextHitsIn(SourceFile file) {
  if (!isChatWidgetFile(file.path)) return const [];
  final hits = <Hit>[];
  for (final (start, argument) in callArguments(file, _textCall)) {
    final literal = leadingStringLiteral(argument);
    if (literal == null) continue;
    final fixed = literal.replaceAll(_interpolation, '');
    if (!_letters.hasMatch(fixed)) continue;
    final line = file.lineOf(start);
    hits.add(Hit(file.path, line, file.lineText(line)));
  }
  return hits;
}

/// The English `Text` literals of every chat widget file under `lib/`.
List<Hit> chatWidgetTextHits() => [
  for (final file in dartFiles('lib'))
    if (isChatWidgetFile(file.path)) ...chatWidgetTextHitsIn(file),
];
