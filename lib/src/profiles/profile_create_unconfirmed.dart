/// The dashboard answered a create without saying it made the profile, so
/// nothing may be published and the request is never sent again.
class ProfileCreateUnconfirmed implements Exception {
  const ProfileCreateUnconfirmed();
}
