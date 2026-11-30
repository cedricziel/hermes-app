import 'package:flutter/widgets.dart';

import 'palette_models.dart';

/// One screen's contribution to the palette. A source reports only what its
/// screen already holds: the palette never asks it to load anything.
abstract class PaletteSource {
  const PaletteSource();

  /// A fixed identifier; never shown and never recorded.
  String get id;

  PaletteGroupKind get group;

  /// One line saying how to add this source's rows, shown when [loaded] is
  /// false.
  String notLoadedHint();

  bool get loaded => true;

  /// Notifies when the screen's data changes while the palette is open.
  Listenable? get changes => null;

  /// Whether this source is still waiting for an answer (the chat search).
  bool get loading => false;

  /// The rows matching [query], at most [cap] of them. Runs on every
  /// keystroke, so it walks in-memory lists only.
  List<PaletteResult> search(String query);

  /// Told about every query while the palette is open, for a source that
  /// searches over the network.
  void onQueryChanged(String query) {}

  /// The most rows this source adds to its group.
  int get cap => 10;

  /// Called when the palette opens and closes, for a source that keeps live
  /// state (the chat search).
  void start() {}

  void end() {}
}

/// The sources the screens of the signed-in shell registered, in registration
/// order.
class PaletteSources extends ChangeNotifier {
  final _sources = <PaletteSource>[];

  List<PaletteSource> get sources => List.unmodifiable(_sources);

  void register(PaletteSource source) {
    if (_sources.contains(source)) return;
    _sources.add(source);
    notifyListeners();
  }

  void unregister(PaletteSource source) {
    if (_sources.remove(source)) notifyListeners();
  }

  Iterable<PaletteSource> inGroup(PaletteGroupKind group) =>
      _sources.where((source) => source.group == group);
}

/// Provides [PaletteSources] to the screens below, which register their own
/// source with [ProvidesPaletteSource].
///
/// A plain [InheritedWidget], not an [InheritedNotifier]: a screen registers
/// from `didChangeDependencies`, which runs in the build phase, and a
/// notification there would mark the scope's element for a rebuild during
/// build. The palette's controller listens to the registry itself.
class PaletteSourceScope extends InheritedWidget {
  const PaletteSourceScope({
    super.key,
    required this.sources,
    required super.child,
  });

  final PaletteSources sources;

  static PaletteSources? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PaletteSourceScope>()?.sources;

  @override
  bool updateShouldNotify(PaletteSourceScope oldWidget) =>
      sources != oldWidget.sources;
}

/// Registers [source] while it is mounted and disposes it with itself. Swap
/// the source in place of rebuilding it on every build; a source created in
/// `initState` is the usual case.
class ProvidesPaletteSource extends StatefulWidget {
  const ProvidesPaletteSource({
    super.key,
    required this.source,
    required this.child,
  });

  final PaletteSource source;
  final Widget child;

  @override
  State<ProvidesPaletteSource> createState() => _ProvidesPaletteSourceState();
}

class _ProvidesPaletteSourceState extends State<ProvidesPaletteSource> {
  PaletteSources? _registry;
  PaletteSource? _registered;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final registry = PaletteSourceScope.maybeOf(context);
    if (registry != _registry) {
      _unregister();
      _registry = registry;
      _sync();
    } else {
      _sync();
    }
  }

  @override
  void didUpdateWidget(ProvidesPaletteSource oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) {
      _unregister();
      _sync();
    }
  }

  void _sync() {
    final registry = _registry;
    if (registry == null) return;
    if (identical(_registered, widget.source)) return;
    _unregister();
    registry.register(widget.source);
    _registered = widget.source;
  }

  void _unregister() {
    final source = _registered;
    _registered = null;
    if (source != null) _registry?.unregister(source);
  }

  @override
  void dispose() {
    _unregister();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
