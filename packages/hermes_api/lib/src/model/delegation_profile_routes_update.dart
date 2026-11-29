//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:copy_with_extension/copy_with_extension.dart';
import 'package:json_annotation/json_annotation.dart';

part 'delegation_profile_routes_update.g.dart';

@CopyWith()
@JsonSerializable(
  checked: true,
  createToJson: true,
  disallowUnrecognizedKeys: false,
  explicitToJson: true,
)
class DelegationProfileRoutesUpdate {
  /// Returns a new [DelegationProfileRoutesUpdate] instance.
  DelegationProfileRoutesUpdate({
    required this.profiles,

    this.default_,

    this.profile,
  });

  @JsonKey(name: r'profiles', required: true, includeIfNull: false)
  final List<Map<String, Object>> profiles;

  @JsonKey(name: r'default', required: false, includeIfNull: false)
  final String? default_;

  @JsonKey(name: r'profile', required: false, includeIfNull: false)
  final String? profile;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DelegationProfileRoutesUpdate &&
          other.profiles == profiles &&
          other.default_ == default_ &&
          other.profile == profile;

  @override
  int get hashCode =>
      profiles.hashCode +
      (default_ == null ? 0 : default_.hashCode) +
      (profile == null ? 0 : profile.hashCode);

  factory DelegationProfileRoutesUpdate.fromJson(Map<String, dynamic> json) =>
      _$DelegationProfileRoutesUpdateFromJson(json);

  Map<String, dynamic> toJson() => _$DelegationProfileRoutesUpdateToJson(this);

  @override
  String toString() {
    return toJson().toString();
  }
}
