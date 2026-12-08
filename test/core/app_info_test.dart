import 'dart:io';

import 'package:centsible/core/app_info.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('「關於」裡的版本號和 pubspec.yaml 一致', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version: (\S+)\+\d+$',
      multiLine: true,
    ).firstMatch(pubspec)!.group(1);
    expect(appVersion, version);
  });
}
