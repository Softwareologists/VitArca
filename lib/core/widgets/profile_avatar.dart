import 'package:material_ui/material_ui.dart';
import 'package:open_health/features/profiles/domain/profile_models.dart';

Color parseProfileAccentColor(
  String hex, {
  Color fallback = const Color(0xFF1B4D89),
}) {
  final cleaned = hex.trim().replaceFirst('#', '');
  if (cleaned.length == 6) {
    final value = int.tryParse('FF$cleaned', radix: 16);
    if (value != null) return Color(value);
  }
  if (cleaned.length == 8) {
    final value = int.tryParse(cleaned, radix: 16);
    if (value != null) return Color(value);
  }
  return fallback;
}

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.initials,
    required this.accentColorHex,
    this.size = 48,
    this.borderRadius = 16,
  });

  final String initials;
  final String accentColorHex;
  final double size;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final baseColor = parseProfileAccentColor(accentColorHex);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = Color.alphaBlend(
      baseColor.withValues(alpha: isDark ? 0.34 : 0.16),
      Theme.of(context).colorScheme.surface,
    );
    final fg = isDark
        ? Color.lerp(baseColor, const Color(0xFFFFFFFF), 0.68)!
        : Color.lerp(baseColor, const Color(0xFF0B1320), 0.28)!;

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: baseColor.withValues(alpha: isDark ? 0.45 : 0.25),
        ),
      ),
      child: Text(
        initials,
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(color: fg, fontWeight: FontWeight.w700),
      ),
    );
  }
}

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

String formatShortDate(DateTime date) {
  const months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final local = date.toLocal();
  final day = local.day.toString().padLeft(2, '0');
  final month = months[local.month - 1];
  return '$day $month ${local.year}';
}
