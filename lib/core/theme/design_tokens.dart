import 'package:material_ui/material_ui.dart';

class AppColorTokens {
  const AppColorTokens({
    required this.brightness,
    required this.primary,
    required this.onPrimary,
    required this.primaryActionBg,
    required this.primaryActionFg,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.secondary,
    required this.onSecondary,
    required this.secondaryContainer,
    required this.onSecondaryContainer,
    required this.canvas,
    required this.card,
    required this.tonalCard,
    required this.text,
    required this.mutedText,
    required this.outline,
    required this.navBg,
    required this.navIndicator,
    required this.navIndicatorFg,
    required this.normalFg,
    required this.normalBg,
    required this.reviewFg,
    required this.reviewBg,
    required this.alertFg,
    required this.alertBg,
  });

  final Brightness brightness;
  final Color primary;
  final Color onPrimary;
  final Color primaryActionBg;
  final Color primaryActionFg;
  final Color primaryContainer;
  final Color onPrimaryContainer;
  final Color secondary;
  final Color onSecondary;
  final Color secondaryContainer;
  final Color onSecondaryContainer;
  final Color canvas;
  final Color card;
  final Color tonalCard;
  final Color text;
  final Color mutedText;
  final Color outline;
  final Color navBg;
  final Color navIndicator;
  final Color navIndicatorFg;
  final Color normalFg;
  final Color normalBg;
  final Color reviewFg;
  final Color reviewBg;
  final Color alertFg;
  final Color alertBg;
}

class AppPalette {
  const AppPalette({required this.id, required this.light, required this.dark});

  final String id;
  final AppColorTokens light;
  final AppColorTokens dark;
}

class AppPalettes {
  const AppPalettes._();

  static const AppPalette trustRoyalBlue = AppPalette(
    id: 'trust_royal_blue',
    light: AppColorTokens(
      brightness: Brightness.light,
      primary: Color(0xFF1B4D89),
      onPrimary: Color(0xFFFFFFFF),
      primaryActionBg: Color(0xFF1B4D89),
      primaryActionFg: Color(0xFFFFFFFF),
      primaryContainer: Color(0xFFD8E7FA),
      onPrimaryContainer: Color(0xFF0C2B52),
      secondary: Color(0xFF2E629E),
      onSecondary: Color(0xFFFFFFFF),
      secondaryContainer: Color(0xFFE7F0FA),
      onSecondaryContainer: Color(0xFF153459),
      canvas: Color(0xFFF2F5F9),
      card: Color(0xFFFFFFFF),
      tonalCard: Color(0xFFE9EFF7),
      text: Color(0xFF111827),
      mutedText: Color(0xFF4A5568),
      outline: Color(0xFFD3DCE8),
      navBg: Color(0xFFFFFFFF),
      navIndicator: Color(0xFFD8E7FA),
      navIndicatorFg: Color(0xFF0C2B52),
      normalFg: Color(0xFF145A38),
      normalBg: Color(0xFFE3F4EC),
      reviewFg: Color(0xFF8A4F00),
      reviewBg: Color(0xFFFEF1D8),
      alertFg: Color(0xFFA6231C),
      alertBg: Color(0xFFFDEAE8),
    ),
    dark: AppColorTokens(
      brightness: Brightness.dark,
      primary: Color(0xFF8EAED6),
      onPrimary: Color(0xFF0F1C2D),
      primaryActionBg: Color(0xFF375E91),
      primaryActionFg: Color(0xFFF5F8FC),
      primaryContainer: Color(0xFF263345),
      onPrimaryContainer: Color(0xFFD7E2F0),
      secondary: Color(0xFF8EAED6),
      onSecondary: Color(0xFF0F1C2D),
      secondaryContainer: Color(0xFF263345),
      onSecondaryContainer: Color(0xFFD7E2F0),
      canvas: Color(0xFF151618),
      card: Color(0xFF1E2024),
      tonalCard: Color(0xFF272A30),
      text: Color(0xFFEFEFEF),
      mutedText: Color(0xFFA3A7B0),
      outline: Color(0xFF343840),
      navBg: Color(0xFF1A1C20),
      navIndicator: Color(0xFF263345),
      navIndicatorFg: Color(0xFFD7E2F0),
      normalFg: Color(0xFF72BF98),
      normalBg: Color(0xFF1A2B23),
      reviewFg: Color(0xFFD8B16A),
      reviewBg: Color(0xFF2D2416),
      alertFg: Color(0xFFDF8D87),
      alertBg: Color(0xFF331D1C),
    ),
  );
}

class AppClinicalColors extends ThemeExtension<AppClinicalColors> {
  const AppClinicalColors({
    required this.normalFg,
    required this.normalBg,
    required this.reviewFg,
    required this.reviewBg,
    required this.alertFg,
    required this.alertBg,
    required this.tonalCard,
    required this.primaryActionBg,
    required this.primaryActionFg,
  });

  factory AppClinicalColors.fromTokens(AppColorTokens tokens) {
    return AppClinicalColors(
      normalFg: tokens.normalFg,
      normalBg: tokens.normalBg,
      reviewFg: tokens.reviewFg,
      reviewBg: tokens.reviewBg,
      alertFg: tokens.alertFg,
      alertBg: tokens.alertBg,
      tonalCard: tokens.tonalCard,
      primaryActionBg: tokens.primaryActionBg,
      primaryActionFg: tokens.primaryActionFg,
    );
  }

  final Color normalFg;
  final Color normalBg;
  final Color reviewFg;
  final Color reviewBg;
  final Color alertFg;
  final Color alertBg;
  final Color tonalCard;
  final Color primaryActionBg;
  final Color primaryActionFg;

