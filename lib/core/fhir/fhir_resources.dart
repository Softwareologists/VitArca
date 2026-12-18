import 'package:equatable/equatable.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/utils/result.dart';

sealed class FhirResource extends Equatable {
  const FhirResource();

  String get resourceType;
  String get id;
  SourceProvenance get provenance;

  Map<String, Object?> toJson();

  static Result<FhirResource> fromJson(Map<String, Object?> json) {
    final type = json['resourceType'];
    try {
      return switch (type) {
        'Patient' => Success(FhirPatient.fromJson(json)),
        'Observation' => Success(FhirObservation.fromJson(json)),
        'DiagnosticReport' => Success(FhirDiagnosticReport.fromJson(json)),
        'DocumentReference' => Success(FhirDocumentReference.fromJson(json)),
        _ => Failure(ValidationFailure('Unsupported FHIR resourceType: $type')),
      };
    } catch (error) {
      return Failure(
        ValidationFailure(
          'Malformed FHIR resource ($type): $error',
          cause: error,
        ),
      );
    }
  }
}

final class FhirPatient extends FhirResource {
  const FhirPatient({
    required this.id,
    required this.displayName,
    required this.provenance,
    this.birthDate,
    this.gender,
    this.relationship,
  });

  static const String _relationshipExtensionUrl =
      'urn:phr:patient-relationship';

  @override
  final String id;
  final String displayName;
  final String? birthDate;
  final String? gender;
  final String? relationship;
  @override
  final SourceProvenance provenance;

  @override
  String get resourceType => 'Patient';

  FhirPatient copyWith({
    String? displayName,
    String? birthDate,
    bool clearBirthDate = false,
    String? gender,
    bool clearGender = false,
    String? relationship,
    bool clearRelationship = false,
  }) {
    return FhirPatient(
      id: id,
      displayName: displayName ?? this.displayName,
      birthDate: clearBirthDate ? null : (birthDate ?? this.birthDate),
      gender: clearGender ? null : (gender ?? this.gender),
      relationship: clearRelationship
          ? null
          : (relationship ?? this.relationship),
      provenance: provenance,
    );
  }

  @override
  Map<String, Object?> toJson() {
    final extensions = <Map<String, Object?>>[
      if (relationship != null)
        {'url': _relationshipExtensionUrl, 'valueString': relationship},
    ];
    return {
      'resourceType': resourceType,
      'id': id,
      'meta': provenance.toFhirMeta(),
      'name': [
        {'text': displayName},
      ],
      if (birthDate != null) 'birthDate': birthDate,
      if (gender != null) 'gender': gender,
      if (extensions.isNotEmpty) 'extension': extensions,
    };
  }

  static FhirPatient fromJson(Map<String, Object?> json) {
    final id = _requireString(json, 'id');
    final provenance = _requireProvenance(json);
    final names = json['name'];
    if (names is! List ||
        names.isEmpty ||
        names.first is! Map<String, Object?>) {
      throw const FormatException('Patient missing name.');
    }
    final nameText = (names.first as Map<String, Object?>)['text'];
    if (nameText is! String || nameText.isEmpty) {
      throw const FormatException('Patient name.text is required.');
    }

    String? parsedRelationship;
    final rawExtensions = json['extension'];
    if (rawExtensions is List) {
      for (final ext in rawExtensions) {
        if (ext is! Map<String, Object?>) continue;
        final url = ext['url'];
        final value = ext['valueString'];
        if (value is! String || value.isEmpty) continue;
        if (url == _relationshipExtensionUrl) {
          parsedRelationship = value;
        }
      }
    }

    return FhirPatient(
      id: id,
      displayName: nameText,
      birthDate: json['birthDate'] is String
          ? json['birthDate'] as String
          : null,
      gender: json['gender'] is String ? json['gender'] as String : null,
      relationship: parsedRelationship,
      provenance: provenance,
    );
  }

