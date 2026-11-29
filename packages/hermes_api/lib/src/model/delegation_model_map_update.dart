//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:copy_with_extension/copy_with_extension.dart';
import 'package:json_annotation/json_annotation.dart';

part 'delegation_model_map_update.g.dart';

@CopyWith()
@JsonSerializable(
  checked: true,
  createToJson: true,
  disallowUnrecognizedKeys: false,
  explicitToJson: true,
)
class DelegationModelMapUpdate {
  /// Returns a new [DelegationModelMapUpdate] instance.
  DelegationModelMapUpdate({
    required this.options,

    this.default_,

    this.profile,
  });

  @JsonKey(name: r'options', required: true, includeIfNull: false)
  final List<Map<String, Object>> options;

  @JsonKey(name: r'default', required: false, includeIfNull: false)
  final String? default_;

  @JsonKey(name: r'profile', required: false, includeIfNull: false)
  final String? profile;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DelegationModelMapUpdate &&
          other.options == options &&
          other.default_ == default_ &&
          other.profile == profile;

  @override
  int get hashCode =>
      options.hashCode +
      (default_ == null ? 0 : default_.hashCode) +
      (profile == null ? 0 : profile.hashCode);

  factory DelegationModelMapUpdate.fromJson(Map<String, dynamic> json) =>
      _$DelegationModelMapUpdateFromJson(json);

  Map<String, dynamic> toJson() => _$DelegationModelMapUpdateToJson(this);

  @override
  String toString() {
    return toJson().toString();
  }
}
