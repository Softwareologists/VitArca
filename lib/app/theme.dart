import 'package:material_ui/material_ui.dart';
import 'package:vitarca/core/theme/design_tokens.dart';

class AppTheme {
  static ThemeData light({
    AppPalette palette = AppPalettes.trustRoyalBlue,
    AppLayoutTokens layout = AppLayoutTokens.standard,
  }) {
    return _buildTheme(tokens: palette.light, layout: layout);
  }

  static ThemeData dark({
    AppPalette palette = AppPalettes.trustRoyalBlue,
    AppLayoutTokens layout = AppLayoutTokens.standard,
  }) {
    return _buildTheme(tokens: palette.dark, layout: layout);
  }

  static ThemeData _buildTheme({
    required AppColorTokens tokens,
    required AppLayoutTokens layout,
  }) {
    final colorScheme = ColorScheme(
      brightness: tokens.brightness,
      primary: tokens.primary,
      onPrimary: tokens.onPrimary,
      primaryContainer: tokens.primaryContainer,
      onPrimaryContainer: tokens.onPrimaryContainer,
      secondary: tokens.secondary,
      onSecondary: tokens.onSecondary,
      secondaryContainer: tokens.secondaryContainer,
      onSecondaryContainer: tokens.onSecondaryContainer,
      error: tokens.alertFg,
      onError: tokens.brightness == Brightness.light
          ? const Color(0xFFFFFFFF)
          : const Color(0xFF2B0A09),
      errorContainer: tokens.alertBg,
      onErrorContainer: tokens.alertFg,
      surface: tokens.card,
      onSurface: tokens.text,
      onSurfaceVariant: tokens.mutedText,
      outline: tokens.outline,
      outlineVariant: tokens.outline,
      surfaceContainerLowest: tokens.card,
      surfaceContainerLow: tokens.canvas,
      surfaceContainer: tokens.tonalCard,
      surfaceContainerHigh: tokens.tonalCard,
      surfaceContainerHighest: tokens.tonalCard,
    );

    final baseText =
        (tokens.brightness == Brightness.light
                ? Typography.material2021().black
                : Typography.material2021().white)
            .apply(bodyColor: tokens.text, displayColor: tokens.text);

    final textTheme = baseText.copyWith(
      headlineSmall: baseText.headlineSmall?.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        height: 1.25,
      ),
      titleLarge: baseText.titleLarge?.copyWith(
        fontSize: 18,
        fontWeight: FontWeight.w700,
        height: 1.25,
      ),
      titleMedium: baseText.titleMedium?.copyWith(
        fontSize: 15.5,
        fontWeight: FontWeight.w700,
        height: 1.3,
      ),
      bodyLarge: baseText.bodyLarge?.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w400,
        height: 1.4,
      ),
      bodyMedium: baseText.bodyMedium?.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 1.4,
      ),
      bodySmall: baseText.bodySmall?.copyWith(
        fontSize: 12.5,
        fontWeight: FontWeight.w400,
        color: tokens.mutedText,
        height: 1.35,
      ),
      labelLarge: baseText.labelLarge?.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        height: 1.25,
      ),
      labelMedium: baseText.labelMedium?.copyWith(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        height: 1.2,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: tokens.brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: tokens.canvas,
      textTheme: textTheme,
      extensions: <ThemeExtension<dynamic>>[
        AppClinicalColors.fromTokens(tokens),
        layout,
      ],
      appBarTheme: AppBarTheme(
        backgroundColor: tokens.canvas,
        foregroundColor: tokens.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.headlineSmall,
      ),
      cardTheme: CardThemeData(
        color: tokens.card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(layout.cardRadius),
          side: BorderSide(color: tokens.outline),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: tokens.primaryActionBg,
          foregroundColor: tokens.primaryActionFg,
          minimumSize: Size(0, layout.minTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: tokens.text,
          side: BorderSide(color: tokens.outline),
          minimumSize: Size(0, layout.minTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: tokens.primary,
          minimumSize: Size(0, layout.minTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          textStyle: textTheme.labelLarge,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: tokens.primaryActionBg,
        foregroundColor: tokens.primaryActionFg,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        extendedTextStyle: textTheme.labelLarge,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: tokens.navBg,
        elevation: 0,
        indicatorColor: tokens.navIndicator,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: isSelected ? tokens.navIndicatorFg : tokens.mutedText,
            size: 22,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return textTheme.labelMedium?.copyWith(
            color: isSelected ? tokens.text : tokens.mutedText,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: tokens.navBg,
        indicatorColor: tokens.navIndicator,
        selectedIconTheme: IconThemeData(
          color: tokens.navIndicatorFg,
          size: 22,
        ),
        unselectedIconTheme: IconThemeData(color: tokens.mutedText, size: 22),
        selectedLabelTextStyle: textTheme.labelMedium?.copyWith(
          color: tokens.text,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelTextStyle: textTheme.labelMedium?.copyWith(
          color: tokens.mutedText,
          fontWeight: FontWeight.w500,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.tonalCard,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: tokens.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: tokens.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: tokens.primary, width: 1.5),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: tokens.card,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dividerTheme: DividerThemeData(color: tokens.outline, thickness: 1),
    );
  }
}
