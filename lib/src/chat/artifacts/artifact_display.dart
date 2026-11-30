import 'package:flutter/widgets.dart';

import '../../../l10n/l10n.dart';
import 'artifact_index.dart';

/// The kind as a short label the card and the viewer show.
String artifactKindLabel(BuildContext context, ArtifactKind kind) =>
    switch (kind) {
      ArtifactKind.html => context.l10n.chatArtifactKindHtml,
      ArtifactKind.svg => context.l10n.chatArtifactKindSvg,
      ArtifactKind.code => context.l10n.chatArtifactKindCode,
    };

/// The title the card and the viewer show: what the artifact names, else a
/// fixed name for its kind.
String artifactDisplayTitle(BuildContext context, Artifact artifact) =>
    artifact.title ??
    switch (artifact.kind) {
      ArtifactKind.html => context.l10n.chatArtifactUntitledHtml,
      ArtifactKind.svg => context.l10n.chatArtifactUntitledSvg,
      ArtifactKind.code => context.l10n.chatArtifactUntitledCode,
    };

/// The extension a saved artifact takes, from its kind.
String artifactFileExtension(ArtifactKind kind) => switch (kind) {
  ArtifactKind.html => 'html',
  ArtifactKind.svg => 'svg',
  ArtifactKind.code => 'txt',
};

/// The file name an untitled artifact is saved as, before its extension: a
/// fixed word, not shown anywhere, so it is not a translatable string.
const kUntitledArtifactFileName = 'artifact';

/// A file name for a saved artifact: a slug of its title and its kind's
/// extension. Never derived from anything but the artifact.
String artifactFileName(Artifact artifact) {
  final source = artifact.title ?? kUntitledArtifactFileName;
  final slug = source
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  final trimmed = slug.length > 60 ? slug.substring(0, 60) : slug;
  final base = trimmed.isEmpty ? 'artifact' : trimmed;
  return '$base.${artifactFileExtension(artifact.kind)}';
}
