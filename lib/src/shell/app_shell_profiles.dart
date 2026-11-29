part of 'app_shell.dart';

extension _AppShellProfiles on _AppShellState {
  Future<void> _switchProfile(String name) async {
    final switched = await _chatProfiles?.switchTo(name) ?? false;
    if (switched || !mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Could not switch profile')));
  }

  /// The profile switcher above the destinations of a Mac sidebar.
  Widget? _profileSwitcher() {
    final profiles = _chatProfiles;
    if (profiles == null) return null;
    return ListenableBuilder(
      listenable: profiles,
      builder: (context, _) => MacProfileSwitcher(
        profiles: profiles.profiles,
        current: profiles.current,
        onSwitch: _switchProfile,
        onNewProfile: () {
          // The switcher shows on every destination: the one in front when
          // the command runs is the one the refusal belongs to.
          final origin = _current;
          final auth = _auth;
          final stamp = auth?.sessionStamp;
          unawaited(
            createProfile(
              context,
              profiles.create,
              // The destination it was opened on, and the session it was
              // opened under: a signed-out app, or one whose session expired
              // and recovered, shows no create's answer.
              isShown: () =>
                  _current == origin &&
                  _authorizedOwner &&
                  (auth == null || auth.holdsSession(stamp!)),
            ),
          );
        },
        onManage: () => _select(_Destination.profiles),
      ),
    );
  }
}
