import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart';

Future<QueryExecutor> openEncryptedExecutor({
  required File file,
  required String passphrase,
  bool runInBackground = true,
}) async {
  if (passphrase.isEmpty) {
    throw ArgumentError.value(passphrase, 'passphrase', 'Must not be empty.');
  }

  void configureDatabase(Database rawDb) {
    final cipherVersion = rawDb.select('PRAGMA cipher_version;');
    if (cipherVersion.isEmpty) {
      throw StateError('SQLCipher library is not active.');
    }
    final escaped = passphrase.replaceAll("'", "''");
    rawDb.execute("PRAGMA key = '$escaped';");
    rawDb.execute('PRAGMA foreign_keys = ON;');
    // Force header decryption immediately so a wrong passphrase fails at open time.
    rawDb.select('SELECT count(*) FROM sqlite_master;');
  }

  if (runInBackground) {
    return NativeDatabase.createInBackground(file, setup: configureDatabase);
  }
  return NativeDatabase(file, setup: configureDatabase);
}
