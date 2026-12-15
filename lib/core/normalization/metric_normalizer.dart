import 'package:equatable/equatable.dart';
import 'package:open_health/core/errors/app_failure.dart';
import 'package:open_health/core/fhir/fhir_resources.dart';
import 'package:open_health/core/fhir/fhir_types.dart';
import 'package:open_health/core/normalization/metric_catalog.dart';
import 'package:open_health/core/utils/result.dart';

class UnitNormalizer {
  static const Map<String, String> _unitAliases = {
    'mg/dl': 'mg/dL',
    'mmol/l': 'mmol/L',
    'mmol/mol': 'mmol/mol',
    'umol/l': 'umol/L',
    'pmol/l': 'pmol/L',
    'g/dl': 'g/dL',
    'g/l': 'g/L',
    'ng/dl': 'ng/dL',
    'uiu/ml': 'uIU/mL',
    'miu/l': 'mIU/L',
    '10*3/ul': '10*3/uL',
    '10^3/ul': '10*3/uL',
    'x10^3/ul': '10*3/uL',
    'k/ul': '10*3/uL',
    'thou/ul': '10*3/uL',
    '10*9/l': '10*9/L',
    '10^9/l': '10*9/L',
    'x10^9/l': '10*9/L',
    '/ul': '/uL',
    'cells/ul': '/uL',
    'ml/min/1.73m2': 'mL/min/1.73m2',
    'ml/min/1.73m^2': 'mL/min/1.73m2',
    'u/l': 'U/L',
    'iu/l': 'U/L',
    'mmhg': 'mm[Hg]',
    'mm[hg]': 'mm[Hg]',
    '/min': '/min',
    'bpm': '/min',
    'beats/min': '/min',
    'kg': 'kg',
    'kilograms': 'kg',
    'lb': 'lb',
    'lbs': 'lb',
    'pounds': 'lb',
    'steps': 'steps',
    'count': 'steps',
    '%': '%',
    'percent': '%',
  };

  static String canonicalize(String rawUnit) {
    final compact = rawUnit
        .trim()
        .replaceAll('\u00B5', 'u')
        .replaceAll('\u03BC', 'u')
        .replaceAll(RegExp(r'\s+'), '');
    final mapped = _unitAliases[compact.toLowerCase()];
    return mapped ?? rawUnit.trim();
  }
}

class NormalizedObservation extends Equatable {
  const NormalizedObservation({
    required this.observation,
    required this.canonicalCode,
    required this.canonicalDisplayName,
    this.normalizedValue,
    this.normalizedUnit,
    this.normalizedRefLow,
    this.normalizedRefHigh,
    this.interpretation,
  });

  final FhirObservation observation;
  final String canonicalCode;
  final String canonicalDisplayName;
  final double? normalizedValue;
  final String? normalizedUnit;
  final double? normalizedRefLow;
  final double? normalizedRefHigh;
  final ObservationInterpretation? interpretation;

  @override
  List<Object?> get props => [
    observation,
    canonicalCode,
    canonicalDisplayName,
    normalizedValue,
    normalizedUnit,
    normalizedRefLow,
    normalizedRefHigh,
    interpretation,
  ];
}

class MetricNormalizer {
  MetricNormalizer({List<MetricDefinition>? catalog})
    : _definitions = catalog ?? MetricCatalog.builtIn {
    for (final def in _definitions) {
      _byLoinc[def.loincCode.toLowerCase()] = def;
      _byAlias[_normalizeLabel(def.canonicalName)] = def;
      for (final alias in def.aliases) {
        _byAlias[_normalizeLabel(alias)] = def;
      }
    }
  }

  static const String loincSystem = 'http://loinc.org';

  final List<MetricDefinition> _definitions;
  final Map<String, MetricDefinition> _byLoinc = {};
  final Map<String, MetricDefinition> _byAlias = {};

  MetricDefinition? definitionForCode(String canonicalCode) {
    return _byLoinc[canonicalCode.toLowerCase()];
  }

  List<String> aliasesForCode(String canonicalCode) {
    final def = definitionForCode(canonicalCode);
    if (def == null) return const [];
    return [def.canonicalName, ...def.aliases];
  }

  Set<String> matchingCanonicalCodes(String query) {
    final trimmedLower = query.trim().toLowerCase();
    final normalized = _normalizeLabel(query);
    if (normalized.isEmpty && trimmedLower.isEmpty) return const {};

    final matches = <String>{};
    for (final def in _definitions) {
      if (trimmedLower.isNotEmpty &&
          def.loincCode.toLowerCase().contains(trimmedLower)) {
        matches.add(def.loincCode.toLowerCase());
        continue;
      }
      if (normalized.isEmpty) continue;
      if (_normalizeLabel(def.canonicalName).contains(normalized) ||
          def.aliases.any(
            (alias) => _normalizeLabel(alias).contains(normalized),
          )) {
        matches.add(def.loincCode.toLowerCase());
      }
    }
    return matches;
  }

  MetricDefinition? resolveMetric(String rawLabel) {
    final normalized = _normalizeLabel(rawLabel);
    if (normalized.isEmpty) return null;
    return _byLoinc[normalized] ?? _byAlias[normalized];
  }

