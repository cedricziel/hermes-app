//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:copy_with_extension/copy_with_extension.dart';
import 'package:json_annotation/json_annotation.dart';

part 'webhook_create.g.dart';

@CopyWith()
@JsonSerializable(
  checked: true,
  createToJson: true,
  disallowUnrecognizedKeys: false,
  explicitToJson: true,
)
class WebhookCreate {
  /// Returns a new [WebhookCreate] instance.
  WebhookCreate({
    required this.name,

    this.description,

    this.events = const [],

    this.prompt,

    this.script,

    this.skills = const [],

    this.deliver,

    this.deliverOnly = false,

    this.deliverChatId,

    this.secret,

    this.signature,
  });

  @JsonKey(name: r'name', required: true, includeIfNull: false)
  final String name;

  @JsonKey(name: r'description', required: false, includeIfNull: false)
  final String? description;

  @JsonKey(
    defaultValue: [],
    name: r'events',
    required: false,
    includeIfNull: false,
  )
  final List<String>? events;

  @JsonKey(name: r'prompt', required: false, includeIfNull: false)
  final String? prompt;

  @JsonKey(name: r'script', required: false, includeIfNull: false)
  final String? script;

  @JsonKey(
    defaultValue: [],
    name: r'skills',
    required: false,
    includeIfNull: false,
  )
  final List<String>? skills;

  @JsonKey(name: r'deliver', required: false, includeIfNull: false)
  final String? deliver;

  @JsonKey(
    defaultValue: false,
    name: r'deliver_only',
    required: false,
    includeIfNull: false,
  )
  final bool? deliverOnly;

  @JsonKey(name: r'deliver_chat_id', required: false, includeIfNull: false)
  final String? deliverChatId;

  @JsonKey(name: r'secret', required: false, includeIfNull: false)
  final String? secret;

  @JsonKey(
    name: r'signature',
    required: false,
    includeIfNull: false,
    unknownEnumValue: WebhookCreateSignatureEnum.unknownDefaultOpenApi,
  )
  final WebhookCreateSignatureEnum? signature;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WebhookCreate &&
          other.name == name &&
          other.description == description &&
          other.events == events &&
          other.prompt == prompt &&
          other.script == script &&
          other.skills == skills &&
          other.deliver == deliver &&
          other.deliverOnly == deliverOnly &&
          other.deliverChatId == deliverChatId &&
          other.secret == secret &&
          other.signature == signature;

  @override
  int get hashCode =>
      name.hashCode +
      (description == null ? 0 : description.hashCode) +
      events.hashCode +
      (prompt == null ? 0 : prompt.hashCode) +
      (script == null ? 0 : script.hashCode) +
      skills.hashCode +
      deliver.hashCode +
      deliverOnly.hashCode +
      (deliverChatId == null ? 0 : deliverChatId.hashCode) +
      (secret == null ? 0 : secret.hashCode) +
      (signature == null ? 0 : signature.hashCode);

  factory WebhookCreate.fromJson(Map<String, dynamic> json) =>
      _$WebhookCreateFromJson(json);

  Map<String, dynamic> toJson() => _$WebhookCreateToJson(this);

  @override
  String toString() {
    return toJson().toString();
  }
}

enum WebhookCreateSignatureEnum {
  @JsonValue(r'generic')
  generic(r'generic'),
  @JsonValue(r'github')
  github(r'github'),
  @JsonValue(r'gitlab')
  gitlab(r'gitlab'),
  @JsonValue(r'linear')
  linear(r'linear'),
  @JsonValue(r'unknown_default_open_api')
  unknownDefaultOpenApi(r'unknown_default_open_api');

  const WebhookCreateSignatureEnum(this.value);

  final String value;

  @override
  String toString() => value;
}
