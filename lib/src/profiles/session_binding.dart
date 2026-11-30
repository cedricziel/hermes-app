/// Binds an answer to the session a request was made under, without the
/// widget layer knowing what a session is.
///
/// A create opens a form first: the session can end and recover while the form
/// is up, so the stamp is taken when the request is submitted, not when the
/// form opens.
abstract interface class SessionBinding {
  /// The session now, as an opaque token.
  Object capture();

  /// Whether [stamp] is still the session a request was made under.
  bool holds(Object stamp);
}
