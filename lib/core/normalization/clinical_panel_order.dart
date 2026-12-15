const List<String> kClinicalPanelOrder = <String>[
  'Blood Sugar & Metabolic',
  'Lipid Profile',
  'Complete Blood Count',
  'Kidney Function',
  'Liver Function',
  'Thyroid Panel',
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
