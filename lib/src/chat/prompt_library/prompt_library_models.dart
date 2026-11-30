/// One saved prompt as the library's plain widgets see it.
class PromptRowModel {
  const PromptRowModel({
    required this.id,
    required this.title,
    required this.body,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final String body;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// The body's first non-blank line with its whitespace runs collapsed, for
  /// a row's one-line preview.
  String get preview {
    for (final line in body.split('\n')) {
      final collapsed = line.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (collapsed.isNotEmpty) return collapsed;
    }
    return body.trim().replaceAll(RegExp(r'\s+'), ' ');
  }
}

/// Above this many saved prompts the library shows its search field.
const int kPromptLibrarySearchThreshold = 8;

/// The rows whose title or body contains [query], ignoring case. An empty
/// query keeps every row.
List<PromptRowModel> filterPromptRows(List<PromptRowModel> rows, String query) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return rows;
  return [
    for (final row in rows)
      if (row.title.toLowerCase().contains(needle) ||
          row.body.toLowerCase().contains(needle))
        row,
  ];
}
