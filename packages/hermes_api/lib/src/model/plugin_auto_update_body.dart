//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:copy_with_extension/copy_with_extension.dart';
import 'package:json_annotation/json_annotation.dart';

part 'plugin_auto_update_body.g.dart';

@CopyWith()
@JsonSerializable(
  checked: true,
  createToJson: true,
  disallowUnrecognizedKeys: false,
  explicitToJson: true,
)
class PluginAutoUpdateBody {
  /// Returns a new [PluginAutoUpdateBody] instance.
  PluginAutoUpdateBody({required this.enabled});

  @JsonKey(name: r'enabled', required: true, includeIfNull: false)
  final bool enabled;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PluginAutoUpdateBody && other.enabled == enabled;

  @override
  int get hashCode => enabled.hashCode;

  factory PluginAutoUpdateBody.fromJson(Map<String, dynamic> json) =>
      _$PluginAutoUpdateBodyFromJson(json);

  Map<String, dynamic> toJson() => _$PluginAutoUpdateBodyToJson(this);

  @override
  String toString() {
    return toJson().toString();
  }
}
