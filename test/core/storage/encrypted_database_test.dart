import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vitarca/core/storage/compressed_payload_codec.dart';
import 'package:vitarca/core/storage/database/app_database.dart';
import 'package:vitarca/core/storage/database/sqlcipher_loader.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

void main() {
  late Directory tempDir;
  late File dbFile;
  late CompressedPayloadCodec payloadCodec;

  const validPassphrase = 'correct-horse-battery-staple-99';

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('vitarca_db_test_');
    dbFile = File(p.join(tempDir.path, 'records.db'));
    payloadCodec = CompressedPayloadCodec(HostZstdCompressionCodec());
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('encrypts data at rest and round-trips compressed FHIR payloads with matching passphrase', () async {
    const secretPatientName = 'Alice SecretPatient Morgan';
    final fhirPatient = <String, Object?>{
      'resourceType': 'Patient',
      'id': 'profile-1',
      'name': [
        {'text': secretPatientName},
      ],
    };
    final compressedPayload = (await payloadCodec.encodeJson(
      fhirPatient,
    ) as Success<Uint8List>).value;

    final db = AppDatabase(
      await openEncryptedExecutor(
        file: dbFile,
        passphrase: validPassphrase,
        runInBackground: false,
      ),
    );
    await db
        .into(db.profiles)
        .insert(
          ProfilesCompanion.insert(
            id: 'profile-1',
            displayName: secretPatientName,
            birthDate: const Value('1990-04-12'),
            fhirPayload: compressedPayload,
            createdAt: 1000,
            updatedAt: 1000,
          ),
        );
    await db.close();

    final rawDiskBytes = await dbFile.readAsBytes();
    final needle = utf8.encode(secretPatientName);
    expect(_containsSubsequence(rawDiskBytes, needle), isFalse);
    expect(
      utf8.decode(rawDiskBytes.take(16).toList(), allowMalformed: true),
      isNot('SQLite format 3\u0000'),
    );
    final withoutKey = sqlite3.open(dbFile.path);
    try {
      expect(
        () => withoutKey.select('SELECT * FROM profiles;'),
        throwsA(isA<SqliteException>()),
      );
    } finally {
      withoutKey.close();
    }

    final reopened = AppDatabase(
      await openEncryptedExecutor(
        file: dbFile,
        passphrase: validPassphrase,
        runInBackground: false,
      ),
    );
    final stored = await reopened.select(reopened.profiles).getSingle();
    expect(stored.displayName, equals(secretPatientName));

    final decodedFhir = (await payloadCodec.decodeJson(
      stored.fhirPayload,
    ) as Success<Map<String, Object?>>).value;
    expect(decodedFhir, equals(fhirPatient));
    await reopened.close();
  });

  for (final runInBackground in [false, true]) {
    test(
      'rejects a wrong key with background execution $runInBackground',
      () async {
        final db = AppDatabase(
          await openEncryptedExecutor(
            file: dbFile,
            passphrase: validPassphrase,
            runInBackground: runInBackground,
          ),
        );
        await db
            .into(db.syncState)
            .insert(
              SyncStateCompanion.insert(
                key: 'initialized',
                value: 'true',
                updatedAt: 1000,
              ),
            );
        await db.close();

        final wrongDb = AppDatabase(
          await openEncryptedExecutor(
            file: dbFile,
            passphrase: 'wrong-passphrase-attempt',
            runInBackground: runInBackground,
          ),
        );
        try {
          final wrongKeyError = isA<SqliteException>().having(
            (error) => error.resultCode,
            'resultCode',
            26,
          );
          await expectLater(
            wrongDb.select(wrongDb.syncState).get(),
            throwsA(
              runInBackground
                  ? isException.having(
                      (error) => error.toString(),
                      'remote database error',
                      allOf(
                        contains('SqliteException(26)'),
                        contains('file is not a database'),
                      ),
                    )
                  : wrongKeyError,
            ),
          );
        } finally {
          await wrongDb.close();
        }
      },
    );
  }

  test(
    'opens and updates a legacy SQLCipher 4 vault in the background',
    () async {
      await File('test/fixtures/sqlcipher/legacy_v4.db').copy(dbFile.path);
      final db = AppDatabase(
        await openEncryptedExecutor(
          file: dbFile,
          passphrase: 'legacy-vault-test-key',
        ),
      );
      try {
        final legacy = await db
            .customSelect('SELECT value FROM legacy_records;')
            .getSingle();
        expect(legacy.read<String>('value'), 'Synthetic legacy patient');
        await db
            .into(db.syncState)
            .insert(
              SyncStateCompanion.insert(
                key: 'migrated',
                value: 'true',
                updatedAt: 1000,
              ),
            );
        await db.customStatement(
          'UPDATE legacy_records SET value = ? WHERE id = ?;',
          ['Updated synthetic patient', 'patient-1'],
        );
      } finally {
        await db.close();
      }

      final diskBytes = await dbFile.readAsBytes();
      expect(
        _containsSubsequence(
          diskBytes,
          utf8.encode('Updated synthetic patient'),
        ),
        isFalse,
      );
      final reopened = AppDatabase(
        await openEncryptedExecutor(
          file: dbFile,
          passphrase: 'legacy-vault-test-key',
        ),
      );
      try {
        final legacy = await reopened
            .customSelect('SELECT value FROM legacy_records;')
            .getSingle();
        expect(legacy.read<String>('value'), 'Updated synthetic patient');
        expect(
          (await reopened.select(reopened.syncState).getSingle()).value,
          'true',
        );
      } finally {
        await reopened.close();
      }
    },
  );

  test(
    'round-trips a key containing quotes through the background executor',
    () async {
      const quotedKey = "a-key-with-'quotes'-and-;SQL";
      final db = AppDatabase(
        await openEncryptedExecutor(file: dbFile, passphrase: quotedKey),
      );
      try {
        await db
            .into(db.syncState)
            .insert(
              SyncStateCompanion.insert(
                key: 'quoted-key',
                value: 'preserved',
                updatedAt: 1000,
              ),
            );
      } finally {
        await db.close();
      }
      final reopened = AppDatabase(
        await openEncryptedExecutor(file: dbFile, passphrase: quotedKey),
      );
      try {
        expect(
          (await reopened.select(reopened.syncState).getSingle()).value,
          'preserved',
        );
      } finally {
        await reopened.close();
      }
    },
  );

  test('rejects an empty key without creating a vault file', () async {
    await expectLater(
      openEncryptedExecutor(file: dbFile, passphrase: ''),
      throwsArgumentError,
    );
    expect(await dbFile.exists(), isFalse);
  });

  test('rejects an existing plaintext database without modifying it', () async {
    final plaintext = sqlite3.open(dbFile.path);
    try {
      plaintext.execute('CREATE TABLE records (value TEXT NOT NULL);');
      plaintext.execute('INSERT INTO records VALUES (?);', [
        'Plaintext record',
      ]);
    } finally {
      plaintext.close();
    }
    final originalBytes = await dbFile.readAsBytes();
    expect(
      utf8.decode(originalBytes.take(16).toList()),
      'SQLite format 3\u0000',
    );

    final db = AppDatabase(
      await openEncryptedExecutor(file: dbFile, passphrase: validPassphrase),
    );
    try {
      await expectLater(
        db.select(db.syncState).get(),
        throwsA(
          isException.having(
            (error) => error.toString(),
            'remote database error',
            allOf(
              contains('SqliteException(26)'),
              contains('file is not a database'),
            ),
          ),
        ),
      );
    } finally {
      await db.close();
    }
    expect(await dbFile.readAsBytes(), originalBytes);
  });

  test('deleting a profile cascades to its reports and observations', () async {
    final db = AppDatabase(
      await openEncryptedExecutor(
        file: dbFile,
        passphrase: validPassphrase,
        runInBackground: false,
      ),
    );
    final payload = Uint8List.fromList([1, 2, 3]);

    await db
        .into(db.profiles)
        .insert(
          ProfilesCompanion.insert(
            id: 'p1',
            displayName: 'Bob',
            fhirPayload: payload,
            createdAt: 1000,
            updatedAt: 1000,
          ),
        );
    await db
        .into(db.reports)
        .insert(
          ReportsCompanion.insert(
            id: 'r1',
            profileId: 'p1',
            title: 'CBC Panel',
            reportDate: 2000,
            sourceType: 'lab_pdf',
            sourceName: 'Quest Diagnostics',
            fhirPayload: payload,
            createdAt: 2000,
            updatedAt: 2000,
          ),
        );
    await db
        .into(db.observationsIndex)
        .insert(
          ObservationsIndexCompanion.insert(
            id: 'o1',
            profileId: 'p1',
            reportId: const Value('r1'),
            canonicalCode: '718-7',
            displayName: 'Hemoglobin',
            valueNumeric: const Value(14.5),
            unit: const Value('g/dL'),
            effectiveDate: 2000,
            sourceType: 'lab_pdf',
            sourceName: 'Quest Diagnostics',
            fhirPayload: payload,
            createdAt: 2000,
          ),
        );

    await (db.delete(db.profiles)..where((p) => p.id.equals('p1'))).go();

    expect(await db.select(db.reports).get(), isEmpty);
    expect(await db.select(db.observationsIndex).get(), isEmpty);
    await db.close();
  });
}

bool _containsSubsequence(Uint8List haystack, List<int> needle) {
  if (needle.isEmpty || needle.length > haystack.length) return false;
  for (var i = 0; i <= haystack.length - needle.length; i++) {
    var matched = true;
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) {
        matched = false;
        break;
      }
    }
    if (matched) return true;
  }
  return false;
}
