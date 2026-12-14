import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_health/core/storage/attachment_blob_store.dart';
import 'package:open_health/core/storage/database/app_database.dart';
import 'package:open_health/core/storage/database/sqlcipher_loader.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:path/path.dart' as p;

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late AttachmentBlobStore store;

  setUpAll(registerHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('openhealth_blob_test_');
    final dbFile = File(p.join(tempDir.path, 'blobs.db'));
    db = AppDatabase(
      await openEncryptedExecutor(
        file: dbFile,
        passphrase: 'blob-store-passphrase',
        runInBackground: false,
      ),
    );
    store = AttachmentBlobStore(db, HostZstdCompressionCodec());
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'deduplicates identical payloads by SHA-256 and restores exact bytes',
    () async {
      final syntheticPdf = Uint8List.fromList(
        utf8.encode('%PDF-1.4\n1 0 obj\n<< /Type /Catalog >>\n' * 30),
      );

      final first = await store.put(
        bytes: syntheticPdf,
        mimeType: 'application/pdf',
      );
      expect(first, isA<Success<StoredAttachmentMeta>>());
      final firstMeta = (first as Success<StoredAttachmentMeta>).value;
      expect(firstMeta.deduplicated, isFalse);
      expect(firstMeta.compressedSizeBytes, lessThan(syntheticPdf.length));

      final second = await store.put(
        bytes: syntheticPdf,
        mimeType: 'application/pdf',
      );
      expect(second, isA<Success<StoredAttachmentMeta>>());
      final secondMeta = (second as Success<StoredAttachmentMeta>).value;
      expect(secondMeta.deduplicated, isTrue);
      expect(secondMeta.sha256, equals(firstMeta.sha256));

      final rows = await db.select(db.attachments).get();
      expect(rows, hasLength(1));

      final restored = await store.get(firstMeta.sha256);
      expect(restored, isA<Success<Uint8List>>());
      expect((restored as Success<Uint8List>).value, equals(syntheticPdf));
    },
  );

  test('deleteIfUnreferenced preserves referenced blobs and deletes unreferenced ones', () async {
    final pdfBytes = Uint8List.fromList(utf8.encode('%PDF-1.4\nReport Body'));
    final meta = (await store.put(
      bytes: pdfBytes,
      mimeType: 'application/pdf',
    ) as Success<StoredAttachmentMeta>).value;

    await db
        .into(db.profiles)
        .insert(
          ProfilesCompanion.insert(
            id: 'p1',
            displayName: 'Test User',
            fhirPayload: Uint8List.fromList([1]),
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
            title: 'Lipid Panel',
            reportDate: 2000,
            sourceType: 'lab_pdf',
            sourceName: 'LabCorp',
            attachmentSha256: Value(meta.sha256),
            fhirPayload: Uint8List.fromList([1]),
            createdAt: 2000,
            updatedAt: 2000,
          ),
        );

    final whileReferenced = await store.deleteIfUnreferenced(meta.sha256);
    expect((whileReferenced as Success<bool>).value, isFalse);
    expect(await db.select(db.attachments).get(), hasLength(1));

    await (db.delete(db.reports)..where((r) => r.id.equals('r1'))).go();

    final afterUnreferenced = await store.deleteIfUnreferenced(meta.sha256);
    expect((afterUnreferenced as Success<bool>).value, isTrue);
    expect(await db.select(db.attachments).get(), isEmpty);
  });
}