  @override
  List<Object?> get props => [
    id,
    displayName,
    birthDate,
    gender,
    relationship,
    provenance,
  ];
}

final class FhirObservation extends FhirResource {
  const FhirObservation({
    required this.id,
    required this.patientId,
    required this.code,
    required this.effectiveDateTime,
    required this.provenance,
    this.reportId,
    this.valueQuantity,
    this.valueString,
    this.referenceRange = const [],
    this.interpretation,
    this.status = 'final',
    this.category = 'laboratory',
    this.specimen,
    this.sectionHeading,
  });

  static const String _reportIdExtensionUrl = 'urn:phr:report-id';
  static const String _sectionHeadingExtensionUrl = 'urn:phr:section-heading';
  static const String _categorySystem =
      'http://terminology.hl7.org/CodeSystem/observation-category';

  @override
  final String id;
  final String patientId;
  final String? reportId;
  final FhirCodeableConcept code;
  final DateTime effectiveDateTime;
  final FhirQuantity? valueQuantity;
  final String? valueString;
  final List<FhirReferenceRange> referenceRange;
  final ObservationInterpretation? interpretation;
  final String status;
  final String category;
  final Specimen? specimen;
  final String? sectionHeading;
  @override
  final SourceProvenance provenance;

  @override
  String get resourceType => 'Observation';

  FhirObservation copyWith({
    FhirCodeableConcept? code,
    ObservationInterpretation? interpretation,
  }) {
    return FhirObservation(
      id: id,
      patientId: patientId,
      reportId: reportId,
      code: code ?? this.code,
      effectiveDateTime: effectiveDateTime,
      valueQuantity: valueQuantity,
      valueString: valueString,
      referenceRange: referenceRange,
      interpretation: interpretation ?? this.interpretation,
      status: status,
      category: category,
      specimen: specimen,
      sectionHeading: sectionHeading,
      provenance: provenance,
    );
  }

  @override
  Map<String, Object?> toJson() => {
    'resourceType': resourceType,
    'id': id,
    'meta': provenance.toFhirMeta(),
    'status': status,
    'category': [
      {
        'coding': [
          {'system': _categorySystem, 'code': category},
        ],
      },
    ],
    'code': code.toJson(),
    'subject': {'reference': 'Patient/$patientId'},
    'effectiveDateTime': effectiveDateTime.toUtc().toIso8601String(),
    if (valueQuantity != null) 'valueQuantity': valueQuantity!.toJson(),
    if (valueString != null) 'valueString': valueString,
    if (referenceRange.isNotEmpty)
      'referenceRange': referenceRange.map((r) => r.toJson()).toList(),
    if (interpretation != null)
      'interpretation': [interpretation!.toCodeableConcept().toJson()],
    if (specimen != null) 'specimen': {'display': specimen!.label},
    if (reportId != null || sectionHeading != null)
      'extension': [
        if (reportId != null)
          {'url': _reportIdExtensionUrl, 'valueString': reportId},
        if (sectionHeading != null)
          {'url': _sectionHeadingExtensionUrl, 'valueString': sectionHeading},
      ],
  };

