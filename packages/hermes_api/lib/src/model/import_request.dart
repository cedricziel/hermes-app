//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:copy_with_extension/copy_with_extension.dart';
import 'package:json_annotation/json_annotation.dart';

part 'import_request.g.dart';

@CopyWith()
@JsonSerializable(
  checked: true,
  createToJson: true,
  disallowUnrecognizedKeys: false,
  explicitToJson: true,
)
class ImportRequest {
  /// Returns a new [ImportRequest] instance.
  ImportRequest({
    required this.archive,

    this.force = false,

    this.keepHost = false,
  });

  @JsonKey(name: r'archive', required: true, includeIfNull: false)
  final String archive;

  @JsonKey(
    defaultValue: false,
    name: r'force',
    required: false,
    includeIfNull: false,
  )
  final bool? force;

  @JsonKey(
    defaultValue: false,
    name: r'keep_host',
    required: false,
    includeIfNull: false,
  )
  final bool? keepHost;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ImportRequest &&
          other.archive == archive &&
          other.force == force &&
          other.keepHost == keepHost;

  @override
  int get hashCode => archive.hashCode + force.hashCode + keepHost.hashCode;

  factory ImportRequest.fromJson(Map<String, dynamic> json) =>
      _$ImportRequestFromJson(json);

  Map<String, dynamic> toJson() => _$ImportRequestToJson(this);

  @override
  String toString() {
    return toJson().toString();
  }
}
