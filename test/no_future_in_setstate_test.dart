import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// `setState(() => _future = load())` returns the Future from the callback,
// which Flutter rejects with an assertion in debug builds. Ten screens had
// this on Refresh; use a block body instead.
void main() {
  test('no setState callback returns an assigned Future', () {
    final pattern = RegExp(r'setState\(\(\) => _\w*[fF]uture\w* =');
    final offenders = <String>[];
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (pattern.hasMatch(lines[i])) offenders.add('${file.path}:${i + 1}');
      }
    }
    expect(offenders, isEmpty);
  });
}