  static FhirObservation fromJson(Map<String, Object?> json) {
    final id = _requireString(json, 'id');
    final provenance = _requireProvenance(json);
    final patientId = _extractPatientReferenceId(json);
    final rawCode = json['code'];
    if (rawCode is! Map<String, Object?>) {
      throw const FormatException('Observation missing code.');
    }
    final effectiveStr = _requireString(json, 'effectiveDateTime');
    final effective = DateTime.parse(effectiveStr).toUtc();

    final rawRanges = json['referenceRange'];
    final ranges = <FhirReferenceRange>[];
    if (rawRanges is List) {
      for (final item in rawRanges) {
        if (item is Map<String, Object?>) {
          ranges.add(FhirReferenceRange.fromJson(item));
        }
      }
    }

    String parsedCategory = 'laboratory';
    final rawCategory = json['category'];
    if (rawCategory is List && rawCategory.isNotEmpty) {
      final first = rawCategory.first;
      if (first is Map<String, Object?>) {
        final concept = FhirCodeableConcept.fromJson(first);
        if (concept.coding.isNotEmpty) {
          parsedCategory = concept.coding.first.code;
        }
      }
    }

    String? parsedReportId;
    String? parsedSectionHeading;
    final rawExtensions = json['extension'];
    if (rawExtensions is List) {
      for (final ext in rawExtensions) {
        if (ext is! Map<String, Object?> || ext['valueString'] is! String) {
          continue;
        }
        final value = ext['valueString'] as String;
        if (ext['url'] == _reportIdExtensionUrl) parsedReportId = value;
        if (ext['url'] == _sectionHeadingExtensionUrl) {
          parsedSectionHeading = value;
        }
      }
    }

    Specimen? parsedSpecimen;
    final rawSpecimen = json['specimen'];
    if (rawSpecimen is Map<String, Object?> &&
        rawSpecimen['display'] is String) {
      parsedSpecimen = Specimen.fromLabel(rawSpecimen['display'] as String);
    }

    final rawQty = json['valueQuantity'];
    return FhirObservation(
      id: id,
      patientId: patientId,
      reportId: parsedReportId,
      code: FhirCodeableConcept.fromJson(rawCode),
      effectiveDateTime: effective,
      valueQuantity: rawQty is Map<String, Object?>
          ? FhirQuantity.fromJson(rawQty)
          : null,
      valueString: json['valueString'] is String
          ? json['valueString'] as String
          : null,
      referenceRange: ranges,
      interpretation: ObservationInterpretation.fromFhirJson(
        json['interpretation'],
      ),
      status: json['status'] is String ? json['status'] as String : 'final',
      category: parsedCategory,
      specimen: parsedSpecimen,
      sectionHeading: parsedSectionHeading,
      provenance: provenance,
    );
  }

  @override
  List<Object?> get props => [
    id,
    patientId,
    reportId,
    code,
    effectiveDateTime,
    valueQuantity,
    valueString,
    referenceRange,
    interpretation,
    status,
    category,
    specimen,
    sectionHeading,
    provenance,
  ];
}

final class FhirDiagnosticReport extends FhirResource {
  const FhirDiagnosticReport({
    required this.id,
    required this.patientId,
    required this.title,
    required this.effectiveDateTime,
    required this.provenance,
    this.observationIds = const [],
    this.attachmentSha256,
    this.status = 'final',
  });

  static const String _shaPrefix = 'urn:sha256:';

  @override
  final String id;
  final String patientId;
  final String title;
  final DateTime effectiveDateTime;
  final List<String> observationIds;
  final String? attachmentSha256;
  final String status;
  @override
  final SourceProvenance provenance;

  @override
  String get resourceType => 'DiagnosticReport';

  FhirDiagnosticReport copyWith({
    String? attachmentSha256,
    bool clearAttachment = false,
  }) {
    return FhirDiagnosticReport(
      id: id,
      patientId: patientId,
      title: title,
      effectiveDateTime: effectiveDateTime,
      observationIds: observationIds,
      attachmentSha256: clearAttachment
          ? null
          : (attachmentSha256 ?? this.attachmentSha256),
      status: status,
      provenance: provenance,
    );
  }

  @override
  Map<String, Object?> toJson() => {
    'resourceType': resourceType,
    'id': id,
    'meta': provenance.toFhirMeta(),
    'status': status,
    'code': {'text': title},
    'subject': {'reference': 'Patient/$patientId'},
    'effectiveDateTime': effectiveDateTime.toUtc().toIso8601String(),
    if (observationIds.isNotEmpty)
      'result': observationIds
          .map((obsId) => {'reference': 'Observation/$obsId'})
          .toList(),
    if (attachmentSha256 != null)
      'presentedForm': [
        {
          'contentType': 'application/pdf',
          'url': '$_shaPrefix$attachmentSha256',
          'title': title,
        },
      ],
  };

