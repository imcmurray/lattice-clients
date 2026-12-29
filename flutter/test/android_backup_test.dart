// Guards the Android backup settings: the app's data stays out of cloud backup
// and device transfer. Reads only files in this repo (`flutter test` runs with
// `flutter/` as the working directory).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _manifestPath = 'android/app/src/main/AndroidManifest.xml';
const _rulesPath = 'android/app/src/main/res/xml/data_extraction_rules.xml';

const _attributes = <String, String>{
  'android:allowBackup': 'false',
  'android:fullBackupContent': 'false',
  'android:dataExtractionRules': '@xml/data_extraction_rules',
};
const _sections = ['cloud-backup', 'device-transfer'];
const _domains = ['root', 'file', 'database', 'sharedpref', 'external'];

/// The rest of a start tag after its name. A quoted value may contain `>`.
const _tagRest = r'''(?=[\s/>])(?:[^>"']|"[^"]*"|'[^']*')*>''';

String _withoutComments(String xml) =>
    xml.replaceAll(RegExp(r'<!--[\s\S]*?-->'), ' ');

/// True if the start tag has the attribute [name] with exactly [value].
bool _has(String tag, String name, String value) =>
    RegExp('\\s$name\\s*=\\s*(["\'])${RegExp.escape(value)}\\1').hasMatch(tag);

/// What is missing from the manifest's application element, or null if nothing.
String? manifestProblem(String manifest) {
  final tag = RegExp('<application$_tagRest')
      .firstMatch(_withoutComments(manifest))?[0];
  if (tag == null) return 'no <application> element';
  for (final MapEntry(key: name, value: value) in _attributes.entries) {
    if (!_has(tag, name, value)) {
      return '<application> needs $name="$value"';
    }
  }
  return null;
}

/// What is missing from the extraction rules, or null if nothing.
String? extractionRulesProblem(String rules) {
  final text = _withoutComments(rules);
  if (RegExp('<include$_tagRest').hasMatch(text)) {
    return 'unexpected <include>';
  }
  for (final section in _sections) {
    final body = RegExp('<$section(?:\\s[^>]*)?(?<!/)>([\\s\\S]*?)</$section\\s*>')
        .firstMatch(text)?[1];
    if (body == null) return 'no <$section> section';
    final excludes = [
      for (final match in RegExp('<exclude$_tagRest').allMatches(body))
        // A `path` narrows the exclude to part of the domain.
        if (!RegExp(r'\spath\s*=').hasMatch(match[0]!)) match[0]!,
    ];
    for (final domain in _domains) {
      if (!excludes.any((tag) => _has(tag, 'domain', domain))) {
        return '<$section> does not exclude domain "$domain"';
      }
    }
  }
  return null;
}

/// True if every element is closed in order and there is a single root.
bool _isBalanced(String xml) {
  final text = _withoutComments(xml)
      .replaceFirst(RegExp(r'^\s*<\?xml[^>]*\?>'), '');
  final tag = RegExp(r'''<(/?)([\w-]+)((?:\s+[\w:-]+\s*=\s*(?:"[^"<]*"|'[^'<]*'))*)\s*(/?)>''');
  final open = <String>[];
  var roots = 0;
  for (final match in tag.allMatches(text)) {
    if (match[1] == '/') {
      if (open.isEmpty || open.removeLast() != match[2]) return false;
    } else {
      if (open.isEmpty) roots++;
      if (match[4] != '/') open.add(match[2]!);
    }
  }
  // Anything left over that is not a tag or whitespace is malformed.
  return open.isEmpty && roots == 1 && text.replaceAll(tag, '').trim().isEmpty;
}

/// [text] with [from] replaced, failing if that changes nothing.
String _altered(String text, Pattern from, String to) {
  final result = text.replaceFirst(from, to);
  expect(result, isNot(text), reason: 'alteration "$from" changed nothing');
  return result;
}

/// The attribute as written in the manifest.
RegExp _attribute(String name) => RegExp('$name="[^"]*"');

/// [rules] with [alter] applied to the text of one section only.
String _inSection(
    String rules, String section, String Function(String) alter) {
  final block = RegExp('<$section>[\\s\\S]*?</$section>');
  expect(block.hasMatch(rules), isTrue, reason: 'no <$section> to alter');
  return rules.replaceFirstMapped(block, (m) => alter(m[0]!));
}

RegExp _exclude(String domain) => RegExp('<exclude domain="$domain"\\s*/>');

