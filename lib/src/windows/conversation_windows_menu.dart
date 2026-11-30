import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../l10n/l10n.dart';
import '../chat/widgets/thread_actions_menu.dart';
import '../macos/edit_menu_state.dart';
import '../macos/mac_commands.dart';
import 'conversation_windows.dart';

/// Hooks the open conversation windows into the Mac menu bar: lists them in
/// the Window menu, and while one of them is key sends the window and chat
/// commands (⌘W, ⇧⌘P, ⌘0, Rename, Archive, …) to it instead of the main
/// window. The menu bar belongs to the main engine, so this runs there.
class ConversationWindowsMenu extends StatelessWidget {
  const ConversationWindowsMenu({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    ConversationWindows? windows;
    try {
      windows = context.watch<ConversationWindows?>();
    } on ProviderNotFoundException {
      windows = null;
    }
    if (windows == null) return child;
    MacCommandScope.registryOf(context)?.windows = [
      for (final window in windows.windows)
        MacWindowEntry(
          id: window.windowId,
          title: window.args.title,
          onSelect: () => windows!.focus(window.windowId),
        ),
    ];
    final key = windows.keyWindow;
    // A conversation window or the quick panel is key: the Edit items would
    // follow this engine's focus, which is the main window behind.
    try {
      context.read<EditMenuState>().suspended =
          windows.keyWindowId != null || windows.quickPanelKey;
    } on ProviderNotFoundException {
      // No Mac menu bar above: nothing to turn off.
    }
    MacCommandHandler run(ThreadAction action, {String? title}) =>
        MacCommandHandler(() => windows!.runInKeyWindow(action), title: title);
    // The quick panel is a window of its own with no commands: while it is
    // key it takes the palette's item away from the main window behind it, as
    // the menu bar's other items are routed to the key window.
    return MacCommandScope(
      priority: 3,
      commands: windows.quickPanelKey
          ? {
              MacCommand.commandPalette: const MacCommandHandler(null),
              // The quick panel offers no Find either.
              MacCommand.findInConversation: const MacCommandHandler(null),
            }
          : const {},
      child: MacCommandScope(
        priority: 2,
        commands: key == null
            ? const {}
            : {
                MacCommand.closeWindow: MacCommandHandler(
                  windows.closeKeyWindow,
                ),
                MacCommand.showMainWindow: MacCommandHandler(
                  windows.showMainWindow,
                ),
                MacCommand.openInNewWindow: const MacCommandHandler(null),
                // A settings page in the main window stays put.
                MacCommand.back: const MacCommandHandler(null),
                MacCommand.forward: const MacCommandHandler(null),
                // Pages of the main window: the window has none to reload or
                // step through.
                MacCommand.reload: const MacCommandHandler(null),
                MacCommand.enclosingFolder: const MacCommandHandler(null),
                MacCommand.previousChange: const MacCommandHandler(null),
                MacCommand.nextChange: const MacCommandHandler(null),
                MacCommand.pinThread: run(
                  ThreadAction.pin,
                  title: key.pinned
                      ? context.l10n.macosMenuUnpin
                      : context.l10n.macosMenuPin,
                ),
                MacCommand.renameThread: run(ThreadAction.rename),
                MacCommand.copyTranscript: run(ThreadAction.copyTranscript),
                // Present in the menu bar, disabled without a profile and while
                // the window's own export runs (the window reports it).
                MacCommand.exportThread:
                    key.args.profile == null || key.exportBusy
                    ? const MacCommandHandler(null)
                    : run(ThreadAction.exportJson),
                // A conversation window holds no checkpoint or context
                // controllers, so the main window's chat is not compressed
                // from it.
                MacCommand.compress: const MacCommandHandler(null),
                MacCommand.archiveThread: run(ThreadAction.archive),
                MacCommand.deleteThread: run(ThreadAction.delete),
                // Files is not offered in a conversation window: it has no
                // session of its own to close the page with on a lock or an
                // expired session.
                MacCommand.showFiles: const MacCommandHandler(null),
                // The window holds no session to move a chat with.
                MacCommand.changeFolder: const MacCommandHandler(null),
                // Nor a session to open the original of a branch with.
                MacCommand.openParentChat: const MacCommandHandler(null),
                // A conversation window starts no palette.
                MacCommand.commandPalette: const MacCommandHandler(null),
                // The window finds in its own loaded messages.
                MacCommand.findInConversation: MacCommandHandler(
                  windows.toggleKeyWindowFind,
                ),
                MacCommand.toggleInspector: MacCommandHandler(
                  windows.toggleKeyWindowInspector,
                  title: context.l10n.chatActivityInspectorShow,
                ),
              },
        child: child,
      ),
    );
  }
}
