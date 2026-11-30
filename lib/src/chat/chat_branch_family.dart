import 'package:flutter/foundation.dart';

/// What editing a prompt of a chat would do, when it can be done: the text to
/// put in the composer and how many later turns the server would drop first.
///
/// A count only: the later prompts' text never leaves the chat.
@immutable
class PromptEditPlan {
  const PromptEditPlan({required this.text, required this.droppedTurns});

  final String text;
  final int droppedTurns;

  /// Whether the edit drops turns and so needs the user's confirmation.
  bool get dropsTurns => droppedTurns > 0;

  @override
  bool operator ==(Object other) =>
      other is PromptEditPlan &&
      other.text == text &&
      other.droppedTurns == droppedTurns;

  @override
  int get hashCode => Object.hash(text, droppedTurns);
}

/// What a chat in a branch family is.
enum BranchFamilyKind { original, branch }

/// One chat of a branch family the loaded session rows prove.
@immutable
class BranchFamilyRow {
  const BranchFamilyRow({
    required this.id,
    required this.title,
    required this.kind,
    this.current = false,
  });

  final String id;
  final String title;
  final BranchFamilyKind kind;

  /// Whether this is the chat the sheet was opened from.
  final bool current;

  @override
  bool operator ==(Object other) =>
      other is BranchFamilyRow &&
      other.id == id &&
      other.title == title &&
      other.kind == kind &&
      other.current == current;

  @override
  int get hashCode => Object.hash(id, title, kind, current);
}

/// The chats a session's rows prove belong together: one original and the
/// branches made from it, as far as the loaded thread list holds them.
///
/// Hermes stores a branch's parent (`_branched_from`) but no branch number and
/// no complete family, so this never carries a position or a total.
@immutable
class BranchFamily {
  const BranchFamily({required this.parentId, required this.rows});

  /// The stored id of the chat every row came from.
  final String parentId;
  final List<BranchFamilyRow> rows;

  /// The original's title when the loaded list holds it.
  String? get originalTitle => rows
      .where((row) => row.kind == BranchFamilyKind.original)
      .firstOrNull
      ?.title;

  /// The row of the chat the sheet was opened from.
  BranchFamilyRow? get current => rows.where((row) => row.current).firstOrNull;

  @override
  bool operator ==(Object other) =>
      other is BranchFamily &&
      other.parentId == parentId &&
      listEquals(other.rows, rows);

  @override
  int get hashCode => Object.hash(parentId, Object.hashAll(rows));
}
