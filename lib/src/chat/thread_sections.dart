import '../workspaces/folder_labels.dart';
import '../../l10n/l10n.dart';
import 'chat_models.dart';

/// The sections a Mac sidebar sorts its threads into.
enum ThreadSectionKind {
  pinned,
  today,
  yesterday,
  previous7Days,
  previous30Days,
  older,
}

/// The heading of [kind] in the app's language.
String threadSectionLabel(AppLocalizations l10n, ThreadSectionKind kind) =>
    switch (kind) {
      ThreadSectionKind.pinned => l10n.chatThreadSectionPinned,
      ThreadSectionKind.today => l10n.chatThreadSectionToday,
      ThreadSectionKind.yesterday => l10n.chatThreadSectionYesterday,
      ThreadSectionKind.previous7Days => l10n.chatThreadSectionPrevious7Days,
      ThreadSectionKind.previous30Days => l10n.chatThreadSectionPrevious30Days,
      ThreadSectionKind.older => l10n.chatThreadSectionOlder,
    };

typedef ThreadSection = ({ThreadSectionKind kind, List<ChatThread> threads});

/// [threads] split by when they were last active, pinned ones first, each
/// section in the order given and empty sections left out.
List<ThreadSection> groupThreads(
  Iterable<ChatThread> threads, {
  required DateTime now,
}) {
  final local = now.toLocal();
  final today = DateTime(local.year, local.month, local.day);
  final yesterday = DateTime(local.year, local.month, local.day - 1);
  final weekAgo = today.subtract(const Duration(days: 7));
  final monthAgo = today.subtract(const Duration(days: 30));
  final byKind = <ThreadSectionKind, List<ChatThread>>{};
  for (final thread in threads) {
    final at = thread.updatedAt;
    final kind = thread.pinned
        ? ThreadSectionKind.pinned
        : !at.isBefore(today)
        ? ThreadSectionKind.today
        : !at.isBefore(yesterday)
        ? ThreadSectionKind.yesterday
        : !at.isBefore(weekAgo)
        ? ThreadSectionKind.previous7Days
        : !at.isBefore(monthAgo)
        ? ThreadSectionKind.previous30Days
        : ThreadSectionKind.older;
    (byKind[kind] ??= []).add(thread);
  }
  return [
    for (final kind in ThreadSectionKind.values)
      if (byKind[kind] case final threads?) (kind: kind, threads: threads),
  ];
}

String? sessionFolderPath(Map<String, dynamic> row) {
  for (final key in ['git_repo_root', 'cwd']) {
    final value = row[key];
    if (value is! String || value.trim().isEmpty) continue;
    final path = value.trim();
    if (RegExp(r'^[A-Za-z]:[/\\]$').hasMatch(path)) return path;
    final clean = path.replaceFirst(RegExp(r'[/\\]+$'), '');
    return clean.isEmpty ? path : clean;
  }
  return null;
}

/// The folders the chat list names its sections after: the list folder of
/// each chat that is not pinned. Section headers and an open chat's header
/// line compare against this one set, so a folder gets one name in both.
Set<String> folderLabelUniverse(Iterable<ChatThread> threads) => {
  for (final thread in threads)
    if (!thread.pinned)
      if (thread.folderPath case final String path when path.isNotEmpty) path,
};

typedef FolderThreadSection = ({
  String id,
  String label,
  List<ChatThread> threads,
});

List<FolderThreadSection> groupThreadsByFolder(
  AppLocalizations l10n,
  Iterable<ChatThread> threads,
) {
  final pinned = <ChatThread>[];
  final unassigned = <ChatThread>[];
  final folders = <String, List<ChatThread>>{};
  for (final thread in threads) {
    if (thread.pinned) {
      pinned.add(thread);
    } else if (thread.folderPath case final String path when path.isNotEmpty) {
      (folders[path] ??= []).add(thread);
    } else {
      unassigned.add(thread);
    }
  }
  final labels = folderLabels(folderLabelUniverse(threads));
  return [
    if (pinned.isNotEmpty)
      (id: 'pinned', label: l10n.chatThreadSectionPinned, threads: pinned),
    for (final entry in folders.entries)
      (
        id: 'folder:${entry.key}',
        label: labels[entry.key]!,
        threads: entry.value,
      ),
    if (unassigned.isNotEmpty)
      (
        id: 'no-folder',
        label: l10n.chatThreadSectionNoFolder,
        threads: unassigned,
      ),
  ];
}
