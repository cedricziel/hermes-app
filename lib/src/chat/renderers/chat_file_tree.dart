import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../theme/app_icons.dart';
import '../../theme/hermes_theme.dart';
import '../../widgets/middle_ellipsis.dart';

/// One changed path and its churn, as a tool result reports it.
@immutable
class ChatFileChange {
  const ChatFileChange({required this.path, this.added = 0, this.removed = 0});

  final String path;
  final int added;
  final int removed;
}

/// One row of a [ChatFileTreeModel]: a folder, a file or an untrusted path.
@immutable
class ChatFileTreeEntry {
  const ChatFileTreeEntry.folder({
    required this.name,
    required this.added,
    required this.removed,
    required this.children,
  }) : isFolder = true,
       untrusted = false;

  const ChatFileTreeEntry.file({
    required this.name,
    required this.added,
    required this.removed,
  }) : isFolder = false,
       untrusted = false,
       children = const [];

  const ChatFileTreeEntry.untrusted({
    required this.name,
    required this.added,
    required this.removed,
  }) : isFolder = false,
       untrusted = true,
       children = const [];

  final String name;
  final bool isFolder;

  /// A path that is absolute, `~`-led, drive-lettered or contains `..`.
  final bool untrusted;

  /// The churn of a file, or the sum of a folder's files.
  final int added;
  final int removed;

  final List<ChatFileTreeEntry> children;
}

/// A tree built from a flat changed-path list, with the limits that keep an
/// untrusted or huge result from taking over the transcript.
///
/// Paths are text only: nothing here reads a file or asks a server. A path
/// that could escape a root stays out of the tree and is kept for an untrusted
/// row, and the first 300 rows within 12 levels are shown; the rest is counted.
@immutable
class ChatFileTreeModel {
  const ChatFileTreeModel._({
    required this.roots,
    required this.untrusted,
    required this.shownFiles,
    required this.omittedCount,
    required this.added,
    required this.removed,
  });

  factory ChatFileTreeModel.fromChanges(List<ChatFileChange> changes) {
    final files = <String, ChatFileChange>{};
    final untrusted = <String, ChatFileChange>{};
    var omitted = 0;
    var added = 0;
    var removed = 0;
    for (final change in changes) {
      final additions = math.max(0, change.added);
      final deletions = math.max(0, change.removed);
      added += additions;
      removed += deletions;
      final original = change.path.trim();
      final segments = _segmentsOf(original);
      if (segments != null) {
        final key = segments.join('/');
        final existing = files[key];
        if (existing != null) {
          files[key] = ChatFileChange(
            path: key,
            added: existing.added + additions,
            removed: existing.removed + deletions,
          );
          continue;
        }
        if (files.length + untrusted.length >= maxPaths ||
            segments.length > maxDepth) {
          omitted++;
          continue;
        }
        files[key] = ChatFileChange(
          path: key,
          added: additions,
          removed: deletions,
        );
        continue;
      }
      final existing = untrusted[original];
      if (existing != null) {
        untrusted[original] = ChatFileChange(
          path: original,
          added: existing.added + additions,
          removed: existing.removed + deletions,
        );
        continue;
      }
      if (files.length + untrusted.length >= maxPaths) {
        omitted++;
        continue;
      }
      untrusted[original] = ChatFileChange(
        path: original,
        added: additions,
        removed: deletions,
      );
    }

    final root = _Folder('');
    for (final change in files.values) {
      final segments = change.path.split('/');
      var folder = root;
      for (var i = 0; i < segments.length - 1; i++) {
        folder = folder.child(segments[i]);
      }
      folder.files.add(change);
    }
    return ChatFileTreeModel._(
      roots: _childrenOf(root),
      untrusted: [
        for (final change in untrusted.values)
          ChatFileTreeEntry.untrusted(
            name: change.path,
            added: change.added,
            removed: change.removed,
          ),
      ],
      shownFiles: files.length,
      omittedCount: omitted,
      added: added,
      removed: removed,
    );
  }

  /// The most path rows the widget shows, untrusted rows included.
  static const int maxPaths = 300;

  /// The deepest path the tree keeps; deeper paths are counted as omitted.
  static const int maxDepth = 12;

  final List<ChatFileTreeEntry> roots;
  final List<ChatFileTreeEntry> untrusted;

  /// File rows inside [roots], not counting folders.
  final int shownFiles;

  /// Input paths left out by [maxPaths] or [maxDepth].
  final int omittedCount;

  /// The churn of every input row, including the ones left out.
  final int added;
  final int removed;

  int get totalFiles => shownFiles + untrusted.length + omittedCount;

  bool get isEmpty => roots.isEmpty && untrusted.isEmpty && omittedCount == 0;

  static final RegExp _driveLetter = RegExp(r'^[A-Za-z]:');

  /// The trusted segments of [path], or null when it is not a path under a
  /// root: absolute, `~`-led, drive-lettered or containing a `..` segment.
  static List<String>? _segmentsOf(String path) {
    final text = path.replaceAll('\\', '/');
    if (text.isEmpty) return null;
    if (text.startsWith('/') || text.startsWith('~')) return null;
    if (_driveLetter.hasMatch(text)) return null;
    final segments = <String>[];
    for (final part in text.split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') return null;
      segments.add(part);
    }
    return segments.isEmpty ? null : segments;
  }

  static List<ChatFileTreeEntry> _childrenOf(_Folder folder) {
    final children = <ChatFileTreeEntry>[
      for (final child in folder.folders.values) _folderEntry(child),
      for (final file in folder.files)
        ChatFileTreeEntry.file(
          name: file.path.split('/').last,
          added: file.added,
          removed: file.removed,
        ),
    ]..sort(_compare);
    return children;
  }

