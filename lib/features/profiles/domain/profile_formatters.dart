import 'package:vitarca/features/profiles/domain/profile_models.dart';

String formatProfileMetaLine(ProfileSummary profile, {DateTime? now}) {
  final parts = <String>[];
  final rel = profile.relationship;
  if (rel != null) {
    parts.add(rel.label);
  }
  final age = profile.ageYearsAt(now ?? DateTime.now());
  if (age != null) {
    parts.add('$age yrs');
  }
  final gender = profile.gender;
  if (gender != null && gender != ProfileGender.unknown) {
    parts.add(gender.label);
  }
  if (parts.isEmpty) {
    return 'Personal profile';
  }
  return parts.join(' · ');
}
