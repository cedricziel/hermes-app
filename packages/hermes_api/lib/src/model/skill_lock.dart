//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:copy_with_extension/copy_with_extension.dart';
import 'package:json_annotation/json_annotation.dart';

part 'skill_lock.g.dart';

@CopyWith()
@JsonSerializable(
  checked: true,
  createToJson: true,
  disallowUnrecognizedKeys: false,
  explicitToJson: true,
)
class SkillLock {
  /// Returns a new [SkillLock] instance.
  SkillLock({required this.name, required this.locked, this.profile});

  @JsonKey(name: r'name', required: true, includeIfNull: false)
  final String name;

  @JsonKey(name: r'locked', required: true, includeIfNull: false)
  final bool locked;

  @JsonKey(name: r'profile', required: false, includeIfNull: false)
  final String? profile;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SkillLock &&
          other.name == name &&
          other.locked == locked &&
          other.profile == profile;

  @override
  int get hashCode =>
      name.hashCode +
      locked.hashCode +
      (profile == null ? 0 : profile.hashCode);

  factory SkillLock.fromJson(Map<String, dynamic> json) =>
      _$SkillLockFromJson(json);

  Map<String, dynamic> toJson() => _$SkillLockToJson(this);

  @override
  String toString() {
    return toJson().toString();
  }
}
