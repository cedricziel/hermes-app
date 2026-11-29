//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:copy_with_extension/copy_with_extension.dart';
import 'package:json_annotation/json_annotation.dart';

part 'file_ticket_request.g.dart';

@CopyWith()
@JsonSerializable(
  checked: true,
  createToJson: true,
  disallowUnrecognizedKeys: false,
  explicitToJson: true,
)
class FileTicketRequest {
  /// Returns a new [FileTicketRequest] instance.
  FileTicketRequest({
    required this.route,

    required this.path,

    this.profile,

    this.sessionId,
  });

  @JsonKey(
    name: r'route',
    required: true,
    includeIfNull: false,
    unknownEnumValue: FileTicketRequestRouteEnum.unknownDefaultOpenApi,
  )
  final FileTicketRequestRouteEnum route;

  @JsonKey(name: r'path', required: true, includeIfNull: false)
  final String path;

  @JsonKey(name: r'profile', required: false, includeIfNull: false)
  final String? profile;

  @JsonKey(name: r'session_id', required: false, includeIfNull: false)
  final String? sessionId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FileTicketRequest &&
          other.route == route &&
          other.path == path &&
          other.profile == profile &&
          other.sessionId == sessionId;

  @override
  int get hashCode =>
      route.hashCode +
      path.hashCode +
      (profile == null ? 0 : profile.hashCode) +
      (sessionId == null ? 0 : sessionId.hashCode);

  factory FileTicketRequest.fromJson(Map<String, dynamic> json) =>
      _$FileTicketRequestFromJson(json);

  Map<String, dynamic> toJson() => _$FileTicketRequestToJson(this);

  @override
  String toString() {
    return toJson().toString();
  }
}

enum FileTicketRequestRouteEnum {
  @JsonValue(r'download')
  download(r'download'),
  @JsonValue(r'stream')
  stream(r'stream'),
  @JsonValue(r'unknown_default_open_api')
  unknownDefaultOpenApi(r'unknown_default_open_api');

  const FileTicketRequestRouteEnum(this.value);

  final String value;

  @override
  String toString() => value;
}
