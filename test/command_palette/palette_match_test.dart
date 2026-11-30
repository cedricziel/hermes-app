import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/command_palette/palette_match.dart';

void main() {
  test('folds case and diacritics', () {
    expect(paletteMatches('uber', 'Überblick'), isTrue);
    expect(paletteMatches('UBER', 'überblick'), isTrue);
    expect(paletteMatches('strasse', 'Straße'), isTrue);
    expect(paletteMatches('cafe', 'Café'), isTrue);
  });

  test('matches the start of a word only', () {
    expect(paletteMatches('chat', 'New Chat'), isTrue);
    expect(paletteMatches('hat', 'New Chat'), isFalse);
    expect(paletteMatches('new', 'New Chat'), isTrue);
    expect(paletteMatches('workspace', 'Change folder'), isFalse);
  });

  test('scores the whole label first, then a word, then the middle', () {
    expect(paletteScore('rename', 'Rename'), 0);
    expect(paletteScore('ren', 'Rename…'), 1);
    expect(paletteScore('nam', 'Rename…'), -1);
    expect(paletteScore('ename', 'Rename…'), -1);
    expect(paletteScore('zzz', 'Rename…'), -1);
  });

  test('a blank query matches nothing', () {
    expect(paletteMatches('', 'Rename…'), isFalse);
    expect(paletteMatches('   ', 'Rename…'), isFalse);
    expect(paletteScore('', 'Rename…'), -1);
  });

  test('a row matches on its label or its detail', () {
    expect(paletteRowScore('release', 'Deploy', 'Release notes'), 3);
    expect(paletteRowScore('deploy', 'Deploy', 'Release notes'), 0);
    expect(paletteRowScore('zzz', 'Deploy', 'Release notes'), -1);
    expect(paletteRowScore('notes', 'Deploy', null), -1);
  });
}
