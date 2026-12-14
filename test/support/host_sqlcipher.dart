import 'dart:ffi';

import 'package:sqlite3/open.dart';

bool _registered = false;

void registerHostSqlCipher() {
  if (_registered) return;
  open.overrideFor(OperatingSystem.linux, _openLinuxSqlCipher);
  _registered = true;
}

DynamicLibrary _openLinuxSqlCipher() {
  for (final name in const [
    'libsqlcipher-3.39.2.so.0',
    'libsqlcipher.so.0',
    'libsqlcipher.so',
  ]) {
    try {
      return DynamicLibrary.open(name);
    } on ArgumentError {
      continue;
    }
  }
  throw StateError('Unable to open host SQLCipher shared library.');
}
