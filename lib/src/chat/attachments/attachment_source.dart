import 'package:flutter/widgets.dart';

import '../../share/shared_item.dart';

/// Where the user can attach something from.
enum AttachOrigin { files, photos, camera }

/// Why an origin could not deliver; the view words it.
enum AttachmentUnavailableReason { camera }

/// Thrown when an origin cannot deliver, for example a denied camera.
class AttachmentUnavailable implements Exception {
  const AttachmentUnavailable(this.reason);

  final AttachmentUnavailableReason reason;

  @override
  String toString() => 'AttachmentUnavailable: ${reason.name}';
}

/// Everything that can produce a [SharedFile] for the composer other than the
/// share sheet. It hides the plugins, so the chat only sees files.
abstract interface class AttachmentSource {
  /// The entries of the attach menu, in order.
  List<AttachOrigin> get origins;

  /// Whether the platform lets the user drop files onto the chat.
  bool get acceptsDrops;

  /// Lets the user choose from [origin]. Empty when they cancel. Throws
  /// [AttachmentUnavailable] when the origin cannot be used.
  Future<List<SharedFile>> pick(AttachOrigin origin);

  /// Whether the clipboard may hold an image or files, answered without
  /// reading them: on iOS a read asks the user first.
  Future<bool> hasFilesToPaste();

  /// The image or the files on the clipboard, or empty when it holds neither.
  /// Asks [hasFilesToPaste] itself where a read would prompt.
  Future<List<SharedFile>> pasted();

  /// The image a keyboard inserted into the composer, kept as a file.
  Future<List<SharedFile>> inserted(KeyboardInsertedContent content);

  /// Wraps [child] so files dragged over it report through [onHover] and files
  /// dropped on it through [onDrop]. Returns [child] where drops are not
  /// supported.
  Widget dropTarget({
    required Widget child,
    required ValueChanged<bool> onHover,
    required ValueChanged<List<SharedFile>> onDrop,
  });
}
