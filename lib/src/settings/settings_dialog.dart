import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../l10n/l10n.dart';
import '../app_lock/app_lock_controller.dart';
import '../app_lock/app_lock_dialog.dart';
import '../auth/auth_controller.dart';
import '../chat/reasoning_settings.dart';
import '../macos/menu_bar_extra/menu_bar_extra_settings.dart';
import '../macos/menu_bar_extra/widgets/menu_bar_item_section.dart';
import '../navigation/desktop_menu_bar_settings.dart';
import '../navigation/keyboard_shortcuts.dart';
import '../navigation/widgets/desktop_menu_bar_section.dart';
import '../notifications/notification_settings.dart';
import '../notifications/notifications_dialog.dart';
import '../quick_panel/global_shortcut.dart';
import '../quick_panel/widgets/quick_panel_shortcut_row.dart';
import '../spotlight/spotlight_dialog.dart';
import '../spotlight/spotlight_settings.dart';
import '../voice/calls/portable_call_settings.dart';
import '../voice/dictation_dialog.dart';
import '../voice/dictation_settings.dart';
import '../voice/portable_calls_dialog.dart';
import '../widgets/dialog_presentation.dart';
import '../widgets/grouped_dialog.dart';
import '../widgets/grouped_list.dart';
import 'about_dialog.dart';
import 'appearance_dialog.dart';
import 'theme_controller.dart';

enum _Setting {
  appearance,
  notifications,
  dictation,
  voiceCalls,
  spotlight,
  appLock,
  keyboardShortcuts,
  about,
  changeServer;

  String label(AppLocalizations l10n) => switch (this) {
    appearance => l10n.settingsAppearanceTitle,
    notifications => l10n.settingsNotifications,
    dictation => l10n.settingsDictation,
    voiceCalls => l10n.settingsVoiceCalls,
    spotlight => l10n.settingsSpotlight,
    appLock => l10n.settingsAppLock,
    keyboardShortcuts => l10n.navigationKeyboardShortcutsTitle,
    about => l10n.settingsAboutHermes,
    changeServer => l10n.settingsChangeServer,
  };
}

