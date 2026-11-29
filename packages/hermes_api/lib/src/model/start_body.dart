//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:copy_with_extension/copy_with_extension.dart';
import 'package:json_annotation/json_annotation.dart';

part 'start_body.g.dart';

@CopyWith()
@JsonSerializable(
  checked: true,
  createToJson: true,
  disallowUnrecognizedKeys: false,
  explicitToJson: true,
)
class StartBody {
  /// Returns a new [StartBody] instance.
  StartBody({required this.mode, this.publicUrl});

  @JsonKey(name: r'mode', required: true, includeIfNull: false)
  final String mode;

  @JsonKey(name: r'public_url', required: false, includeIfNull: false)
  final String? publicUrl;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StartBody && other.mode == mode && other.publicUrl == publicUrl;

  @override
  int get hashCode =>
      mode.hashCode + (publicUrl == null ? 0 : publicUrl.hashCode);

  factory StartBody.fromJson(Map<String, dynamic> json) =>
      _$StartBodyFromJson(json);

  Map<String, dynamic> toJson() => _$StartBodyToJson(this);

  @override
  String toString() {
    return toJson().toString();
  }
}
