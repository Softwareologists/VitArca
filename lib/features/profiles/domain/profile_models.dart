import 'package:equatable/equatable.dart';
import 'package:open_health/core/fhir/fhir_resources.dart';
import 'package:open_health/core/utils/result.dart';

enum ProfileRelationship {
  self('self', 'Self'),
  spouse('spouse', 'Spouse'),
  parent('parent', 'Parent'),
  child('child', 'Child'),
  other('other', 'Other');

  const ProfileRelationship(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static ProfileRelationship? fromWire(String? value) {
    if (value == null || value.isEmpty) return null;
    for (final item in values) {
      if (item.wireValue == value) return item;
    }
    return null;
  }
}

enum ProfileGender {
  female('female', 'Female'),
  male('male', 'Male'),
  other('other', 'Other'),
  unknown('unknown', 'Prefer not to say');

  const ProfileGender(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static ProfileGender? fromWire(String? value) {
    if (value == null || value.isEmpty) return null;
    for (final item in values) {
      if (item.wireValue == value) return item;
    }
    return null;
  }
}

class ProfileAccentSwatch extends Equatable {
  const ProfileAccentSwatch({
    required this.id,
    required this.label,
    required this.hex,
  });

  final String id;
  final String label;
  final String hex;

  @override
  List<Object?> get props => [id, label, hex];
}

const List<ProfileAccentSwatch> kProfileAccentSwatches = [
  ProfileAccentSwatch(id: 'royal_blue', label: 'Royal Blue', hex: '#1B4D89'),
  ProfileAccentSwatch(id: 'plum', label: 'Plum', hex: '#5B3A8C'),
  ProfileAccentSwatch(id: 'forest', label: 'Forest', hex: '#1E5B40'),
  ProfileAccentSwatch(id: 'terracotta', label: 'Terracotta', hex: '#A84A32'),
  ProfileAccentSwatch(id: 'slate', label: 'Slate', hex: '#3B536E'),
  ProfileAccentSwatch(id: 'ochre', label: 'Ochre', hex: '#8C5A1B'),
];

class ProfileInput extends Equatable {
  const ProfileInput({
    required this.displayName,
    this.birthDate,
    this.gender,
    this.relationship,
    this.accentColorHex,
  });

  final String displayName;
  final String? birthDate;
  final ProfileGender? gender;
  final ProfileRelationship? relationship;
  final String? accentColorHex;

  @override
  List<Object?> get props => [
    displayName,
    birthDate,
    gender,
    relationship,
    accentColorHex,
  ];
}

class ProfileSummary extends Equatable {
  const ProfileSummary({
    required this.patient,
    required this.reportCount,
    required this.observationCount,
    this.latestReportId,
    this.latestReportDate,
    this.latestReportTitle,
    this.latestReportSource,
    this.latestNormalCount = 0,
    this.latestAbnormalCount = 0,
  });

  final FhirPatient patient;
  final int reportCount;
  final int observationCount;
  final String? latestReportId;
  final DateTime? latestReportDate;
  final String? latestReportTitle;
  final String? latestReportSource;
  final int latestNormalCount;
  final int latestAbnormalCount;

  String get id => patient.id;
  String get displayName => patient.displayName;
  String? get birthDate => patient.birthDate;
  ProfileGender? get gender => ProfileGender.fromWire(patient.gender);
  ProfileRelationship? get relationship =>
      ProfileRelationship.fromWire(patient.relationship);
  String get accentColorHex =>
      patient.accentColorHex ?? kProfileAccentSwatches.first.hex;

  String get initials {
    final words = displayName
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return '?';
    if (words.length == 1) {
      final first = words.first;
      return (first.length >= 2 ? first.substring(0, 2) : first).toUpperCase();
    }
    return '${words.first[0]}${words.last[0]}'.toUpperCase();
  }

  int? ageYearsAt(DateTime now) {
    final raw = patient.birthDate;
    if (raw == null || raw.isEmpty) return null;
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return null;
    int years = now.year - parsed.year;
    if (now.month < parsed.month ||
        (now.month == parsed.month && now.day < parsed.day)) {
      years -= 1;
    }
    return years < 0 ? null : years;
  }

  @override
  List<Object?> get props => [
    patient,
    reportCount,
    observationCount,
    latestReportId,
    latestReportDate,
    latestReportTitle,
    latestReportSource,
    latestNormalCount,
    latestAbnormalCount,
  ];
}

class ProfilesSnapshot extends Equatable {
  const ProfilesSnapshot({
    required this.profiles,
    required this.activeProfileId,
  });

  final List<ProfileSummary> profiles;
  final String? activeProfileId;

  ProfileSummary? get activeProfile {
    if (profiles.isEmpty) return null;
    if (activeProfileId != null) {
      for (final profile in profiles) {
        if (profile.id == activeProfileId) return profile;
      }
    }
    return profiles.first;
  }

  @override
  List<Object?> get props => [profiles, activeProfileId];
}

abstract class ProfileRepository {
  Future<Result<List<ProfileSummary>>> listProfiles();

  Future<Result<ProfileSummary?>> getProfileSummary(String profileId);

  Future<Result<void>> createProfile(FhirPatient patient);

  Future<Result<void>> updateProfile(FhirPatient patient);

  Future<Result<void>> deleteProfile(String profileId);

  Future<Result<String?>> getActiveProfileId();

  Future<Result<void>> setActiveProfileId(String? profileId);
}