  static ChatFileTreeEntry _folderEntry(_Folder folder) {
    final children = _childrenOf(folder);
    var added = 0;
    var removed = 0;
    for (final child in children) {
      added += child.added;
      removed += child.removed;
    }
    return ChatFileTreeEntry.folder(
      name: folder.name,
      added: added,
      removed: removed,
      children: children,
    );
  }

  static int _compare(ChatFileTreeEntry a, ChatFileTreeEntry b) {
    if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
    final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return byName != 0 ? byName : a.name.compareTo(b.name);
  }
}

class _Folder {
  _Folder(this.name);

  final String name;
  final Map<String, _Folder> folders = {};
  final List<ChatFileChange> files = [];

  _Folder child(String name) => folders.putIfAbsent(name, () => _Folder(name));
}

/// A flat changed-path result drawn as a folder tree, with per-file churn, a
/// summary and a separate list for paths that would escape the root.
///
/// Takes plain changes; no controller, no repository and no network.
class ChatFileTree extends StatelessWidget {
  const ChatFileTree({super.key, required this.changes});

  final List<ChatFileChange> changes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.hermesColors;
    final l10n = context.l10n;
    final model = ChatFileTreeModel.fromChanges(changes);
    final labelStyle = (theme.textTheme.labelSmall ?? const TextStyle())
        .copyWith(color: colors.subtleText);
    final folderStyle = (theme.textTheme.bodyMedium ?? const TextStyle())
        .copyWith(fontWeight: FontWeight.w600);
    if (model.isEmpty) {
      return _FilesPanel(
        child: Text(
          l10n.chatRenderersFilesEmpty,
          style: labelStyle,
          textAlign: TextAlign.center,
        ),
      );
    }

    final rows = <Widget>[];
    void addRows(ChatFileTreeEntry entry, int depth) {
      rows.add(_TreeRow(entry: entry, depth: depth));
      for (final child in entry.children) {
        addRows(child, depth + 1);
      }
    }

    for (final entry in model.roots) {
      addRows(entry, 0);
    }
    return _FilesPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l10n.chatRenderersFilesSummary(
              model.totalFiles,
              model.added,
              model.removed,
            ),
            style: folderStyle,
          ),
          const SizedBox(height: 6),
          ...rows,
          if (model.omittedCount > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                l10n.chatRenderersFilesOmitted(model.omittedCount),
                style: labelStyle,
              ),
            ),
          if (model.untrusted.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              child: Row(
                children: [
                  AppIcon(AppIcons.warning, size: 15, color: colors.warning),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      l10n.chatRenderersFilesUntrusted(model.untrusted.length),
                      style: (theme.textTheme.bodySmall ?? const TextStyle())
                          .copyWith(
                            color: colors.warning,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                ],
              ),
            ),
            for (final entry in model.untrusted)
              _TreeRow(
                entry: entry,
                depth: 0,
                untrustedLabel: l10n.chatRenderersFilesUnnamed,
              ),
          ],
        ],
      ),
    );
  }
}

class _TreeRow extends StatelessWidget {
  const _TreeRow({
    required this.entry,
    required this.depth,
    this.untrustedLabel,
  });

  final ChatFileTreeEntry entry;
  final int depth;
  final String? untrustedLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.hermesColors;
    final l10n = context.l10n;
    final scheme = theme.colorScheme;
    final untrusted = entry.untrusted;
    final rawName = entry.name.trim().isEmpty
        ? (untrustedLabel ?? '')
        : entry.name;
    final nameStyle = (theme.textTheme.bodyMedium ?? const TextStyle())
        .copyWith(
          fontWeight: entry.isFolder ? FontWeight.w600 : FontWeight.w400,
          color: untrusted ? colors.warning : scheme.onSurface,
        );
    return Padding(
      padding: EdgeInsets.only(left: depth * 16.0, bottom: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: AppIcon(
              untrusted
                  ? AppIcons.warning
                  : entry.isFolder
                  ? AppIcons.folder
                  : AppIcons.file,
              size: 15,
              color: untrusted ? colors.warning : colors.subtleText,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: MiddleEllipsisText(rawName, maxLines: 1, style: nameStyle),
          ),
          if (entry.added > 0 || entry.removed > 0)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: _Churn(
                added: entry.added,
                removed: entry.removed,
                addedLabel: l10n.chatRenderersFilesAdded,
                removedLabel: l10n.chatRenderersFilesRemoved,
              ),
            ),
        ],
      ),
    );
  }
}

class _Churn extends StatelessWidget {
  const _Churn({
    required this.added,
    required this.removed,
    required this.addedLabel,
    required this.removedLabel,
  });

  final int added;
  final int removed;
  final String Function(int count) addedLabel;
  final String Function(int count) removedLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.hermesColors;
    final addedStyle = (theme.textTheme.labelSmall ?? const TextStyle())
        .copyWith(color: colors.success);
    final removedStyle = (theme.textTheme.labelSmall ?? const TextStyle())
        .copyWith(color: theme.colorScheme.error);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (added > 0)
          Text('+$added', style: addedStyle, semanticsLabel: addedLabel(added)),
        if (added > 0 && removed > 0) const SizedBox(width: 6),
        if (removed > 0)
          Text(
            '−$removed',
            style: removedStyle,
            semanticsLabel: removedLabel(removed),
          ),
      ],
    );
  }
}

class _FilesPanel extends StatelessWidget {
  const _FilesPanel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(kHermesRadius),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(padding: const EdgeInsets.all(12), child: child),
    );
  }
}
