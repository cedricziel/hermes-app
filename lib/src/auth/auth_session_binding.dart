import 'auth_controller.dart';
import '../profiles/session_binding.dart';

/// [SessionBinding] over the signed-in session: the owner, the expiries seen
/// and whether protected requests may go now.
class AuthSessionBinding implements SessionBinding {
  const AuthSessionBinding(this.auth);

  final AuthController auth;

  @override
  Object capture() => auth.sessionStamp;

  @override
  bool holds(Object stamp) =>
      stamp is ({int owner, int expiry}) && auth.holdsSession(stamp);
}