void main() {
  String manifest() => File(_manifestPath).readAsStringSync();
  String rules() => File(_rulesPath).readAsStringSync();

  group('manifest check on altered copies', () {
    for (final MapEntry(key: name, value: value) in _attributes.entries) {
      test('reports a removed $name', () {
        final copy = _altered(manifest(), _attribute(name), '');
        expect(manifestProblem(copy), contains(name));
      });

      test('reports a different value of $name', () {
        for (final other in ['true', '', '${value}_x']) {
          final copy =
              _altered(manifest(), _attribute(name), '$name="$other"');
          expect(manifestProblem(copy), contains(name), reason: other);
        }
      });

      test('reports $name inside a comment', () {
        for (final comment in ['<!-- $name="$value" -->', '<!--\n$name="$value"\n-->']) {
          final removed = _altered(manifest(), _attribute(name), '');
          final copy =
              _altered(removed, '<application', '$comment\n<application');
          expect(manifestProblem(copy), contains(name));
        }
        final inTag = _altered(
            manifest(), _attribute(name), '<!-- $name="$value" -->');
        expect(manifestProblem(inTag), contains(name));
      });

      test('reports $name on another element only', () {
        for (final element in ['<activity', '<service']) {
          final removed = _altered(manifest(), _attribute(name), '');
          final copy = _altered(removed, element, '$element $name="$value"');
          expect(manifestProblem(copy), contains(name), reason: element);
        }
      });
    }

    test('reports a missing application element', () {
      final copy = manifest()
          .replaceAll('<application', '<other')
          .replaceAll('</application>', '</other>');
      expect(copy, isNot(manifest()));
      expect(manifestProblem(copy), contains('<application>'));
    });

    test('reports a commented-out application element', () {
      final opened = _altered(manifest(), '<application', '<!--\n<application');
      final copy = _altered(opened, '</application>', '</application>\n-->');
      expect(manifestProblem(copy), isNotNull);
    });

    test('accepts any attribute order, line breaks and spacing', () {
      final reordered = [
        '<manifest>\r\n<application\r\n',
        for (final MapEntry(key: name, value: value)
            in _attributes.entries.toList().reversed)
          '\t$name  =\r\n  "$value"\r\n',
        '  android:label="a > b">\r\n</application>\r\n</manifest>',
      ].join();
      expect(manifestProblem(reordered), isNull);

      final crlf = manifest().replaceAll('\r\n', '\n').replaceAll('\n', '\r\n');
      expect(manifestProblem(crlf), isNull);
    });
  });

  group('extraction rules check on altered copies', () {
    for (final section in _sections) {
      for (final domain in _domains) {
        final names = allOf(isNotNull, contains(section), contains(domain));

        test('reports a missing exclude of $domain in $section', () {
          final copy = _inSection(
              rules(), section, (s) => _altered(s, _exclude(domain), ''));
          expect(extractionRulesProblem(copy), names);
        });

        test('reports a commented-out exclude of $domain in $section', () {
          for (final (before, after) in [('<!-- ', ' -->'), ('<!--\n', '\n-->')]) {
            final copy = _inSection(
                rules(),
                section,
                (s) => _altered(s, _exclude(domain),
                    '$before<exclude domain="$domain" />$after'));
            expect(extractionRulesProblem(copy), names);
          }
        });

        test('reports an exclude of $domain narrowed by path in $section', () {
          for (final narrowed in [
            '<exclude domain="$domain" path="a" />',
            '<exclude path="a" domain="$domain" />',
          ]) {
            final copy = _inSection(rules(), section,
                (s) => _altered(s, _exclude(domain), narrowed));
            expect(extractionRulesProblem(copy), names, reason: narrowed);
          }
        });
      }

      test('reports a removed $section section', () {
        final copy = _altered(
            rules(), RegExp('<$section>[\\s\\S]*?</$section>'), '');
        expect(extractionRulesProblem(copy), contains(section));
      });

      test('reports an include in $section', () {
        final copy = _altered(rules(), '<$section>',
            '<$section>\n<include domain="file" path="." />');
        expect(extractionRulesProblem(copy), contains('include'));
      });
    }

    test('ignores an include inside a comment', () {
      final copy = _altered(rules(), '<cloud-backup>',
          '<cloud-backup>\n<!-- <include domain="file" /> -->');
      expect(extractionRulesProblem(copy), isNull);
    });

    test('accepts CRLF and extra line breaks and spacing', () {
      final crlf = rules().replaceAll('\r\n', '\n').replaceAll('\n', '\r\n');
      expect(extractionRulesProblem(crlf), isNull);

      final spread = _altered(rules().replaceAll(' domain="', '\r\n\tdomain = "'),
          '<cloud-backup>', '<cloud-backup >');
      expect(extractionRulesProblem(spread), isNull);
    });
  });

  test('main manifest turns off backup', () {
    expect(manifestProblem(manifest()), isNull);
  });

  test('extraction rules exclude every domain', () {
    expect(extractionRulesProblem(rules()), isNull);
    expect(rules(), isNot(contains('android:')));
    expect(_withoutComments(rules()), isNot(matches(RegExp(r'\spath\s*='))));
  });

  test('both XML files are well-formed', () {
    expect(_isBalanced(rules()), isTrue, reason: _rulesPath);
    expect(_isBalanced(manifest()), isTrue, reason: _manifestPath);
    // The check itself notices a lost closing tag.
    expect(_isBalanced(_altered(rules(), '</cloud-backup>', '')), isFalse);
  });
}
