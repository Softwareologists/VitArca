import 'package:equatable/equatable.dart';

class FhirCoding extends Equatable {
  const FhirCoding({required this.system, required this.code, this.display});

  final String system;
  final String code;
  final String? display;

  Map<String, Object?> toJson() => {
    'system': system,
    'code': code,
    if (display != null) 'display': display,
  };

  static FhirCoding fromJson(Map<String, Object?> json) {
    final system = json['system'];
    final code = json['code'];
    final display = json['display'];
    if (system is! String || code is! String) {
      throw const FormatException('Invalid FhirCoding: missing system/code.');
    }
    return FhirCoding(
      system: system,
      code: code,
      display: display is String ? display : null,
    );
  }

  @override
  List<Object?> get props => [system, code, display];
}

class FhirCodeableConcept extends Equatable {
  const FhirCodeableConcept({this.coding = const [], this.text});

  final List<FhirCoding> coding;
  final String? text;

  Map<String, Object?> toJson() => {
    if (coding.isNotEmpty) 'coding': coding.map((c) => c.toJson()).toList(),
    if (text != null) 'text': text,
  };

  static FhirCodeableConcept fromJson(Map<String, Object?> json) {
    final rawCoding = json['coding'];
    final parsedCoding = <FhirCoding>[];
    if (rawCoding is List) {
      for (final item in rawCoding) {
        if (item is Map<String, Object?>) {
          parsedCoding.add(FhirCoding.fromJson(item));
        }
      }
    }
    final text = json['text'];
    return FhirCodeableConcept(
      coding: parsedCoding,
      text: text is String ? text : null,
    );
  }

  @override
  List<Object?> get props => [coding, text];
}

class FhirQuantity extends Equatable {
  const FhirQuantity({
    required this.value,
    required this.unit,
    this.system = 'http://unitsofmeasure.org',
    String? code,
  }) : code = code ?? unit;

  final double value;
  final String unit;
  final String system;
  final String code;

  Map<String, Object?> toJson() => {
    'value': value,
    'unit': unit,
    'system': system,
    'code': code,
  };

  static FhirQuantity fromJson(Map<String, Object?> json) {
    final value = json['value'];
    final unit = json['unit'];
    if (value is! num || unit is! String) {
      throw const FormatException('Invalid FhirQuantity: missing value/unit.');
    }
    final system = json['system'];
    final code = json['code'];
    return FhirQuantity(
      value: value.toDouble(),
      unit: unit,
      system: system is String ? system : 'http://unitsofmeasure.org',
      code: code is String ? code : unit,
    );
  }

  @override
  List<Object?> get props => [value, unit, system, code];
}

class FhirReferenceRange extends Equatable {
  const FhirReferenceRange({this.low, this.high, this.text});

  final FhirQuantity? low;
  final FhirQuantity? high;
  final String? text;

  Map<String, Object?> toJson() => {
    if (low != null) 'low': low!.toJson(),
    if (high != null) 'high': high!.toJson(),
    if (text != null) 'text': text,
  };

  static FhirReferenceRange fromJson(Map<String, Object?> json) {
    final low = json['low'];
    final high = json['high'];
    final text = json['text'];
    return FhirReferenceRange(
      low: low is Map<String, Object?> ? FhirQuantity.fromJson(low) : null,
      high: high is Map<String, Object?> ? FhirQuantity.fromJson(high) : null,
      text: text is String ? text : null,
    );
  }

  @override
  List<Object?> get props => [low, high, text];
}

enum ObservationInterpretation {
  normal('N', 'Normal'),
  low('L', 'Low'),
  high('H', 'High'),
  criticalLow('LL', 'Critical low'),
  criticalHigh('HH', 'Critical high'),
  abnormal('A', 'Abnormal'),
  unknown('U', 'Unknown');

  const ObservationInterpretation(this.code, this.display);

  static const String system =
      'http://terminology.hl7.org/CodeSystem/v3-ObservationInterpretation';

  final String code;
  final String display;

  FhirCodeableConcept toCodeableConcept() {
    return FhirCodeableConcept(
      coding: [FhirCoding(system: system, code: code, display: display)],
      text: display,
    );
  }

  static ObservationInterpretation fromCode(String code) {
    for (final value in values) {
      if (value.code == code) return value;
    }
    return ObservationInterpretation.unknown;
  }

  static ObservationInterpretation? fromFhirJson(Object? rawList) {
    if (rawList is! List || rawList.isEmpty) return null;
    final first = rawList.first;
    if (first is! Map<String, Object?>) return null;
    final concept = FhirCodeableConcept.fromJson(first);
    if (concept.coding.isEmpty) return null;
    return fromCode(concept.coding.first.code);
  }
}
