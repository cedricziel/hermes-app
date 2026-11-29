//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:copy_with_extension/copy_with_extension.dart';
import 'package:json_annotation/json_annotation.dart';

part 'apply_body.g.dart';

@CopyWith()
@JsonSerializable(
  checked: true,
  createToJson: true,
  disallowUnrecognizedKeys: false,
  explicitToJson: true,
)
class ApplyBody {
  /// Returns a new [ApplyBody] instance.
  ApplyBody({
    this.address,

    this.keepWebappAddress = false,

    this.forceInterrupt = false,

    this.expect,
  });

  @JsonKey(name: r'address', required: false, includeIfNull: false)
  final String? address;

  @JsonKey(
    defaultValue: false,
    name: r'keep_webapp_address',
    required: false,
    includeIfNull: false,
  )
  final bool? keepWebappAddress;

  @JsonKey(
    defaultValue: false,
    name: r'force_interrupt',
    required: false,
    includeIfNull: false,
  )
  final bool? forceInterrupt;

  @JsonKey(name: r'expect', required: false, includeIfNull: false)
  final String? expect;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ApplyBody &&
          other.address == address &&
          other.keepWebappAddress == keepWebappAddress &&
          other.forceInterrupt == forceInterrupt &&
          other.expect == expect;

  @override
  int get hashCode =>
      (address == null ? 0 : address.hashCode) +
      keepWebappAddress.hashCode +
      forceInterrupt.hashCode +
      (expect == null ? 0 : expect.hashCode);

  factory ApplyBody.fromJson(Map<String, dynamic> json) =>
      _$ApplyBodyFromJson(json);

  Map<String, dynamic> toJson() => _$ApplyBodyToJson(this);

  @override
  String toString() {
    return toJson().toString();
  }
}