  MetricDefinition? resolveCode(FhirCodeableConcept concept) {
    for (final coding in concept.coding) {
      if (coding.system == loincSystem) {
        final match = _byLoinc[coding.code.toLowerCase()];
        if (match != null) return match;
      }
    }
    if (concept.text != null) {
      final byText = resolveMetric(concept.text!);
      if (byText != null) return byText;
    }
    for (final coding in concept.coding) {
      if (coding.display != null) {
        final byDisplay = resolveMetric(coding.display!);
        if (byDisplay != null) return byDisplay;
      }
    }
    return null;
  }

  Result<double> convertValue({
    required String loincCode,
    required double value,
    required String fromUnit,
    required String toUnit,
  }) {
    final def = _byLoinc[loincCode.toLowerCase()];
    if (def == null) {
      return Failure(
        ValidationFailure('Unknown LOINC metric code: $loincCode'),
      );
    }

    final from = UnitNormalizer.canonicalize(fromUnit);
    final to = UnitNormalizer.canonicalize(toUnit);
    if (from == to) return Success(value);

    final toCanonical = def.toCanonicalConverters[from];
    if (toCanonical == null) {
      return Failure(
        ValidationFailure(
          'Unsupported source unit "$fromUnit" for ${def.canonicalName}.',
        ),
      );
    }
    final canonicalValue = toCanonical(value);

    if (to == def.canonicalUnit) {
      return Success(canonicalValue);
    }

    final fromCanonical = def.fromCanonicalConverters[to];
    if (fromCanonical == null) {
      return Failure(
        ValidationFailure(
          'Unsupported target unit "$toUnit" for ${def.canonicalName}.',
        ),
      );
    }
    return Success(fromCanonical(canonicalValue));
  }

  ObservationInterpretation evaluateInterpretation({
    required double value,
    double? refLow,
    double? refHigh,
  }) {
    if (refLow == null && refHigh == null) {
      return ObservationInterpretation.unknown;
    }
    if (refLow != null && value < refLow) {
      return ObservationInterpretation.low;
    }
    if (refHigh != null && value > refHigh) {
      return ObservationInterpretation.high;
    }
    return ObservationInterpretation.normal;
  }

  NormalizedObservation normalizeObservation(FhirObservation observation) {
    final definition = resolveCode(observation.code);
    final fallbackLabel =
        observation.code.text ??
        (observation.code.coding.isNotEmpty
            ? (observation.code.coding.first.display ??
                  observation.code.coding.first.code)
            : 'unknown');

    final canonicalCode =
        definition?.loincCode ?? _customCodeForLabel(fallbackLabel);
    final canonicalName = definition?.canonicalName ?? fallbackLabel;

    final quantity = observation.valueQuantity;
    double? normValue = quantity?.value;
    String? normUnit = quantity != null
        ? UnitNormalizer.canonicalize(quantity.unit)
        : null;

    if (definition != null && quantity != null) {
      final converted = convertValue(
        loincCode: definition.loincCode,
        value: quantity.value,
        fromUnit: quantity.unit,
        toUnit: definition.canonicalUnit,
      );
      if (converted is Success<double>) {
        normValue = converted.value;
        normUnit = definition.canonicalUnit;
      }
    }

    double? refLow;
    double? refHigh;
    if (observation.referenceRange.isNotEmpty) {
      final primaryRange = observation.referenceRange.first;
      refLow = _convertRangeBound(primaryRange.low, definition);
      refHigh = _convertRangeBound(primaryRange.high, definition);
    } else if (definition != null) {
      refLow = definition.defaultRefLow;
      refHigh = definition.defaultRefHigh;
    }

    var interpretation = observation.interpretation;
    if (normValue != null && (refLow != null || refHigh != null)) {
      interpretation = evaluateInterpretation(
        value: normValue,
        refLow: refLow,
        refHigh: refHigh,
      );
    }

    var enrichedCode = observation.code;
    if (definition != null &&
        !observation.code.coding.any(
          (c) => c.system == loincSystem && c.code == definition.loincCode,
        )) {
      enrichedCode = FhirCodeableConcept(
        coding: [
          ...observation.code.coding,
          FhirCoding(
            system: loincSystem,
            code: definition.loincCode,
            display: definition.canonicalName,
          ),
        ],
        text: observation.code.text ?? definition.canonicalName,
      );
    }

    final updatedObservation = observation.copyWith(
      code: enrichedCode,
      interpretation: interpretation,
    );

    return NormalizedObservation(
      observation: updatedObservation,
      canonicalCode: canonicalCode,
      canonicalDisplayName: canonicalName,
      normalizedValue: normValue,
      normalizedUnit: normUnit,
      normalizedRefLow: refLow,
      normalizedRefHigh: refHigh,
      interpretation: interpretation,
    );
  }

  double? _convertRangeBound(
    FhirQuantity? bound,
    MetricDefinition? definition,
  ) {
    if (bound == null) return null;
    if (definition == null) return bound.value;
    final converted = convertValue(
      loincCode: definition.loincCode,
      value: bound.value,
      fromUnit: bound.unit,
      toUnit: definition.canonicalUnit,
    );
    return converted is Success<double> ? converted.value : bound.value;
  }

  static String _normalizeLabel(String label) {
    return label.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  }

  static String _customCodeForLabel(String label) {
    final slug = label
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return 'custom:${slug.isEmpty ? 'unknown' : slug}';
  }
}
