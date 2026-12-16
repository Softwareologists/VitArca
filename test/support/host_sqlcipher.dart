import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

void verifyHostSqlCipher() {
  final db = sqlite3.openInMemory();
  try {
    expect(
      db.select('PRAGMA cipher_version;'),
      isNotEmpty,
      reason: 'Tests must use the bundled SQLCipher native asset.',
    );
  } finally {
    db.close();
  }
}
