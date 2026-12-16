import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vitarca/app/app_version.dart';

void main() {
  test('the version the app shows matches the pubspec version', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version: (\S+?)\+',
      multiLine: true,
    ).firstMatch(pubspec)!.group(1);

    expect(appVersion, version);
  });
}
