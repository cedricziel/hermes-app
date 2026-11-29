//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:copy_with_extension/copy_with_extension.dart';
import 'package:json_annotation/json_annotation.dart';

part 'messaging_catalog_install.g.dart';

@CopyWith()
@JsonSerializable(
  checked: true,
  createToJson: true,
  disallowUnrecognizedKeys: false,
  explicitToJson: true,
)
class MessagingCatalogInstall {
  /// Returns a new [MessagingCatalogInstall] instance.
  MessagingCatalogInstall({this.profile});

  @JsonKey(name: r'profile', required: false, includeIfNull: false)
  final String? profile;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MessagingCatalogInstall && other.profile == profile;

  @override
  int get hashCode => (profile == null ? 0 : profile.hashCode);

  factory MessagingCatalogInstall.fromJson(Map<String, dynamic> json) =>
      _$MessagingCatalogInstallFromJson(json);

  Map<String, dynamic> toJson() => _$MessagingCatalogInstallToJson(this);

  @override
  String toString() {
    return toJson().toString();
  }
}
