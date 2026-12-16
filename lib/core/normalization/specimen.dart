/// The kind of sample a lab result was measured in.
///
/// Blood covers serum, plasma and whole blood. [unknown] marks rows whose
/// report gave no section or specimen.
enum Specimen {
  blood('blood', 'Blood'),
  urine('urine', 'Urine'),
  stool('stool', 'Stool'),
  other('other', 'Other'),
  unknown('unknown', 'Unknown');

  const Specimen(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static Specimen fromWire(String? raw) {
    for (final value in Specimen.values) {
      if (value.wireValue == raw) return value;
    }
    return Specimen.unknown;
  }

  /// Reads a specimen stored as its display label or wire value, or named
  /// by another app, as in "Serum" or "Whole blood".
  static Specimen fromLabel(String raw) {
    final lower = raw.trim().toLowerCase();
    for (final value in Specimen.values) {
      if (value.label.toLowerCase() == lower || value.wireValue == lower) {
        return value;
      }
    }
    final words = lower.split(RegExp(r'[^a-z]+')).toSet();
    if (words.intersection(_bloodWords).isNotEmpty) return Specimen.blood;
    if (words.intersection(_urineWords).isNotEmpty) return Specimen.urine;
    if (words.intersection(_stoolWords).isNotEmpty) return Specimen.stool;
    return Specimen.other;
  }

  static const _bloodWords = {'serum', 'plasma', 'blood', 'venous'};
  static const _urineWords = {'urine', 'urinary'};
  static const _stoolWords = {'stool', 'faeces', 'feces', 'faecal', 'fecal'};

  /// Maps a LOINC `SYSTEM` axis value to a specimen.
  static Specimen fromLoincSystem(String system) {
    final lower = system.trim().toLowerCase();
    if (lower.isEmpty) return Specimen.unknown;
    const bloodPrefixes = ['ser', 'plas', 'bld', 'rbc', 'wbc', 'plt'];
    if (bloodPrefixes.any(lower.startsWith)) return Specimen.blood;
    if (lower.startsWith('urine')) return Specimen.urine;
    if (lower.startsWith('stool')) return Specimen.stool;
    return Specimen.other;
  }
}
