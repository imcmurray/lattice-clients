// Guards the foreground service element: swiping the app away stops the
// service. Reads only files in this repo (`flutter test` runs with `flutter/`
// as the working directory).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _manifestPath = 'android/app/src/main/AndroidManifest.xml';
const _service = 'com.pravera.flutter_foreground_task.service.ForegroundService';

const _attributes = <String, String>{
  'android:stopWithTask': 'true',
  'android:foregroundServiceType': 'dataSync',
  'android:exported': 'false',
};

/// The rest of a start tag after its name. A quoted value may contain `>`.
const _tagRest = r'''(?=[\s/>])(?:[^>"']|"[^"]*"|'[^']*')*>''';

String _withoutComments(String xml) =>
    xml.replaceAll(RegExp(r'<!--[\s\S]*?-->'), ' ');

/// True if the start tag has the attribute [name] with exactly [value].
bool _has(String tag, String name, String value) =>
    RegExp('\\s$name\\s*=\\s*(["\'])${RegExp.escape(value)}\\1').hasMatch(tag);

/// The start tags of the `<service>` elements named [_service].
List<String> _serviceTags(String manifest) => [
      for (final match in RegExp('<service$_tagRest')
          .allMatches(_withoutComments(manifest)))
        if (_has(match[0]!, 'android:name', _service)) match[0]!,
    ];

void main() {
  String manifest() => File(_manifestPath).readAsStringSync();

  String tag() {
    final tags = _serviceTags(manifest());
    expect(tags, hasLength(1), reason: 'one <service> named $_service');
    return tags.single;
  }

  test('the manifest declares the foreground service exactly once', () {
    expect(_serviceTags(manifest()), hasLength(1));
  });

  for (final MapEntry(key: name, value: value) in _attributes.entries) {
    test('the foreground service has $name="$value"', () {
      final serviceTag = tag();
      expect(_has(serviceTag, name, value), isTrue,
          reason: '$name="$value" is needed on $serviceTag');
    });
  }

  test('no manifest comment contains a double hyphen', () {
    for (final match in RegExp(r'<!--([\s\S]*?)-->').allMatches(manifest())) {
      expect(match[1], isNot(contains('--')));
    }
  });

  test('no comment sits inside a start tag', () {
    expect(manifest(), isNot(matches(RegExp(r'<[\w][^<>]*<!--'))));
  });
}
