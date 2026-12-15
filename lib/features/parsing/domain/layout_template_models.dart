import 'package:equatable/equatable.dart';
import 'package:open_health/core/utils/result.dart';

enum TemplateDelimiter {
  pipe('pipe'),
  tab('tab'),
  multiSpace('multi_space'),
  colonKeyValue('colon_key_value');

  const TemplateDelimiter(this.wireValue);

  final String wireValue;

  static TemplateDelimiter fromWire(String? value) {
    for (final item in TemplateDelimiter.values) {
      if (item.wireValue == value) return item;
    }
    return TemplateDelimiter.multiSpace;
  }
}

class LayoutFingerprint extends Equatable {
  const LayoutFingerprint({
    required this.layoutHash,
    required this.vendorSignature,
    required this.delimiter,
    required this.columnCount,
    required this.headerColumns,
    required this.columnBuckets,
    required this.rowShapeSignature,
  });

  final String layoutHash;
  final String vendorSignature;
  final TemplateDelimiter delimiter;
  final int columnCount;
  final List<String> headerColumns;
  final List<int> columnBuckets;
  final String rowShapeSignature;

  @override
  List<Object?> get props => [
    layoutHash,
    vendorSignature,
    delimiter,
    columnCount,
    headerColumns,
    columnBuckets,
    rowShapeSignature,
  ];
}

class TemplateColumnMapping extends Equatable {
  const TemplateColumnMapping({
    required this.labelColumn,
    required this.valueColumn,
    this.unitColumn,
    this.referenceColumn,
    this.flagColumn,
    this.valueIncludesUnit = false,
    this.isKeyValueFormat = false,
  });

  final int labelColumn;
  final int valueColumn;
  final int? unitColumn;
  final int? referenceColumn;
  final int? flagColumn;
  final bool valueIncludesUnit;
  final bool isKeyValueFormat;

  Map<String, Object?> toJson() => {
    'labelColumn': labelColumn,
    'valueColumn': valueColumn,
    'unitColumn': unitColumn,
    'referenceColumn': referenceColumn,
    'flagColumn': flagColumn,
    'valueIncludesUnit': valueIncludesUnit,
    'isKeyValueFormat': isKeyValueFormat,
  };

  factory TemplateColumnMapping.fromJson(Map<String, Object?> json) {
    return TemplateColumnMapping(
      labelColumn: _asInt(json['labelColumn']) ?? 0,
      valueColumn: _asInt(json['valueColumn']) ?? 1,
      unitColumn: _asInt(json['unitColumn']),
      referenceColumn: _asInt(json['referenceColumn']),
      flagColumn: _asInt(json['flagColumn']),
      valueIncludesUnit: json['valueIncludesUnit'] == true,
      isKeyValueFormat: json['isKeyValueFormat'] == true,
    );
  }

  static int? _asInt(Object? raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return null;
  }

  @override
  List<Object?> get props => [
    labelColumn,
    valueColumn,
    unitColumn,
    referenceColumn,
    flagColumn,
    valueIncludesUnit,
    isKeyValueFormat,
  ];
}

class LearnedLabelRule extends Equatable {
  const LearnedLabelRule({
    required this.normalizedRawLabel,
    this.canonicalCode,
    this.canonicalName,
    this.defaultUnit,
  });

  final String normalizedRawLabel;
  final String? canonicalCode;
  final String? canonicalName;
  final String? defaultUnit;

  Map<String, Object?> toJson() => {
    'normalizedRawLabel': normalizedRawLabel,
    'canonicalCode': canonicalCode,
    'canonicalName': canonicalName,
    'defaultUnit': defaultUnit,
  };

  factory LearnedLabelRule.fromJson(Map<String, Object?> json) {
    return LearnedLabelRule(
      normalizedRawLabel: _asString(json['normalizedRawLabel']) ?? '',
      canonicalCode: _asString(json['canonicalCode']),
      canonicalName: _asString(json['canonicalName']),
      defaultUnit: _asString(json['defaultUnit']),
    );
  }

  static String? _asString(Object? raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  @override
  List<Object?> get props => [
    normalizedRawLabel,
    canonicalCode,
    canonicalName,
    defaultUnit,
  ];
}

class LearnedLayoutTemplate extends Equatable {
  const LearnedLayoutTemplate({
    required this.id,
    required this.vendorName,
    required this.layoutHash,
    required this.delimiter,
    required this.expectedColumnCount,
    required this.headerColumns,
    required this.columnBuckets,
    required this.columnMapping,
    required this.labelRules,
    required this.confirmedCount,
    required this.updatedAt,
  });

