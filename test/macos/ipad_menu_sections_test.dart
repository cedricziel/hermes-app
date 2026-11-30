import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/macos/menu_layout.dart';

/// The iPad menu bridge (`lib/src/macos/ipad_menu_bridge.dart`) sends every
/// section of `menuLayout`, and `KeyCommandMenu.build(with:)` puts each into
/// UIKit by its id. A section the Swift switch does not name is dropped
/// silently, and with it every chord the section carries: on iPadOS a chord
/// only reaches the app through a menu item there.
void main() {
  final swift = File('ios/Runner/KeyCommandMenu.swift').readAsStringSync();

  String buildBody() {
    final start = swift.indexOf('func build(with builder: UIMenuBuilder');
    expect(
      start,
      greaterThanOrEqualTo(0),
      reason: 'KeyCommandMenu.build(with:) is gone; update this test',
    );
    final end = swift.indexOf('\n  private func command(for item', start);
    expect(end, greaterThan(start), reason: 'the end of build(with:) moved');
    return swift.substring(start, end);
  }

  test('every section the iPad layout sends has a case in the menu build', () {
    final handled = {
      for (final match in RegExp(r'case "([a-z]+)":').allMatches(buildBody()))
        match[1]!,
    };
    final sent = {for (final section in menuLayout) section.id};
    expect(sent, isNotEmpty);
    expect(
      handled,
      containsAll(sent),
      reason:
          'a section the bridge sends has no case in KeyCommandMenu.build, so '
          'its items and chords are dropped on iPad',
    );
  });

  test('the Edit section goes into the system Edit menu', () {
    expect(
      RegExp(r'case "edit":[\s\S]{0,240}?\.edit').hasMatch(buildBody()),
      isTrue,
      reason: 'the Edit section must be inserted into the system Edit menu',
    );
  });
}
