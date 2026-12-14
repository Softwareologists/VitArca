import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_health/core/storage/compressed_payload_codec.dart';
import 'package:open_health/core/storage/database/app_database.dart';
import 'package:open_health/core/storage/database/sqlcipher_loader.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

void main() {
  late Directory tempDir;
  late File dbFile;
  late CompressedPayloadCodec payloadCodec;

  const validPassphrase = 'correct-horse-battery-staple-99';

  setUpAll(registerHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('openhealth_db_test_');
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

  test('fails to open encrypted database when passphrase is wrong', () async {
    final db = AppDatabase(
      await openEncryptedExecutor(
        file: dbFile,
        passphrase: validPassphrase,
        runInBackground: false,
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
        runInBackground: false,
      ),
    );
    try {
      await expectLater(
        wrongDb.select(wrongDb.syncState).get(),
        throwsA(isA<SqliteException>()),
      );
    } finally {
      await wrongDb.close();
    }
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
