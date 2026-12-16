import 'package:vitarca/core/normalization/metric_catalog.dart';

const List<String> kClinicalPanelOrder = <String>[
  'Blood Sugar & Metabolic',
  'Lipid Profile',
  'Complete Blood Count',
  'Kidney Function',
  'Liver Function',
  'Thyroid Panel',
  'Urine Analysis',
  'Stool Examination',
  'Serology',
  'Vitals & Cardiovascular',
  'Activity',
];

const String kFallbackPanelName = 'Other Results';

int compareClinicalPanelNames(String a, String b) {
  if (a == b) return 0;
  if (a == kFallbackPanelName) return 1;
  if (b == kFallbackPanelName) return -1;
  final indexA = kClinicalPanelOrder.indexOf(a);
  final indexB = kClinicalPanelOrder.indexOf(b);
  if (indexA >= 0 && indexB >= 0) return indexA.compareTo(indexB);
  if (indexA >= 0) return -1;
  if (indexB >= 0) return 1;
  return a.compareTo(b);
}

/// The app panel for a LOINC `CLASS` value, or null when no app panel fits.
String? panelForLoincClass(String loincClass) {
  final upper = loincClass.trim().toUpperCase();
  if (upper == 'UA' || upper.startsWith('UA.')) return 'Urine Analysis';
  if (upper == 'HEM/BC' || upper.startsWith('HEM/BC.')) {
    return 'Complete Blood Count';
  }
  if (upper == 'SERO' || upper.startsWith('SERO.')) return 'Serology';
  return null;
}

/// Picks the app panel for a reading: the catalog panel first, then the panel
/// of the printed section, then the LOINC class, then the category.
String resolvePanelName({
  MetricDefinition? definition,
  String? sectionPanel,
  String? loincClass,
  String? category,
}) {
  if (definition != null) return definition.panelName;
  if (sectionPanel != null && sectionPanel.isNotEmpty) return sectionPanel;
  final fromClass = loincClass == null ? null : panelForLoincClass(loincClass);
  if (fromClass != null) return fromClass;
  return switch (category) {
    'vital-signs' => 'Vitals & Cardiovascular',
    'activity' => 'Activity',
    _ => kFallbackPanelName,
  };
}
