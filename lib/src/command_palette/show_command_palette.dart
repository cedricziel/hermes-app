import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/l10n.dart';
import '../app_lock/app_lock_controller.dart';
import '../auth/auth_controller.dart';
import '../macos/mac_commands.dart';
import '../macos/menu_layout.dart';
import '../navigation/keyboard_shortcut_models.dart';
import '../navigation/keyboard_shortcuts.dart';
import '../telemetry/breadcrumbs.dart';
import '../widgets/route_dismissal.dart';
import 'command_palette_controller.dart';
import 'palette_models.dart';
import 'palette_sources.dart';
import 'widgets/palette_overlay.dart';

/// One open palette: closing it is the same as pressing Escape, and [closed]
/// completes once its route is gone.
class CommandPaletteHandle {
  CommandPaletteHandle._(this._navigator, this._route, this.closed);

  final NavigatorState _navigator;
  final _CommandPaletteRoute _route;
  final Future<void> closed;

  void close() {
    if (!_route.isActive) return;
    if (_route.isCurrent) {
      _navigator.pop();
    } else {
      _navigator.removeRoute(_route);
    }
  }
}

/// Opens the command palette over [context] and returns a handle to it.
///
/// [commands] is the snapshot of what the screen in front offered when it
/// opened; [sources] are the screens' own result sources, registered with
/// [PaletteSourceScope]. Nothing here loads data.
CommandPaletteHandle showCommandPalette(
  BuildContext context, {
  required List<PaletteResult> commands,
  required PaletteSources sources,
}) {
  final l10n = context.l10n;
  final platform = menuPlatformOf(Theme.of(context).platform);
  final entry = menuEntryOf(MacCommand.commandPalette);
  final opening = entry == null
      ? const <ShortcutChord>[]
      : chordsOf(entry, platform, l10n);
  final crumbs = _readOrNull<Breadcrumbs>(context) ?? Breadcrumbs.none;
  crumbs('palette.opened', const {});

  final copy = PaletteCopy(
    fieldLabel: l10n.commandPaletteFieldLabel,
    hint: l10n.commandPaletteHint,
    commands: l10n.commandPaletteGroupCommands,
    destinations: l10n.commandPaletteGroupDestinations,
    chats: l10n.commandPaletteGroupChats,
    content: l10n.commandPaletteGroupContent,
    noResults: l10n.commandPaletteNoResults,
    noResultsHint: l10n.commandPaletteNoResultsHint,
    footer: l10n.commandPaletteFooter,
    count: l10n.commandPaletteCount,
    cut: l10n.commandPaletteCut,
    notAvailable: l10n.commandPaletteNotAvailable,
  );

  final theme = Theme.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = _CommandPaletteRoute(
    commands: commands,
    sources: sources,
    copy: copy,
    openingChords: opening,
    barrier: theme.colorScheme.scrim.withValues(alpha: 0.3),
    reduceMotion: MediaQuery.disableAnimationsOf(context),
  );
  final closed = navigator.push<void>(route);
  return CommandPaletteHandle._(navigator, route, closed);
}

/// The palette's menus follow the platform: the Mac's, the iPad's, or the
/// Windows and Linux chords.
MenuPlatform menuPlatformOf(TargetPlatform platform) => switch (platform) {
  TargetPlatform.macOS => MenuPlatform.mac,
  TargetPlatform.iOS => MenuPlatform.ipad,
  _ => MenuPlatform.desktop,
};

class _CommandPaletteRoute extends PopupRoute<void> {
  _CommandPaletteRoute({
    required this.commands,
    required this.sources,
    required this.copy,
    required this.openingChords,
    required this.barrier,
    required this.reduceMotion,
  });

  final List<PaletteResult> commands;
  final PaletteSources sources;
  final PaletteCopy copy;
  final List<ShortcutChord> openingChords;
  final Color barrier;
  final bool reduceMotion;

  @override
  Color? get barrierColor => barrier;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => copy.fieldLabel;

  @override
  Duration get transitionDuration =>
      reduceMotion ? Duration.zero : const Duration(milliseconds: 100);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => _CommandPalettePage(
    commands: commands,
    sources: sources,
    copy: copy,
    openingChords: openingChords,
    reduceMotion: reduceMotion,
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (reduceMotion) return child;
    return FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, -0.02),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOut)),
        child: child,
      ),
    );
  }
}

class _CommandPalettePage extends StatefulWidget {
  const _CommandPalettePage({
    required this.commands,
    required this.sources,
    required this.copy,
    required this.openingChords,
    required this.reduceMotion,
  });

  final List<PaletteResult> commands;
  final PaletteSources sources;
  final PaletteCopy copy;
  final List<ShortcutChord> openingChords;
  final bool reduceMotion;

  @override
  State<_CommandPalettePage> createState() => _CommandPalettePageState();
}

class _CommandPalettePageState extends State<_CommandPalettePage> {
  late final CommandPaletteController _controller;
  AppLockController? _lock;
  AuthController? _auth;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _controller = CommandPaletteController(
      commands: widget.commands,
      sources: widget.sources,
      copy: widget.copy,
      onRun: _run,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lock = _readOrNull<AppLockController>(context);
    if (!identical(lock, _lock)) {
      _lock?.removeListener(_closeIfCovered);
      _lock = lock;
      _lock?.addListener(_closeIfCovered);
    }
    final auth = _readOrNull<AuthController>(context);
    if (!identical(auth, _auth)) {
      _auth?.removeListener(_closeIfSignedOut);
      _auth = auth;
      _auth?.addListener(_closeIfSignedOut);
    }
    _closeIfCovered();
  }

  @override
  void dispose() {
    _lock?.removeListener(_closeIfCovered);
    _auth?.removeListener(_closeIfSignedOut);
    _controller.dispose();
    super.dispose();
  }

  void _closeIfCovered() {
    if (_lock?.covered ?? false) _close();
  }

  void _closeIfSignedOut() {
    final auth = _auth;
    if (auth == null) return;
    if (auth.state != HermesConnectionState.ready ||
        !auth.protectedRequestsAllowed) {
      _close();
    }
  }

  void _close() {
    if (_closing || !mounted) return;
    _closing = true;
    dismissRoute(context);
  }

  void _run(PaletteResult result) {
    if (_closing) return;
    // A tap can land while the route is closing: the row is still in the tree
    // during the reverse transition.
    if (ModalRoute.of(context)?.isActive != true) return;
    final crumbs = _readOrNull<Breadcrumbs>(context) ?? Breadcrumbs.none;
    crumbs('palette.run', {
      'kind': result.kind.name,
      'index': switch (_controller.view.rows.indexOf(result)) {
        final index when index <= 0 => '0',
        1 || 2 => '1-2',
        3 || 4 || 5 => '3-5',
        _ => '6+',
      },
    });
    final run = result.onRun;
    _close();
    run?.call();
  }

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => PaletteOverlay(
        view: _controller.view,
        copy: widget.copy,
        openingChords: widget.openingChords,
        onQueryChanged: _controller.setQuery,
        onMove: _controller.move,
        onSelect: (index) {
          _controller.select(index);
          _controller.runAt(index);
        },
        onRun: _controller.runSelected,
        onClose: _close,
      ),
    ),
  );
}

T? _readOrNull<T extends Object>(BuildContext context) {
  try {
    return context.read<T>();
  } on ProviderNotFoundException {
    return null;
  }
}