  final String id;
  final String vendorName;
  final String layoutHash;
  final TemplateDelimiter delimiter;
  final int expectedColumnCount;
  final List<String> headerColumns;
  final List<int> columnBuckets;
  final TemplateColumnMapping columnMapping;
  final Map<String, LearnedLabelRule> labelRules;
  final int confirmedCount;
  final DateTime updatedAt;

  LearnedLayoutTemplate copyWith({
    String? id,
    String? vendorName,
    String? layoutHash,
    TemplateDelimiter? delimiter,
    int? expectedColumnCount,
    List<String>? headerColumns,
    List<int>? columnBuckets,
    TemplateColumnMapping? columnMapping,
    Map<String, LearnedLabelRule>? labelRules,
    int? confirmedCount,
    DateTime? updatedAt,
  }) {
    return LearnedLayoutTemplate(
      id: id ?? this.id,
      vendorName: vendorName ?? this.vendorName,
      layoutHash: layoutHash ?? this.layoutHash,
      delimiter: delimiter ?? this.delimiter,
      expectedColumnCount: expectedColumnCount ?? this.expectedColumnCount,
      headerColumns: headerColumns ?? this.headerColumns,
      columnBuckets: columnBuckets ?? this.columnBuckets,
      columnMapping: columnMapping ?? this.columnMapping,
      labelRules: labelRules ?? this.labelRules,
      confirmedCount: confirmedCount ?? this.confirmedCount,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> payloadToJson() => {
    'delimiter': delimiter.wireValue,
    'expectedColumnCount': expectedColumnCount,
    'headerColumns': headerColumns,
    'columnBuckets': columnBuckets,
    'columnMapping': columnMapping.toJson(),
    'labelRules': {
      for (final entry in labelRules.entries) entry.key: entry.value.toJson(),
    },
  };

  factory LearnedLayoutTemplate.fromStorageRow({
    required String id,
    required String vendorName,
    required String layoutHash,
    required int confirmedCount,
    required DateTime updatedAt,
    required Map<String, Object?> payload,
  }) {
    final rawHeaders = payload['headerColumns'];
    final headerColumns = rawHeaders is List<Object?>
        ? rawHeaders.whereType<String>().toList()
        : const <String>[];

    final rawBuckets = payload['columnBuckets'];
    final columnBuckets = rawBuckets is List<Object?>
        ? rawBuckets.whereType<num>().map((n) => n.toInt()).toList()
        : const <int>[];

    final rawMapping = payload['columnMapping'];
    final columnMapping = rawMapping is Map<String, Object?>
        ? TemplateColumnMapping.fromJson(rawMapping)
        : const TemplateColumnMapping(labelColumn: 0, valueColumn: 1);

    final rawRules = payload['labelRules'];
    final labelRules = <String, LearnedLabelRule>{};
    if (rawRules is Map<String, Object?>) {
      for (final entry in rawRules.entries) {
        final value = entry.value;
        if (value is Map<String, Object?>) {
          final parsed = LearnedLabelRule.fromJson(value);
          final key = parsed.normalizedRawLabel.isNotEmpty
              ? parsed.normalizedRawLabel
              : entry.key;
          labelRules[key] = parsed;
        }
      }
    }

    final rawColCount = payload['expectedColumnCount'];
    final expectedColumnCount = rawColCount is num ? rawColCount.toInt() : 2;

    return LearnedLayoutTemplate(
      id: id,
      vendorName: vendorName,
      layoutHash: layoutHash,
      delimiter: TemplateDelimiter.fromWire(
        payload['delimiter'] is String ? payload['delimiter']! as String : null,
      ),
      expectedColumnCount: expectedColumnCount,
      headerColumns: headerColumns,
      columnBuckets: columnBuckets,
      columnMapping: columnMapping,
      labelRules: labelRules,
      confirmedCount: confirmedCount,
      updatedAt: updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    vendorName,
    layoutHash,
    delimiter,
    expectedColumnCount,
    headerColumns,
    columnBuckets,
    columnMapping,
    labelRules,
    confirmedCount,
    updatedAt,
  ];
}

abstract class LayoutTemplateRepository {
  Future<Result<LearnedLayoutTemplate?>> findByHash(String layoutHash);

  Future<Result<List<LearnedLayoutTemplate>>> listAll();

  Future<Result<LearnedLayoutTemplate>> upsertConfirmedTemplate(
    LearnedLayoutTemplate template,
  );

  Future<Result<void>> deleteById(String id);

  Future<Result<void>> deleteAll();
}
