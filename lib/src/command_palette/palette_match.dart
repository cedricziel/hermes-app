/// How a palette query is compared: case and diacritics folded, then matched
/// against the start of a word, so "sche" finds "New schedule" and "uber"
/// finds "Überblick".
library;

const _folded = {
  'á': 'a',
  'à': 'a',
  'â': 'a',
  'ã': 'a',
  'å': 'a',
  'ā': 'a',
  'ă': 'a',
  'ä': 'a',
  'æ': 'ae',
  'ç': 'c',
  'ć': 'c',
  'č': 'c',
  'ď': 'd',
  'đ': 'd',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'ē': 'e',
  'ė': 'e',
  'ę': 'e',
  'ğ': 'g',
  'í': 'i',
  'ì': 'i',
  'î': 'i',
  'ï': 'i',
  'ī': 'i',
  'į': 'i',
  'ł': 'l',
  'ñ': 'n',
  'ń': 'n',
  'ó': 'o',
  'ò': 'o',
  'ô': 'o',
  'õ': 'o',
  'ö': 'o',
  'ø': 'o',
  'ō': 'o',
  'œ': 'oe',
  'ř': 'r',
  'ś': 's',
  'š': 's',
  'ß': 'ss',
  'ť': 't',
  'ú': 'u',
  'ù': 'u',
  'û': 'u',
  'ü': 'u',
  'ū': 'u',
  'ů': 'u',
  'ý': 'y',
  'ÿ': 'y',
  'ž': 'z',
  'ź': 'z',
  'ż': 'z',
};

/// [text] in lower case with its diacritics removed.
String foldPaletteText(String text) {
  final buffer = StringBuffer();
  for (final rune in text.toLowerCase().runes) {
    final char = String.fromCharCode(rune);
    buffer.write(_folded[char] ?? char);
  }
  return buffer.toString();
}

final _wordStart = RegExp(r'[a-z0-9]');

/// Whether [query], folded, starts a word of [text]. A blank query never
/// matches; callers decide what a blank query shows.
bool paletteMatches(String query, String text) =>
    paletteScore(query, text) >= 0;

/// How well [query] matches [text]: 0 when the whole text is the query, 1 when
/// a word of it starts with the query, 2 when the query appears inside a word,
/// and -1 for no match.
int paletteScore(String query, String text) {
  final needle = foldPaletteText(query).trim();
  if (needle.isEmpty) return -1;
  final haystack = foldPaletteText(text);
  if (haystack == needle) return 0;
  var from = 0;
  while (true) {
    final at = haystack.indexOf(needle, from);
    if (at < 0) return -1;
    final isWordStart = at == 0 || !_wordStart.hasMatch(haystack[at - 1]);
    if (isWordStart) return 1;
    from = at + 1;
  }
}

/// The best score of [query] against a row's label and its detail, or -1 when
/// neither matches.
int paletteRowScore(String query, String label, String? detail) {
  final onLabel = paletteScore(query, label);
  if (onLabel >= 0) return onLabel;
  if (detail == null) return -1;
  final onDetail = paletteScore(query, detail);
  return onDetail < 0 ? -1 : 2 + onDetail;
}
