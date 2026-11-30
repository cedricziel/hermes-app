import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_localizations.dart';

/// A renderer in the width and text size a transcript gives it, under the
/// app's own theme. The caller sets the width so a test can use the 320 pt
/// phone size the design is checked at.
Widget rendererHost(
  Widget child, {
  double width = 390,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  Locale? locale,
}) {
  return MaterialApp(
    theme: brightness == Brightness.dark
        ? buildHermesDarkTheme()
        : buildHermesLightTheme(),
    themeAnimationDuration: Duration.zero,
    locale: locale,
    localizationsDelegates: kTestLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (_, child) => AppThemeScopes(child: child!),
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(width, 800),
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(
        body: SingleChildScrollView(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    ),
  );
}
