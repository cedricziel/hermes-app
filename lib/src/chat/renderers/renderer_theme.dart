import 'package:material_ui/material_ui.dart';

import '../../theme/hermes_theme.dart';

/// The 1 px hairline of a renderer's panel, plot grid and node outline.
///
/// `ColorScheme.outlineVariant` equals `surfaceContainerHighest` in the light
/// theme and `outline` equals it in the dark one, so either would draw an
/// invisible edge on a renderer's own fill. These two zinc tones stay visible
/// on that fill in their theme.
Color rendererHairline(ColorScheme scheme) =>
    scheme.brightness == Brightness.dark
    ? HermesColors.zinc500
    : HermesColors.zinc400;