/// The app's settings in one place, for the Mac account menu's "Settings…":
/// each entry opens the dialog the sidebar's account menu opens elsewhere.
Future<void> showSettingsDialog(BuildContext context) async {
  final l10n = context.l10n;
  String onOff(bool on) => on ? l10n.commonOn : l10n.commonOff;
  final values = {
    _Setting.appearance: _read<ThemeController>(
      context,
      (theme) => themeModeLabel(l10n, theme.mode),
    ),
    _Setting.notifications: _read<NotificationSettings>(
      context,
      (settings) => onOff(settings.enabled),
    ),
    _Setting.dictation: _read<DictationSettings>(
      context,
      (settings) => switch (settings.engine) {
        DictationEngine.hermes => l10n.settingsDictationEngineHermes,
        DictationEngine.device => l10n.settingsDictationEngineDevice,
      },
    ),
    _Setting.voiceCalls: _read<PortableCallSettings>(
      context,
      (settings) => onOff(settings.enabled),
    ),
    _Setting.spotlight: _read<SpotlightSettings>(
      context,
      (settings) => onOff(settings.enabled),
    ),
    _Setting.appLock: _read<AppLockController>(
      context,
      (lock) => onOff(lock.enabled),
    ),
  };
  // Provided only on a Mac, where the shortcut exists.
  final shortcut = _maybeRead<GlobalShortcut?>(context);
  final menuBar = MenuBarExtraSettings.offered
      ? _maybeRead<MenuBarExtraSettings>(context)
      : null;
  final desktopMenuBar =
      DesktopMenuBarSettings.offeredOn(Theme.of(context).platform)
      ? _maybeRead<DesktopMenuBarSettings>(context)
      : null;
  final callSettings = _maybeRead<PortableCallSettings>(context);
  final reasoning = _maybeRead<ReasoningSettings>(context);
  final hasShortcutsPage = switch (Theme.of(context).platform) {
    TargetPlatform.macOS ||
    TargetPlatform.windows ||
    TargetPlatform.linux => true,
    _ => false,
  };
  final picked = await showAppDialog<_Setting>(
    context: context,
    builder: (context) {
      GroupedRow row(_Setting setting) => GroupedRow(
        wrapWhenStacked: true,
        key: ValueKey('setting-${setting.name}'),
        title: setting.label(l10n),
        titleMaxLines: values[setting] == null ? 2 : 1,
        value: values[setting],
        onTap: () => Navigator.of(context).pop(setting),
      );
      return GroupedDialog(
        title: l10n.settingsTitle,
        children: [
          GroupedSection(
            children: [
              row(_Setting.appearance),
              row(_Setting.notifications),
              if (DictationSettings.offered) row(_Setting.dictation),
              if (PortableCallSettings.offeredOn(defaultTargetPlatform) &&
                  callSettings != null)
                row(_Setting.voiceCalls),
              if (shortcut != null) QuickPanelShortcutRow(shortcut: shortcut),
              if (SpotlightSettings.offered) row(_Setting.spotlight),
              row(_Setting.appLock),
            ],
          ),
          if (reasoning != null) _reasoningSection(l10n, reasoning),
          if (menuBar != null)
            ListenableBuilder(
              listenable: menuBar,
              builder: (context, _) => MenuBarItemSection(
                value: menuBar.enabled,
                onChanged: menuBar.setEnabled,
              ),
            ),
          if (desktopMenuBar != null)
            ListenableBuilder(
              listenable: desktopMenuBar,
              builder: (context, _) => DesktopMenuBarSection(
                value: desktopMenuBar.enabled,
                onChanged: desktopMenuBar.setEnabled,
              ),
            ),
          GroupedSection(
            children: [
              // Where a keyboard is the usual way in: the Mac, Windows, Linux.
              if (hasShortcutsPage) row(_Setting.keyboardShortcuts),
              row(_Setting.about),
              row(_Setting.changeServer),
            ],
          ),
        ],
      );
    },
  );
  if (picked == null || !context.mounted) return;
  switch (picked) {
    case _Setting.appearance:
      await showAppearanceDialog(context);
    case _Setting.notifications:
      await showNotificationsDialog(context);
    case _Setting.dictation:
      await showDictationDialog(context);
    case _Setting.voiceCalls:
      await showPortableCallsDialog(context);
    case _Setting.spotlight:
      await showSpotlightDialog(context);
    case _Setting.appLock:
      await showAppLockDialog(context);
    case _Setting.keyboardShortcuts:
      await showKeyboardShortcuts(context);
    case _Setting.about:
      await showAppAboutDialog(context);
    case _Setting.changeServer:
      await context.read<AuthController>().changeServer();
  }
}

/// The reasoning switch and what it does, for the settings dialog and the
/// account menus below the Mac, which list each settings page instead of
/// opening that dialog.
Widget _reasoningSection(AppLocalizations l10n, ReasoningSettings settings) =>
    ListenableBuilder(
      listenable: settings,
      builder: (context, _) => GroupedSection(
        footer: l10n.settingsReasoningStreamFooter,
        children: [
          GroupedSwitchRow(
            key: const Key('stream-reasoning'),
            title: l10n.settingsReasoningStreamTitle,
            value: settings.enabled,
            onChanged: settings.setEnabled,
          ),
        ],
      ),
    );

/// The reasoning switch on its own, for the account menus below the Mac.
Future<void> showReasoningDialog(BuildContext context) {
  final settings = context.read<ReasoningSettings>();
  final l10n = context.l10n;
  return showAppDialog<void>(
    context: context,
    builder: (_) => ChangeNotifierProvider.value(
      value: settings,
      child: GroupedDialog(
        title: l10n.settingsReasoning,
        children: [_reasoningSection(l10n, settings)],
      ),
    ),
  );
}

/// What [describe] says about the provided [T], or null where there is none.
String? _read<T>(BuildContext context, String Function(T value) describe) =>
    switch (_maybeRead<T>(context)) {
      final T value? => describe(value),
      _ => null,
    };

T? _maybeRead<T>(BuildContext context) {
  try {
    return context.read<T>();
  } on ProviderNotFoundException {
    return null;
  }
}