  static FhirDiagnosticReport fromJson(Map<String, Object?> json) {
    final id = _requireString(json, 'id');
    final provenance = _requireProvenance(json);
    final patientId = _extractPatientReferenceId(json);
    final rawCode = json['code'];
    if (rawCode is! Map<String, Object?> || rawCode['text'] is! String) {
      throw const FormatException('DiagnosticReport missing code.text.');
    }
    final effective = DateTime.parse(_requireString(json, 'effectiveDateTime'))
        .toUtc();

    final obsIds = <String>[];
    final rawResult = json['result'];
    if (rawResult is List) {
      for (final ref in rawResult) {
        if (ref is Map<String, Object?> && ref['reference'] is String) {
          final reference = ref['reference'] as String;
          if (reference.startsWith('Observation/')) {
            obsIds.add(reference.substring('Observation/'.length));
          }
        }
      }
    }

    String? sha256;
    final presented = json['presentedForm'];
    if (presented is List && presented.isNotEmpty) {
      final first = presented.first;
      if (first is Map<String, Object?> && first['url'] is String) {
        final url = first['url'] as String;
        if (url.startsWith(_shaPrefix)) {
          sha256 = url.substring(_shaPrefix.length);
        }
      }
    }

    return FhirDiagnosticReport(
      id: id,
      patientId: patientId,
      title: rawCode['text'] as String,
      effectiveDateTime: effective,
      observationIds: obsIds,
      attachmentSha256: sha256,
      status: json['status'] is String ? json['status'] as String : 'final',
      provenance: provenance,
    );
  }

  @override
  List<Object?> get props => [
    id,
    patientId,
    title,
    effectiveDateTime,
    observationIds,
    attachmentSha256,
    status,
    provenance,
  ];
}

final class FhirDocumentReference extends FhirResource {
  const FhirDocumentReference({
    required this.id,
    required this.patientId,
    required this.title,
    required this.contentType,
    required this.sha256,
    required this.sizeBytes,
    required this.date,
    required this.provenance,
  });

  static const String _shaPrefix = 'urn:sha256:';

  @override
  final String id;
  final String patientId;
  final String title;
  final String contentType;
  final String sha256;
  final int sizeBytes;
  final DateTime date;
  @override
  final SourceProvenance provenance;

  @override
  String get resourceType => 'DocumentReference';

  @override
  Map<String, Object?> toJson() => {
    'resourceType': resourceType,
    'id': id,
    'meta': provenance.toFhirMeta(),
    'status': 'current',
    'subject': {'reference': 'Patient/$patientId'},
    'date': date.toUtc().toIso8601String(),
    'description': title,
    'content': [
      {
        'attachment': {
          'contentType': contentType,
          'url': '$_shaPrefix$sha256',
          'size': sizeBytes,
          'title': title,
        },
      },
    ],
  };

  static FhirDocumentReference fromJson(Map<String, Object?> json) {
    final id = _requireString(json, 'id');
    final provenance = _requireProvenance(json);
    final patientId = _extractPatientReferenceId(json);
    final date = DateTime.parse(_requireString(json, 'date')).toUtc();
    final content = json['content'];
    if (content is! List ||
        content.isEmpty ||
        content.first is! Map<String, Object?>) {
      throw const FormatException('DocumentReference missing content.');
    }
    final attachment = (content.first as Map<String, Object?>)['attachment'];
    if (attachment is! Map<String, Object?>) {
      throw const FormatException('DocumentReference missing attachment.');
    }
    final url = _requireString(attachment, 'url');
    if (!url.startsWith(_shaPrefix)) {
      throw const FormatException('DocumentReference url must be urn:sha256:.');
    }
    final contentType = _requireString(attachment, 'contentType');
    final size = attachment['size'];
    if (size is! int) {
      throw const FormatException('DocumentReference missing integer size.');
    }
    final title = json['description'] is String
        ? json['description'] as String
        : (attachment['title'] is String
              ? attachment['title'] as String
              : 'Document');

    return FhirDocumentReference(
      id: id,
      patientId: patientId,
      title: title,
      contentType: contentType,
      sha256: url.substring(_shaPrefix.length),
      sizeBytes: size,
      date: date,
      provenance: provenance,
    );
  }

