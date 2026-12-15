import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlcipher_flutter_libs/sqlcipher_flutter_libs.dart';
import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart';

bool _sqlCipherInitialized = false;

void _setupSqlCipherInBackgroundIsolate() {
  if (Platform.isAndroid) {
    open.overrideFor(OperatingSystem.android, openCipherOnAndroid);
  }
}

Future<void> ensureSqlCipherLoaded() async {
  if (_sqlCipherInitialized) return;

  if (Platform.isAndroid) {
    await applyWorkaroundToOpenSqlCipherOnOldAndroidVersions();
    open.overrideFor(OperatingSystem.android, openCipherOnAndroid);
  }

  _sqlCipherInitialized = true;
}

Future<QueryExecutor> openEncryptedExecutor({
  required File file,
  required String passphrase,
  bool runInBackground = true,
}) async {
  if (passphrase.isEmpty) {
    throw ArgumentError.value(passphrase, 'passphrase', 'Must not be empty.');
  }

  await ensureSqlCipherLoaded();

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
    return NativeDatabase.createInBackground(
      file,
      setup: configureDatabase,
      isolateSetup: _setupSqlCipherInBackgroundIsolate,
    );
  }
  return NativeDatabase(file, setup: configureDatabase);
}
