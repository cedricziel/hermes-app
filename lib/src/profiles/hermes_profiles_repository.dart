import 'package:dio/dio.dart' show CancelToken;
import 'package:hermes_api/hermes_api.dart';

import 'profile_create_unconfirmed.dart';
import 'profile_resolver.dart';

class HermesProfile {
  const HermesProfile({
    required this.name,
    this.displayName = '',
    this.description = '',
    this.model,
    this.skillCount = 0,
    this.path,
  });

  final String name;
  final String displayName;
  final String description;
  final String? model;
  final int skillCount;

  /// The profile's Hermes home on the server.
  final String? path;

  String get label => displayName.isNotEmpty ? displayName : name;
}

/// What `GET /api/profiles/active` answers: the sticky default and the
/// profile the running dashboard is scoped to.
typedef ActiveProfile = ({String active, String current});

class ProfilesOverview {
  const ProfilesOverview({
    required this.profiles,
    required this.active,
    required this.current,
  });

  final List<HermesProfile> profiles;

  /// The sticky default that new CLI invocations pick up.
  final String active;

  /// The profile the running dashboard is scoped to.
  final String current;
}

/// Reads and switches Hermes profiles through the generated [DefaultApi].
///
/// The profile routes declare no response schema in the spec, so the
/// envelopes (`{"profiles": [...]}`, `{"active", "current"}`) are parsed by
/// hand, skipping rows that don't fit.
class HermesProfilesRepository {
  HermesProfilesRepository(this._api);

  final DefaultApi _api;

  /// Where a chat with no profile works; see [ProfileResolver]. One per
  /// repository, so one per connection.
  late final ProfileResolver resolver = ProfileResolver(loadActive);

  Future<ActiveProfile> loadActive() async {
    final response = await _api.getActiveProfileEndpointApiProfilesActiveGet();
    final body = response.data is Map ? response.data as Map : const {};
    final active = body['active'] as String? ?? '';
    return (active: active, current: body['current'] as String? ?? active);
  }

  Future<ProfilesOverview> load() async {
    final profiles = await list();
    final (:active, :current) = await loadActive();
    return ProfilesOverview(
      profiles: profiles,
      active: active,
      current: current,
    );
  }

  /// The profiles on the server, without which one is active.
  Future<List<HermesProfile>> list({CancelToken? cancelToken}) async {
    final response = await _api.listProfilesEndpointApiProfilesGet(
      cancelToken: cancelToken,
    );
    // A 2xx without the envelope is not an empty list: a sign-in page or a
    // proxy can answer one, and reading it as empty would erase what is known.
    final rows = switch (response.data) {
      {'profiles': final List<dynamic> rows} => rows,
      _ => throw const ProfileListUnrecognized(),
    };
    return [
      for (final row in rows.whereType<Map<String, dynamic>>())
        if (row['name'] case final String name when name.isNotEmpty)
          HermesProfile(
            name: name,
            displayName: row['display_name'] as String? ?? '',
            description: row['description'] as String? ?? '',
            model: row['model'] as String?,
            skillCount: (row['skill_count'] as num?)?.toInt() ?? 0,
            path: row['path'] as String?,
          ),
    ];
  }

  /// Makes a new, empty profile [name] and answers it as the server stored it.
  ///
  /// The answer echoes the name as it was sent; Hermes writes a named profile
  /// lowercased, which is the name every listing gives back. A 2xx without
  /// that acknowledgement is not a creation: a sign-in page or a proxy can
  /// answer one, and publishing the submitted name would invent a profile.
  Future<HermesProfile> create(String name, {String? description}) async {
    final trimmed = description?.trim();
    final response = await _api.createProfileEndpointApiProfilesPost(
      profileCreate: ProfileCreate(
        name: name,
        description: trimmed == null || trimmed.isEmpty ? null : trimmed,
      ),
    );
    final body = response.data is Map ? response.data as Map : const {};
    final answered = switch (body) {
      {'ok': true, 'name': final String made} when made.trim().isNotEmpty =>
        made.trim(),
      _ => null,
    };
    if (answered == null) throw const ProfileCreateUnconfirmed();
    return HermesProfile(
      name: answered.toLowerCase(),
      description: trimmed ?? '',
    );
  }

  Future<void> setActive(String name) async {
    await _api.setActiveProfileEndpointApiProfilesActivePost(
      profileActiveUpdate: ProfileActiveUpdate(name: name),
    );
  }
}

/// The dashboard answered a profile listing without its `profiles` list, so
/// nothing may be read as empty and what the switcher holds stays.
class ProfileListUnrecognized implements Exception {
  const ProfileListUnrecognized();
}
