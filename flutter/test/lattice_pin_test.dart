// Guards the Lattice pin: every release workflow checks out the same Lattice
// commit, and the Rust lockfile carries iroh 1.5 or newer. Reads only files in
// this repo (`flutter test` runs with `flutter/` as the working directory).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A `key: value` line, with optional quotes around the value.
final _entry = RegExp(r'''^( *)([\w-]+):\s*(["']?)(.*?)\3\s*$''');

/// The `ref` of every checkout of imcmurray/lattice in a workflow's text.
/// An entry is null when that checkout has no `ref`.
List<String?> latticeRefs(String workflow) {
  // Drop comments and blank lines, so that neither ends a `with:` block.
  final lines = const LineSplitter()
      .convert(workflow)
      .map((line) => line.replaceFirst(RegExp(r'(^|\s)#.*$'), ''))
      .where((line) => line.trim().isNotEmpty)
      .toList();

  int indentOf(String line) => line.length - line.trimLeft().length;

  final refs = <String?>[];
  for (var i = 0; i < lines.length; i++) {
    final repository = _entry.firstMatch(lines[i]);
    if (repository == null ||
        repository[2] != 'repository' ||
        repository[4]!.toLowerCase() != 'imcmurray/lattice') {
      continue;
    }
    final indent = repository[1]!.length;

    // The block is every neighbouring line indented at least this far.
    var start = i;
    while (start > 0 && indentOf(lines[start - 1]) >= indent) {
      start--;
    }
    var end = i + 1;
    while (end < lines.length && indentOf(lines[end]) >= indent) {
      end++;
    }

    String? ref;
    for (final line in lines.sublist(start, end)) {
      final entry = _entry.firstMatch(line);
      if (entry != null && entry[1]!.length == indent && entry[2] == 'ref') {
        ref = entry[4];
      }
    }
    refs.add(ref);
  }
  return refs;
}

/// The version of every `[[package]]` named exactly `iroh` in a Cargo.lock's text.
List<String> irohVersions(String cargoLock) {
  final versions = <String>[];
  var inIroh = false;
  for (final line in const LineSplitter().convert(cargoLock)) {
    if (line.startsWith('[')) {
      inIroh = false;
    } else if (line == 'name = "iroh"') {
      inIroh = true;
    } else if (inIroh && line.startsWith('version = ')) {
      versions.add(line.split('"')[1]);
    }
  }
  return versions;
}

/// True for a release version of 1.5 or newer.
bool isIroh15OrNewer(String version) {
  // No `-` suffix is allowed, so pre-releases do not match.
  final match =
      RegExp(r'^(\d+)\.(\d+)\.\d+(\+[0-9A-Za-z.-]+)?$').firstMatch(version);
  if (match == null) return false;
  final major = int.parse(match[1]!);
  final minor = int.parse(match[2]!);
  return major > 1 || (major == 1 && minor >= 5);
}

