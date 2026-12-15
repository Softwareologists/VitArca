import 'package:drift/drift.dart';
import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/storage/compressed_payload_codec.dart';
import 'package:open_health/core/storage/database/app_database.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/parsing/domain/layout_template_models.dart';

class DriftLayoutTemplateRepository implements LayoutTemplateRepository {
  const DriftLayoutTemplateRepository({
    required this._db,
    required this._payloadCodec,
  });

  final AppDatabase _db;
  final CompressedPayloadCodec _payloadCodec;

  @override
  Future<Result<LearnedLayoutTemplate?>> findByHash(String layoutHash) async {
    try {
      final row = await (_db.select(
        _db.layoutTemplates,
      )..where((t) => t.layoutHash.equals(layoutHash))).getSingleOrNull();
      if (row == null) return const Success(null);
      return await _decodeRow(row);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to query layout template by hash: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<List<LearnedLayoutTemplate>>> listAll() async {
    try {
      final rows = await (_db.select(
        _db.layoutTemplates,
      )..orderBy([(t) => OrderingTerm.desc(t.updatedAt)])).get();
      final templates = <LearnedLayoutTemplate>[];
      for (final row in rows) {
        final decoded = await _decodeRow(row);
        if (decoded is Failure<LearnedLayoutTemplate>) {
          return Failure(decoded.error);
        }
        templates.add((decoded as Success<LearnedLayoutTemplate>).value);
      }
      return Success(templates);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to list layout templates: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<LearnedLayoutTemplate>> upsertConfirmedTemplate(
    LearnedLayoutTemplate template,
  ) async {
    try {
      final existingResult = await findByHash(template.layoutHash);
      if (existingResult is Failure<LearnedLayoutTemplate?>) {
        return Failure(existingResult.error);
      }
      final existing =
          (existingResult as Success<LearnedLayoutTemplate?>).value;

      final merged = existing == null
          ? template
          : template.copyWith(
              id: existing.id,
              confirmedCount: existing.confirmedCount + 1,
              labelRules: {...existing.labelRules, ...template.labelRules},
            );

      final encoded = await _payloadCodec.encodeJson(merged.payloadToJson());
      if (encoded is Failure<Uint8List>) {
        return Failure(encoded.error);
      }
      final compressedBytes = (encoded as Success<Uint8List>).value;

      await _db
          .into(_db.layoutTemplates)
          .insertOnConflictUpdate(
            LayoutTemplatesCompanion.insert(
              id: merged.id,
              vendorName: merged.vendorName,
              layoutHash: merged.layoutHash,
              templatePayload: compressedBytes,
              confirmedCount: Value(merged.confirmedCount),
              updatedAt: merged.updatedAt.millisecondsSinceEpoch,
            ),
          );

      return Success(merged);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to save learned layout template: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> deleteById(String id) async {
    try {
      await (_db.delete(
        _db.layoutTemplates,
      )..where((t) => t.id.equals(id))).go();
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to delete layout template: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> deleteAll() async {
    try {
      await _db.delete(_db.layoutTemplates).go();
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to reset layout templates: $error',
          cause: error,
        ),
      );
    }
  }

  Future<Result<LearnedLayoutTemplate>> _decodeRow(LayoutTemplate row) async {
    final decoded = await _payloadCodec.decodeJson(row.templatePayload);
    return decoded.when(
      success: (payload) => Success(
        LearnedLayoutTemplate.fromStorageRow(
          id: row.id,
          vendorName: row.vendorName,
          layoutHash: row.layoutHash,
          confirmedCount: row.confirmedCount,
          updatedAt: DateTime.fromMillisecondsSinceEpoch(
            row.updatedAt,
            isUtc: true,
          ),
          payload: payload,
        ),
      ),
      failure: Failure.new,
    );
  }
}