  @override
  AppClinicalColors copyWith({
    Color? normalFg,
    Color? normalBg,
    Color? reviewFg,
    Color? reviewBg,
    Color? alertFg,
    Color? alertBg,
    Color? tonalCard,
    Color? primaryActionBg,
    Color? primaryActionFg,
  }) {
    return AppClinicalColors(
      normalFg: normalFg ?? this.normalFg,
      normalBg: normalBg ?? this.normalBg,
      reviewFg: reviewFg ?? this.reviewFg,
      reviewBg: reviewBg ?? this.reviewBg,
      alertFg: alertFg ?? this.alertFg,
      alertBg: alertBg ?? this.alertBg,
      tonalCard: tonalCard ?? this.tonalCard,
      primaryActionBg: primaryActionBg ?? this.primaryActionBg,
      primaryActionFg: primaryActionFg ?? this.primaryActionFg,
    );
  }

  @override
  AppClinicalColors lerp(ThemeExtension<AppClinicalColors>? other, double t) {
    if (other is! AppClinicalColors) return this;
    return AppClinicalColors(
      normalFg: Color.lerp(normalFg, other.normalFg, t) ?? normalFg,
      normalBg: Color.lerp(normalBg, other.normalBg, t) ?? normalBg,
      reviewFg: Color.lerp(reviewFg, other.reviewFg, t) ?? reviewFg,
      reviewBg: Color.lerp(reviewBg, other.reviewBg, t) ?? reviewBg,
      alertFg: Color.lerp(alertFg, other.alertFg, t) ?? alertFg,
      alertBg: Color.lerp(alertBg, other.alertBg, t) ?? alertBg,
      tonalCard: Color.lerp(tonalCard, other.tonalCard, t) ?? tonalCard,
      primaryActionBg:
          Color.lerp(primaryActionBg, other.primaryActionBg, t) ??
          primaryActionBg,
      primaryActionFg:
          Color.lerp(primaryActionFg, other.primaryActionFg, t) ??
          primaryActionFg,
    );
  }
}

class AppLayoutTokens extends ThemeExtension<AppLayoutTokens> {
  const AppLayoutTokens({
    required this.pageHorizontalPadding,
    required this.sectionSpacing,
    required this.cardPadding,
    required this.cardRadius,
    required this.chipRadius,
    required this.minTouchTarget,
    required this.railBreakpoint,
    required this.extendedRailBreakpoint,
  });

  static const AppLayoutTokens standard = AppLayoutTokens(
    pageHorizontalPadding: 16,
    sectionSpacing: 14,
    cardPadding: 16,
    cardRadius: 20,
    chipRadius: 999,
    minTouchTarget: 48,
    railBreakpoint: 600,
    extendedRailBreakpoint: 840,
  );

  final double pageHorizontalPadding;
  final double sectionSpacing;
  final double cardPadding;
  final double cardRadius;
  final double chipRadius;
  final double minTouchTarget;
  final double railBreakpoint;
  final double extendedRailBreakpoint;

  @override
  AppLayoutTokens copyWith({
    double? pageHorizontalPadding,
    double? sectionSpacing,
    double? cardPadding,
    double? cardRadius,
    double? chipRadius,
    double? minTouchTarget,
    double? railBreakpoint,
    double? extendedRailBreakpoint,
  }) {
    return AppLayoutTokens(
      pageHorizontalPadding:
          pageHorizontalPadding ?? this.pageHorizontalPadding,
      sectionSpacing: sectionSpacing ?? this.sectionSpacing,
      cardPadding: cardPadding ?? this.cardPadding,
      cardRadius: cardRadius ?? this.cardRadius,
      chipRadius: chipRadius ?? this.chipRadius,
      minTouchTarget: minTouchTarget ?? this.minTouchTarget,
      railBreakpoint: railBreakpoint ?? this.railBreakpoint,
      extendedRailBreakpoint:
          extendedRailBreakpoint ?? this.extendedRailBreakpoint,
    );
  }

  @override
  AppLayoutTokens lerp(ThemeExtension<AppLayoutTokens>? other, double t) {
    if (other is! AppLayoutTokens) return this;
    return AppLayoutTokens(
      pageHorizontalPadding: _lerpDouble(
        pageHorizontalPadding,
        other.pageHorizontalPadding,
        t,
      ),
      sectionSpacing: _lerpDouble(sectionSpacing, other.sectionSpacing, t),
      cardPadding: _lerpDouble(cardPadding, other.cardPadding, t),
      cardRadius: _lerpDouble(cardRadius, other.cardRadius, t),
      chipRadius: _lerpDouble(chipRadius, other.chipRadius, t),
      minTouchTarget: _lerpDouble(minTouchTarget, other.minTouchTarget, t),
      railBreakpoint: _lerpDouble(railBreakpoint, other.railBreakpoint, t),
      extendedRailBreakpoint: _lerpDouble(
        extendedRailBreakpoint,
        other.extendedRailBreakpoint,
        t,
      ),
    );
  }

  static double _lerpDouble(double a, double b, double t) => a + (b - a) * t;
}

extension AppThemeContextX on BuildContext {
  AppClinicalColors get clinicalColors {
    return Theme.of(this).extension<AppClinicalColors>() ??
        AppClinicalColors.fromTokens(AppPalettes.trustRoyalBlue.light);
  }

  AppLayoutTokens get layoutTokens {
    return Theme.of(this).extension<AppLayoutTokens>() ??
        AppLayoutTokens.standard;
  }
}
