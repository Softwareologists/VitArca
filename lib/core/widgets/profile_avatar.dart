import 'package:material_ui/material_ui.dart';

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.initials,
    this.size = 48,
    this.borderRadius = 16,
  });

  final String initials;
  final double size;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final baseColor = Theme.of(context).colorScheme.primary;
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
