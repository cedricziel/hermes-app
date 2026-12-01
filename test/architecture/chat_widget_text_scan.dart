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

/// A positional string literal, optionally `const`, at the start of the
/// argument list.
final _leadingLiteral = RegExp(
  '''^(?:const\\s+)?(['"])((?:[^'"\\\\]|\\\\.)*)\\1''',
  dotAll: true,
);

/// Letters that are part of the literal itself, not of an interpolation.
final _interpolation = RegExp(r'\$\{[^}]*\}|\$[A-Za-z_][A-Za-z0-9_]*');
final _letters = RegExp('[A-Za-z]{2}');

/// Whether [path] is a chat widget file: `lib/src/chat/widgets/` or one of
/// the area directories' own `widgets/`.
bool isChatWidgetFile(String path) =>
    path.startsWith('lib/src/chat/') && path.contains('/widgets/');

/// One file's English `Text` literals.
List<Hit> chatWidgetTextHitsIn(SourceFile file) {
  if (!isChatWidgetFile(file.path)) return const [];
  final hits = <Hit>[];
  for (final (start, argument) in callArguments(file, _textCall)) {
    final literal = _leadingLiteral.firstMatch(argument.trimLeft());
    if (literal == null) continue;
    final fixed = literal.group(2)!.replaceAll(_interpolation, '');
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
