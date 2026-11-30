/// How many prompts the library holds at most.
const int kMaxPrompts = 200;

/// The longest title a prompt may have.
const int kMaxPromptTitleLength = 120;

/// The longest body a prompt may have.
const int kMaxPromptBodyLength = 20000;

/// What a save did: the caller words the outcome, this type has no text.
enum PromptSaveResult {
  saved,
  full,
  titleTooLong,
  bodyTooLong,
  titleEmpty,
  bodyEmpty,

  /// The prompt an edit named is no longer in the library.
  missing,
}

/// Whether [result] stored anything.
bool promptSaveSucceeded(PromptSaveResult result) =>
    result == PromptSaveResult.saved;

/// A prompt the user keeps on this device.
class SavedPrompt {
  const SavedPrompt({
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

  /// The first line of [body] with its whitespace runs collapsed, for a row's
  /// one-line preview.
  String get preview {
    for (final line in body.split('\n')) {
      final collapsed = line.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (collapsed.isNotEmpty) return collapsed;
    }
    return body.trim().replaceAll(RegExp(r'\s+'), ' ');
  }

  SavedPrompt copyWith({String? title, String? body, DateTime? updatedAt}) =>
      SavedPrompt(
        id: id,
        title: title ?? this.title,
        body: body ?? this.body,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'body': body,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  /// Reads one stored row, or null when it is partial or of another shape.
  static SavedPrompt? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final title = raw['title'];
    final body = raw['body'];
    final createdAt = _time(raw['createdAt']);
    final updatedAt = _time(raw['updatedAt']);
    if (id is! String || id.trim().isEmpty) return null;
    if (title is! String || title.trim().isEmpty) return null;
    if (body is! String || body.trim().isEmpty) return null;
    if (createdAt == null || updatedAt == null) return null;
    return SavedPrompt(
      id: id,
      title: title,
      body: body,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  static DateTime? _time(Object? value) =>
      value is String ? DateTime.tryParse(value)?.toLocal() : null;

  /// The title a prompt saved from the composer gets: [body]'s first line with
  /// its whitespace collapsed, cut to [kMaxPromptTitleLength].
  static String autoTitle(String body) {
    var line = body.split('\n').first.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (line.isEmpty) {
      line = body.trim().replaceAll(RegExp(r'\s+'), ' ');
    }
    return line.length <= kMaxPromptTitleLength
        ? line
        : line.substring(0, kMaxPromptTitleLength).trimRight();
  }
}