/// The text of every workflow file, by path.
Map<String, String> _workflows() => {
      for (final file in Directory('../.github/workflows')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.yml') || f.path.endsWith('.yaml')))
        file.path: file.readAsStringSync(),
    };

/// What is wrong with the Lattice pins in these workflows, or null if nothing.
String? _pinProblem(Map<String, String> workflows) {
  final pins = <(String, String?)>[
    for (final MapEntry(key: path, value: text) in workflows.entries)
      for (final ref in latticeRefs(text)) (path, ref),
  ];
  if (pins.length < 3) {
    return 'expected at least three Lattice checkouts, found $pins';
  }
  final fullSha = RegExp(r'^[0-9a-f]{40}$');
  for (final (path, ref) in pins) {
    if (ref == null || !fullSha.hasMatch(ref)) {
      return '$path: Lattice ref must be a full 40-character sha, found $ref';
    }
  }
  if (pins.map((pin) => pin.$2).toSet().length != 1) {
    return 'Lattice refs differ between checkouts: $pins';
  }
  return null;
}

/// A checkout step with the given lines in its `with:` block.
String _step(List<String> withLines) => [
      'steps:',
      '  - uses: actions/checkout@v4',
      '    with:',
      for (final line in withLines) '      $line',
      '  - run: echo done',
    ].join('\n');

void main() {
  final shaA = 'a' * 40;
  final shaB = 'b' * 40;
  const repo = 'repository: imcmurray/lattice';

  group('latticeRefs', () {
    test('finds a ref after or before the repository', () {
      expect(latticeRefs(_step([repo, 'ref: $shaA'])), [shaA]);
      expect(latticeRefs(_step(['ref: $shaA', repo])), [shaA]);
    });

    test('accepts CRLF, quotes and a trailing comment', () {
      final crlf = _step([repo, 'ref: $shaA']).replaceAll('\n', '\r\n');
      expect(latticeRefs(crlf), [shaA]);
      expect(
          latticeRefs(_step([
            'repository: "imcmurray/lattice"',
            "ref: '$shaA' # pinned",
          ])),
          [shaA]);
      expect(latticeRefs(_step(['$repo # framework', 'ref: "$shaA"'])), [shaA]);
    });

    test('ignores other repositories and commented-out lines', () {
      expect(
          latticeRefs(_step(['repository: other/project', 'ref: $shaA'])),
          isEmpty);
      expect(latticeRefs(_step(['# $repo', 'ref: $shaA'])), isEmpty);
      expect(latticeRefs(_step([repo, '# ref: $shaB', 'ref: $shaA'])), [shaA]);
    });

    test('gives null for a checkout without a ref', () {
      expect(latticeRefs(_step([repo])), [null]);
      expect(latticeRefs(_step([repo, '# ref: $shaA'])), [null]);
    });

    test('does not borrow the ref of a neighbouring checkout', () {
      final two = '${_step([repo])}\n'
          '${_step(['repository: other/project', 'ref: $shaB'])}';
      expect(latticeRefs(two), [null]);
    });
  });

  group('pin check on altered copies of the workflows', () {
    final refLine = RegExp(r'ref: [0-9a-f]{40}');

    // Applies [alter] to the n-th Lattice ref line, counted across all files.
    Map<String, String> altered(int n, String Function(String) alter) {
      var seen = 0;
      return {
        for (final MapEntry(key: path, value: text) in _workflows().entries)
          path: latticeRefs(text).isEmpty
              ? text
              : text.replaceAllMapped(
                  refLine, (m) => seen++ == n ? alter(m[0]!) : m[0]!),
      };
    }

    final alterations = <String, String Function(String)>{
      'changed': (line) => 'ref: ${'0' * 40}',
      'removed': (line) => '',
      'shortened': (line) => line.substring(0, 'ref: '.length + 7),
    };

    for (final MapEntry(key: name, value: alter) in alterations.entries) {
      test('fails when any one of the three refs is $name', () {
        for (var n = 0; n < 3; n++) {
          expect(_pinProblem(altered(n, alter)), isNotNull,
              reason: 'ref $n $name went unnoticed');
        }
      });
    }
  });

  group('isIroh15OrNewer', () {
    test('accepts releases from 1.5 on', () {
      for (final version in ['1.5.0', '1.5.3', '1.10.0', '2.0.0']) {
        expect(isIroh15OrNewer(version), isTrue, reason: version);
      }
    });

    test('rejects older releases and pre-releases', () {
      for (final version in ['1.0.1', '1.4.9', '0.99.0', '1.5.0-rc.1']) {
        expect(isIroh15OrNewer(version), isFalse, reason: version);
      }
    });
  });

  group('irohVersions', () {
    String package(String name, String version) =>
        '[[package]]\nname = "$name"\nversion = "$version"\n';

    test('returns only the iroh version', () {
      final lock = [
        package('iroh-base', '9.0.0'),
        package('iroh', '1.5.0'),
        package('iroh-relay', '9.0.1'),
      ].join('\n');
      expect(irohVersions(lock), ['1.5.0']);
    });

    test('returns nothing when there is no iroh', () {
      final lock = [
        package('iroh-base', '1.5.0'),
        package('iroh-relay', '1.5.0'),
      ].join('\n');
      expect(irohVersions(lock), isEmpty);
    });

    test('returns every iroh package', () {
      final lock = '${package('iroh', '1.0.1')}\n${package('iroh', '1.5.0')}';
      expect(irohVersions(lock), ['1.0.1', '1.5.0']);
    });
  });

  test('release workflows pin one full Lattice commit', () {
    expect(_pinProblem(_workflows()), isNull);
  });

  test('Cargo.lock has iroh 1.5 or newer', () {
    final versions = irohVersions(File('rust/Cargo.lock').readAsStringSync());
    expect(versions, isNotEmpty, reason: 'no iroh package in rust/Cargo.lock');
    for (final version in versions) {
      expect(isIroh15OrNewer(version), isTrue,
          reason: 'rust/Cargo.lock has iroh $version, need 1.5 or newer');
    }
  });
}
