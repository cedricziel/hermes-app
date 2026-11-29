//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:copy_with_extension/copy_with_extension.dart';
import 'package:json_annotation/json_annotation.dart';

part 'delegation_backend_select.g.dart';

@CopyWith()
@JsonSerializable(
  checked: true,
  createToJson: true,
  disallowUnrecognizedKeys: false,
  explicitToJson: true,
)
class DelegationBackendSelect {
  /// Returns a new [DelegationBackendSelect] instance.
  DelegationBackendSelect({required this.backend, this.profile});

  @JsonKey(name: r'backend', required: true, includeIfNull: false)
  final String backend;

  @JsonKey(name: r'profile', required: false, includeIfNull: false)
  final String? profile;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DelegationBackendSelect &&
          other.backend == backend &&
          other.profile == profile;

  @override
  int get hashCode =>
      backend.hashCode + (profile == null ? 0 : profile.hashCode);

  factory DelegationBackendSelect.fromJson(Map<String, dynamic> json) =>
      _$DelegationBackendSelectFromJson(json);

  Map<String, dynamic> toJson() => _$DelegationBackendSelectToJson(this);

  @override
  String toString() {
    return toJson().toString();
  }
}