  @override
  List<Object?> get props => [
    id,
    patientId,
    title,
    contentType,
    sha256,
    sizeBytes,
    date,
    provenance,
  ];
}

class FhirBundle extends Equatable {
  const FhirBundle({
    required this.id,
    required this.timestamp,
    required this.entries,
    this.type = 'collection',
  });

  final String id;
  final String type;
  final DateTime timestamp;
  final List<FhirResource> entries;

  Map<String, Object?> toJson() => {
    'resourceType': 'Bundle',
    'id': id,
    'type': type,
    'timestamp': timestamp.toUtc().toIso8601String(),
    'entry': entries
        .map(
          (resource) => {
            'fullUrl': 'urn:phr:${resource.resourceType}/${resource.id}',
            'resource': resource.toJson(),
          },
        )
        .toList(),
  };

  static Result<FhirBundle> fromJson(Map<String, Object?> json) {
    if (json['resourceType'] != 'Bundle') {
      return const Failure(
        ValidationFailure('Expected resourceType "Bundle".'),
      );
    }
    try {
      final id = _requireString(json, 'id');
      final type = json['type'] is String
          ? json['type'] as String
          : 'collection';
      final timestamp = DateTime.parse(_requireString(json, 'timestamp'))
          .toUtc();
      final rawEntries = json['entry'];
      if (rawEntries is! List) {
        return const Failure(
          ValidationFailure('Bundle missing "entry" array.'),
        );
      }
      final parsedEntries = <FhirResource>[];
      for (final rawEntry in rawEntries) {
        if (rawEntry is! Map<String, Object?>) {
          return const Failure(ValidationFailure('Invalid Bundle entry.'));
        }
        final resource = rawEntry['resource'];
        if (resource is! Map<String, Object?>) {
          return const Failure(
            ValidationFailure('Bundle entry missing resource object.'),
          );
        }
        final parsed = FhirResource.fromJson(resource);
        if (parsed is Failure<FhirResource>) {
          return Failure(parsed.error);
        }
        parsedEntries.add((parsed as Success<FhirResource>).value);
      }
      return Success(
        FhirBundle(
          id: id,
          type: type,
          timestamp: timestamp,
          entries: parsedEntries,
        ),
      );
    } catch (error) {
      return Failure(
        ValidationFailure('Invalid FHIR Bundle: $error', cause: error),
      );
    }
  }

  @override
  List<Object?> get props => [id, type, timestamp, entries];
}

String _requireString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! String || value.isEmpty) {
    throw FormatException('Missing required string "$key".');
  }
  return value;
}

SourceProvenance _requireProvenance(Map<String, Object?> json) {
  final rawMeta = json['meta'];
  final provenance = rawMeta is Map<String, Object?>
      ? SourceProvenance.fromFhirMeta(rawMeta)
      : null;
  if (provenance == null) {
    throw const FormatException(
      'Resource missing ${Brand.name} provenance meta.',
    );
  }
  return provenance;
}

String _extractPatientReferenceId(Map<String, Object?> json) {
  final subject = json['subject'];
  if (subject is! Map<String, Object?> || subject['reference'] is! String) {
    throw const FormatException('Resource missing subject.reference.');
  }
  final reference = subject['reference'] as String;
  if (!reference.startsWith('Patient/')) {
    throw FormatException('Invalid patient reference: $reference');
  }
  return reference.substring('Patient/'.length);
}
